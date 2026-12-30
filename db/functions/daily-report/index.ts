// daily-report: sends the evening report of the school to the principal's WhatsApp.
//  * called every 5 minutes in the evening by the database (pg_cron) with the header x-cron-token
//    (the token is made by the database and kept in the server-only table app_secrets)
//  * called by the admin from the app ("Send now"): { action: "now", date? }
//  * the same clock sends every teacher his own work of the day (teacher_reminders_due), a few at a time;
//    the admin can send it to one teacher: { action: "teacher", id }, or his own words: { action: "teacher", id, text }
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
      return await sendText(school, phone, text);
    }
    // the morning advice (at most 7 points); what was said is remembered, so tomorrow it can say "I said this yesterday too"
    async function advice(school: string, phone: string, day: string): Promise<string> {
      const mark = (p_state: string, a?: { keys: string[]; points: number }) => admin.rpc("principal_advice_mark", { p_school: school, p_day: day, p_state, p_keys: a?.keys || [], p_points: a?.points || 0 });
      await mark("try");
      const { data, error } = await admin.rpc("_principal_advice", { p_school: school, p_date: day });
      const a = Array.isArray(data) ? data[0] : data;
      const bad = error || !a?.body ? `Advice could not be made: ${error?.message || "empty"}` : await sendText(school, phone, a.body);
      await mark(bad === "MAYBE" ? "maybe" : bad || "sent", a);
      return bad;
    }
    async function sendText(school: string, phone: string, text: string): Promise<string> {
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

    // the message of one teacher; what happened is written next to his number
    async function sendTeacher(x: { school_id: string; teacher_id: number; phone: string; body: string; day: string }): Promise<string> {
      const row = () => admin.from("teacher_contacts");
      await row().update({ last_try_at: new Date().toISOString() }).eq("teacher_dir_id", x.teacher_id).eq("school_id", x.school_id);
      const bad = await sendText(x.school_id, x.phone, x.body);
      await row().update(bad && bad !== "MAYBE" ? { last_error: bad } : { last_sent_on: x.day, last_sent_at: new Date().toISOString(), last_error: bad ? "WhatsApp was slow to answer. Please check that the message came." : null })
        .eq("teacher_dir_id", x.teacher_id).eq("school_id", x.school_id);
      return bad;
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
      const { data: adv, error: ae } = await admin.rpc("principal_advice_due");
      if (ae) console.log(JSON.stringify({ principal_advice: ae.message }));
      for (const x of adv || []) out[`advice ${x.school_id}`] = (await advice(x.school_id, x.phone, x.day)) || "sent";
      // teachers: a few at a time with a gap, the rest at the next call (5 minutes later)
      const { data: td, error: te } = await admin.rpc("teacher_reminders_due", { p_limit: 6 });
      if (te) console.log(JSON.stringify({ teacher_reminders: te.message }));
      let sent = 0; const begin = Date.now();
      for (const [i, x] of (td || []).entries()) {
        if (Date.now() - begin > 80000) break;
        if (i) await new Promise((ok) => setTimeout(ok, 5000 + Math.random() * 4000));
        const bad = await sendTeacher(x);
        if (bad && bad !== "MAYBE") { if (!/^Not sent/.test(bad)) break; } else sent++;
      }
      return json({ done: out, teachers: sent });
    }

    // ---------- by the admin ----------
    const auth = req.headers.get("Authorization") || "";
    const sb = createClient(url, Deno.env.get("SUPABASE_ANON_KEY")!, { global: { headers: { Authorization: auth } }, auth: { persistSession: false } });
    const { data: u } = await sb.auth.getUser(auth.replace(/^Bearer\s+/i, ""));
    if (!u?.user) return json({ error: "Please log in again." }, 401);
    // his own row, read with his own rights (the server role may not read profiles)
    const { data: p } = await sb.from("profiles").select("role, is_active, school_id, full_name").eq("id", u.user.id).maybeSingle();
    if (!p?.is_active || p.role !== "admin" || !p.school_id) return json({ error: "Only the admin can send the report." }, 403);
    const body = await req.json().catch(() => ({}));
    if (body.action === "teacher" && body.text != null) {
      const text = String(body.text).trim();
      if (!text || text.length > 1500) return json({ error: "Write the message (up to 1500 letters)." }, 400);
      const { data: one, error } = await admin.rpc("teacher_message_one", { p_school: p.school_id, p_teacher: Number(body.id) || 0, p_text: text });
      const x = one?.[0];
      if (error || !x) return json({ error: error?.message || "Teacher not found" }, 404);
      if (!x.phone) return json({ error: "Save the mobile number of this teacher first." }, 400);
      const bad = await sendText(p.school_id, x.phone, x.body);
      if (bad && bad !== "MAYBE") return json({ error: bad }, 502);
      const { error: le } = await admin.from("teacher_messages").insert({ school_id: p.school_id, teacher_dir_id: Number(body.id), text, sent_by: p.full_name });
      if (le) console.log(JSON.stringify({ teacher_message_log: le.message }));
      return json({ ok: true, slow: bad === "MAYBE" });
    }
    if (body.action === "teacher") {
      const { data: one, error } = await admin.rpc("teacher_reminder_one", { p_school: p.school_id, p_teacher: Number(body.id) || 0 });
      const x = one?.[0];
      if (error || !x) return json({ error: error?.message || "Teacher not found" }, 404);
      if (!x.phone) return json({ error: "Save the mobile number of this teacher first." }, 400);
      const bad = await sendTeacher({ ...x, school_id: p.school_id, teacher_id: Number(body.id) });
      if (bad) return json({ error: bad === "MAYBE" ? "WhatsApp was slow to answer. Check before sending again." : bad }, 502);
      return json({ ok: true });
    }
    const date = /^\d{4}-\d{2}-\d{2}$/.test(String(body.date || "")) ? String(body.date) : new Date(Date.now() + 19800000).toISOString().slice(0, 10);
    const { data: st } = await admin.from("daily_report_settings").select("phone").eq("school_id", p.school_id).maybeSingle();
    if (!st?.phone) return json({ error: "Save the principal's number first." }, 400);
    const bad = body.action === "advice" ? await advice(p.school_id, st.phone, new Date(Date.now() + 19800000).toISOString().slice(0, 10)) : await send(p.school_id, st.phone, date);
    if (bad === "MAYBE") return json({ error: "WhatsApp was slow to answer. Check the phone before sending again." }, 502);
    if (bad) return json({ error: bad }, 502);
    return json({ ok: true });
  } catch (e) {
    return json({ error: (e as Error).message || "Something went wrong" }, 500);
  }
});
