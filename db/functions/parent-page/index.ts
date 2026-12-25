// parent-page: what a parent sees after scanning the QR on the child's ID card. Read only, no login of the app.
//   { a: "login", t: <card code>, pin }  → { ok, key } (the PIN is checked and locked in the database: 5 wrong = 1 hour)
//   { a: "view",  t, key, s? }           → the child's data (s = brother / sister of the same family)
import { createClient } from "npm:@supabase/supabase-js@2";

const CORS = { "Access-Control-Allow-Origin": "*", "Access-Control-Allow-Headers": "content-type", "Access-Control-Allow-Methods": "POST, OPTIONS" };
const json = (body: unknown, status = 200) => new Response(JSON.stringify(body), { status, headers: { ...CORS, "Content-Type": "application/json", "Cache-Control": "no-store" } });
const str = (v: unknown, n: number) => (typeof v === "string" ? v.slice(0, n) : "");

Deno.serve(async (req) => {
  if (req.method === "OPTIONS") return new Response("ok", { headers: CORS });
  if (req.method !== "POST") return json({ ok: false, why: "error" }, 405);
  try {
    const b = await req.json();
    const t = str(b.t, 40);
    if (!/^[0-9a-f]{16}$/.test(t)) return json({ ok: false, why: "card" });
    const db = createClient(Deno.env.get("SUPABASE_URL")!, Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!, { auth: { persistSession: false } });
    if (b.a === "login") {
      const { data, error } = await db.rpc("parent_login", { p_token: t, p_pin: str(b.pin, 4) });
      if (error) throw error;
      return json(data);
    }
    const s = str(b.s, 36);
    const { data, error } = await db.rpc("parent_view", { p_token: t, p_key: str(b.key, 64), p_student: /^[0-9a-f-]{36}$/.test(s) ? s : null });
    if (error) throw error;
    if (data?.student) {
      const p = data.student.photo_path;
      delete data.student.photo_path;
      if (p) { const { data: u } = await db.storage.from("student-photos").createSignedUrl(p, 900); data.student.photo = u?.signedUrl || ""; }
    }
    return json(data);
  } catch (e) {
    console.error("parent-page", (e as Error)?.message || e);
    return json({ ok: false, why: "error" }, 500);
  }
});
