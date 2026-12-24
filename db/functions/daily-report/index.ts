// daily-report: sends the evening report of the school to the principal's WhatsApp.
//  * called every 5 minutes in the evening by the database (pg_cron) with the header x-cron-token
//    (the token is made by the database and kept in the server-only table app_secrets)
//  * called by the admin from the app ("Send now"): { action: "now", date? }
// The text itself is made in the database (_daily_report_text).
import { createClient } from "npm:@supabase/supabase-js@2";

const CORS = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers": "authorization, x-client-info, apikey, content-type, x-cron-token",
  "Access-Control-Allow-Methods": "POST, OPTIONS",
};
const json = (body: unknown, status = 200) =>
  new Response(JSON.stringify(body), { status, headers: { ...CORS, "Content-Type": "application/json" } });
const normUrl = (v: string) => {
  let u = (v || "").trim().replace(/\/+$/, "").replace(/\/(api|dashboard|sessions)(\/.*)?$/i, "");
  if (u && !/^https?:\/\//i.test(u)) u = "https://" + u;
  return u;
};
const same = (a: string, b: string) => {
  if (!a || a.length !== b.length) return false;
  let d = 0; for (let i = 0; i < a.length; i++) d |= a.charCodeAt(i) ^ b.charCodeAt(i);
  return d === 0;
};

Deno.serve(async (req) => {
  if (req.method === "OPTIONS") return new Response("ok", { headers: CORS });
  if (req.method !== "POST") return json({ error: "POST only" }, 405);
  try {
    const url = Deno.env.get("SUPABASE_URL")!;
    const admin = createClient(url, Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!, { auth: { persistSession: false } });
    const { data: rows } = await admin.from("app_secrets").select("name, value").in("name", ["OPENWA_URL", "OPENWA_KEY", "OPENWA_SESSION", "CRON_TOKEN"]);
    const sec = new Map((rows || []).map((x: { name: string; value: string }) => [x.name, String(x.value || "").trim()]));
    const OWA_URL = normUrl(Deno.env.get("OPENWA_URL") || sec.get("OPENWA_URL") || "");
    const OWA_KEY = (Deno.env.get("OPENWA_KEY") || Deno.env.get("OPENWA_API_KEY") || sec.get("OPENWA_KEY") || "").trim();
    const SESSION0 = (Deno.env.get("OPENWA_SESSION") || sec.get("OPENWA_SESSION") || "").trim();

    // send the report of one school; returns "" or what went wrong
    async function send(school: string, phone: string, date: string): Promise<string> {
      const { data: text, error } = await admin.rpc("_daily_report_text", { p_school: school, p_date: date });
      if (error || !text) return `Report could not be made: ${error?.message || "empty"}`;
      const { data: s } = await admin.from("schools").select("wa_session, code").eq("id", school).maybeSingle();
      const session = s?.wa_session || (s?.code === "SHS" ? SESSION0 : "");
      if (!OWA_URL || !OWA_KEY || !session) return "WhatsApp is not linked for this school.";
      try {
        const r = await fetch(`${OWA_URL}/api/sessions/${encodeURIComponent(session)}/messages/send-text`, {
          method: "POST", headers: { "Content-Type": "application/json", "X-API-Key": OWA_KEY },
          body: JSON.stringify({ chatId: `91${phone}@c.us`, text }), signal: AbortSignal.timeout(50000),
        });
        const d = await r.json().catch(() => ({}));
        if (!r.ok) return `Not sent: ${String(d?.message || d?.error?.message || d?.error || `error ${r.status}`).slice(0, 200)}`;
        return "";
      } catch (e) {
        // no answer in time: the message may have gone, so it is not sent a second time
        if ((e as Error).name === "TimeoutError") return "MAYBE";
        return `WhatsApp server did not answer: ${(e as Error).message}`.slice(0, 250);
      }
    }

    // ---------- by the clock ----------
    const tok = req.headers.get("x-cron-token") || "";
    if (tok) {
      if (!same(sec.get("CRON_TOKEN") || "", tok)) return json({ error: "Not allowed" }, 403);
      const { data: due, error } = await admin.rpc("daily_report_due");
      if (error) return json({ error: error.message }, 500);
      const out: Record<string, string> = {};
      for (const x of due || []) {
        const now = new Date().toISOString();
        await admin.from("daily_report_settings").update({ last_try_at: now }).eq("school_id", x.school_id);
        const bad = await send(x.school_id, x.phone, x.report_date);
        await admin.from("daily_report_settings").update(bad && bad !== "MAYBE" ? { last_error: bad } : { last_sent_on: x.report_date, last_sent_at: new Date().toISOString(), last_error: bad ? "WhatsApp was slow to answer. Please check that the report came." : null }).eq("school_id", x.school_id);
        out[x.school_id] = bad || "sent";
      }
      return json({ done: out });
    }

    // ---------- by the admin ----------
    const auth = req.headers.get("Authorization") || "";
    const sb = createClient(url, Deno.env.get("SUPABASE_ANON_KEY")!, { global: { headers: { Authorization: auth } }, auth: { persistSession: false } });
    const { data: u } = await sb.auth.getUser(auth.replace(/^Bearer\s+/i, ""));
    if (!u?.user) return json({ error: "Please log in again." }, 401);
    const { data: p } = await admin.from("profiles").select("role, is_active, school_id").eq("id", u.user.id).maybeSingle();
    if (!p?.is_active || p.role !== "admin" || !p.school_id) return json({ error: "Only the admin can send the report." }, 403);
    const body = await req.json().catch(() => ({}));
    const date = /^\d{4}-\d{2}-\d{2}$/.test(String(body.date || "")) ? String(body.date) : new Date(Date.now() + 19800000).toISOString().slice(0, 10);
    const { data: st } = await admin.from("daily_report_settings").select("phone").eq("school_id", p.school_id).maybeSingle();
    if (!st?.phone) return json({ error: "Save the principal's number first." }, 400);
    const bad = await send(p.school_id, st.phone, date);
    if (bad === "MAYBE") return json({ error: "WhatsApp was slow to answer. Check the phone before sending again." }, 502);
    if (bad) return json({ error: bad }, 502);
    return json({ ok: true });
  } catch (e) {
    return json({ error: (e as Error).message || "Something went wrong" }, 500);
  }
});
