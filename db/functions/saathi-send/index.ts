// saathi-send: sends ONE WhatsApp message that a teacher told Saathi and agreed to ("haan bhejo").
// The machine gives only its code, the teacher and the number of the draft. Phone, text and school come from the database (saathi_msg_take),
// which gives each draft once and only for 3 minutes. Nothing about the phone number goes back to the machine.
const CORS = { "Access-Control-Allow-Origin": "*", "Access-Control-Allow-Headers": "content-type, apikey, authorization, x-saathi-key", "Access-Control-Allow-Methods": "POST, OPTIONS" };
const out = (s: number, b: unknown) => new Response(JSON.stringify(b), { status: s, headers: { ...CORS, "Content-Type": "application/json; charset=utf-8", "Cache-Control": "no-store" } });
const normUrl = (v: string) => {
  let u = (v || "").trim().replace(/\/+$/, "").replace(/\/(api|dashboard|sessions)(\/.*)?$/i, "");
  if (u && !/^https?:\/\//i.test(u)) u = "https://" + u;
  return u;
};
export async function handle(req: Request, env: (k: string) => string | undefined, ask: typeof fetch): Promise<Response> {
  if (req.method === "OPTIONS") return new Response(null, { status: 204, headers: CORS });
  if (req.method !== "POST") return out(405, { e: "post" });
  const sk = (req.headers.get("x-saathi-key") || "").trim().slice(0, 60);
  const t = await req.text().catch(() => "");
  // deno-lint-ignore no-explicit-any
  let j: any = null;
  try { if (t.length < 2000) j = JSON.parse(t); } catch { /* bad json */ }
  const id = Number(j?.id), who = Number(j?.who);
  if (sk.length < 8 || !Number.isSafeInteger(id) || id < 1 || !Number.isSafeInteger(who) || who < 1) return out(400, { e: "code" });
  const url = (env("SUPABASE_URL") || "").trim(), srv = (env("SUPABASE_SERVICE_ROLE_KEY") || "").trim(), H = { "Content-Type": "application/json", apikey: srv, Authorization: "Bearer " + srv };
  const rpc = async (f: string, b: unknown) => { const r = await ask(`${url}/rest/v1/rpc/${f}`, { method: "POST", headers: H, body: JSON.stringify(b), signal: AbortSignal.timeout(9000) }); if (!r.ok) { console.error(f, r.status, (await r.text()).slice(0, 200)); throw Error("db"); } return r.status === 204 ? null : await r.json().catch(() => null); };
  try {
    const s = await ask(`${url}/rest/v1/app_secrets?select=name,value&name=in.(OPENWA_URL,OPENWA_KEY,OPENWA_SESSION)`, { headers: H, signal: AbortSignal.timeout(9000) });
    const sec = new Map(((await s.json().catch(() => [])) as { name: string; value: string }[] || []).map((x) => [x.name, String(x.value || "").trim()]));
    const U = normUrl(env("OPENWA_URL") || sec.get("OPENWA_URL") || ""), K = (env("OPENWA_KEY") || env("OPENWA_API_KEY") || sec.get("OPENWA_KEY") || "").trim();
    const m = await rpc("saathi_msg_take", { p_key: sk, p_who: who, p_id: id });
    if (!m?.ok) return out(200, { e: m?.e || "code" });
    const done = (state: string, err: string, wamid = "") => rpc("saathi_msg_done", { p_id: id, p_state: state, p_err: err, p_wamid: wamid }).catch(() => null);
    const ses = m.session || (m.code === "SHS" ? (env("OPENWA_SESSION") || sec.get("OPENWA_SESSION") || "").trim() : "");
    if (!U || !K || !ses) { await done("failed", "WhatsApp is not linked for this school"); return out(200, { e: "wa" }); }
    try {
      const r = await ask(`${U}/api/sessions/${encodeURIComponent(ses)}/messages/send-text`, { method: "POST", headers: { "Content-Type": "application/json", "X-API-Key": K }, body: JSON.stringify({ chatId: `91${m.phone}@c.us`, text: m.body }), signal: AbortSignal.timeout(50000) });
      const d = await r.json().catch(() => ({}));
      if (!r.ok) { await done("failed", String(d?.message || d?.error?.message || d?.error || `error ${r.status}`)); return out(200, { e: "wa" }); }
      const x = d?.data ?? d;
      await done("sent", "", String(x?.id?._serialized || x?.id?.id || x?.id || x?.messageId || x?.key?.id || ""));
      return out(200, { ok: true });
    } catch (e) {
      // no answer in time: it may have gone, so it is never sent a second time
      if ((e as Error).name === "TimeoutError") { await done("maybe", "WhatsApp was slow to answer. Please check that the message went."); return out(200, { e: "maybe" }); }
      await done("failed", (e as Error).message);
      return out(200, { e: "wa" });
    }
  } catch (e) { console.error("saathi-send", (e as Error)?.message); return out(502, { e: "code" }); }
}
// deno-lint-ignore no-explicit-any
const D = (globalThis as any).Deno;
if (D?.serve) D.serve((r: Request) => handle(r, (k: string) => D.env.get(k), fetch));
