// whatsapp-webhook — Meta tells us here whether each message was delivered,
// read or FAILED. Deploy with "Verify JWT" OFF (Meta does not send a Supabase login).
// Secrets: WA_VERIFY_TOKEN (any word you choose, same as typed in Meta),
//          WA_APP_SECRET   (Meta app → App settings → Basic → App secret).
// Every POST is checked with the app secret signature, so nobody else can fake it.
import { createClient } from "npm:@supabase/supabase-js@2";

const VERIFY = Deno.env.get("WA_VERIFY_TOKEN") || "";
const SECRET = Deno.env.get("WA_APP_SECRET") || "";
const RANK: Record<string, number> = { accepted: 0, sent: 1, delivered: 2, read: 3 };

async function validSignature(raw: string, header: string | null) {
  if (!SECRET || !header?.startsWith("sha256=")) return false;
  const key = await crypto.subtle.importKey("raw", new TextEncoder().encode(SECRET), { name: "HMAC", hash: "SHA-256" }, false, ["sign"]);
  const mac = new Uint8Array(await crypto.subtle.sign("HMAC", key, new TextEncoder().encode(raw)));
  const hex = Array.from(mac, (b) => b.toString(16).padStart(2, "0")).join("");
  const got = header.slice(7);
  if (got.length !== hex.length) return false;
  let diff = 0;
  for (let i = 0; i < hex.length; i++) diff |= hex.charCodeAt(i) ^ got.charCodeAt(i);
  return diff === 0;
}

Deno.serve(async (req) => {
  const url = new URL(req.url);
  if (req.method === "GET") {
    if (VERIFY && url.searchParams.get("hub.mode") === "subscribe" && url.searchParams.get("hub.verify_token") === VERIFY) {
      return new Response(url.searchParams.get("hub.challenge") || "", { status: 200 });
    }
    return new Response("Forbidden", { status: 403 });
  }
  if (req.method !== "POST") return new Response("Method not allowed", { status: 405 });
  const raw = await req.text();
  if (!(await validSignature(raw, req.headers.get("x-hub-signature-256")))) return new Response("Bad signature", { status: 401 });

  const sb = createClient(Deno.env.get("SUPABASE_URL")!, Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!, { auth: { persistSession: false } });
  let body: any = {};
  try { body = JSON.parse(raw); } catch { return new Response("ok"); }
  for (const entry of body?.entry || []) {
    for (const ch of entry?.changes || []) {
      for (const s of ch?.value?.statuses || []) {
        const wamid = String(s?.id || ""), status = String(s?.status || "");
        if (!wamid) continue;
        if (status === "failed") {
          const err = (s.errors || []).map((e: any) => [e.title, e.error_data?.details, e.code && `(code ${e.code})`].filter(Boolean).join(" – ")).join("; ") || "Failed";
          await sb.rpc("wa_failed", { p_wamid: wamid, p_error: err });
        } else if (status in RANK) {
          const { data: w } = await sb.from("wa_messages").select("status").eq("wamid", wamid).maybeSingle();
          if (w && w.status !== "failed" && (RANK[status] ?? 0) > (RANK[w.status] ?? 0)) {
            await sb.from("wa_messages").update({ status, updated_at: new Date().toISOString() }).eq("wamid", wamid);
          }
        }
      }
    }
  }
  return new Response("ok");
});
