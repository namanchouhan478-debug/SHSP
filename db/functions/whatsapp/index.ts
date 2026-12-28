// whatsapp — sends school messages to parents through the OFFICIAL WhatsApp
// Cloud API (Meta). Only logged-in ADMIN / OFFICE users may call it.
//
// Secrets (Supabase → Edge Functions → Secrets) — never put these in the website:
//   WA_TOKEN       permanent access token (System User token)
//   WA_PHONE_ID    "Phone number ID" of the school's WhatsApp number
//   WA_WABA_ID     "WhatsApp Business Account ID"
//   (optional) WA_GRAPH_VERSION, default v23.0
// OR the school's own number through OpenWA (used first when set):
//   OPENWA_URL      e.g. https://openwa-xxxx.onrender.com
//   OPENWA_KEY      an OpenWA API key (OPENWA_API_KEY also accepted)
//   OPENWA_SESSION  the OpenWA session id
//
// Actions (POST JSON):
//   { action: "status" }                         → is it set up? template approval status
//   { action: "setup" }          (admin only)    → creates the Hindi message templates
//   { action: "send", kind, markId, template, params: [...], phone }
//        → sends one template message, then marks the record as sent
//          (complaints are Resolved by mark_parent_notified)
import { createClient } from "npm:@supabase/supabase-js@2";

const CORS = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers": "authorization, x-client-info, apikey, content-type",
  "Access-Control-Allow-Methods": "POST, OPTIONS",
};
const json = (body: unknown, status = 200) =>
  new Response(JSON.stringify(body), { status, headers: { ...CORS, "Content-Type": "application/json" } });

const GV = Deno.env.get("WA_GRAPH_VERSION") || "v23.0";
const TOKEN = Deno.env.get("WA_TOKEN") || "";
const PHONE_ID = Deno.env.get("WA_PHONE_ID") || "";
const WABA_ID = Deno.env.get("WA_WABA_ID") || "";
const LANG = "hi";
// OpenWA = the school's own WhatsApp number through a self-hosted OpenWA gateway.
// If these three secrets are set, OpenWA is used instead of the Meta Cloud API.
// Values come from the Edge Function secrets, or else from the server-only
// table public.app_secrets (no one but the server can read it).
// accept "https://x.onrender.com", ".../", ".../api", ".../dashboard", with or without https://
const normUrl = (v: string) => {
  let u = (v || "").trim().replace(/\/+$/, "").replace(/\/(api|dashboard|sessions)(\/.*)?$/i, "");
  if (u && !/^https?:\/\//i.test(u)) u = "https://" + u;
  return u;
};
let OWA_URL = normUrl(Deno.env.get("OPENWA_URL") || "");
let OWA_KEY = (Deno.env.get("OPENWA_KEY") || Deno.env.get("OPENWA_API_KEY") || "").trim();
let OWA_SESSION_DEFAULT = (Deno.env.get("OPENWA_SESSION") || "").trim();   // the first school (SHS)
let owaLoadedAt = 0;
// deno-lint-ignore no-explicit-any
async function loadOwaFromDb(admin: any) {
  if (Deno.env.get("OPENWA_URL") || Date.now() - owaLoadedAt < 60000) return;
  const { data } = await admin.from("app_secrets").select("name, value").in("name", ["OPENWA_URL", "OPENWA_KEY", "OPENWA_SESSION"]);
  const m = new Map((data || []).map((x: { name: string; value: string }) => [x.name, String(x.value || "").trim()]));
  OWA_URL = normUrl(String(m.get("OPENWA_URL") || ""));
  OWA_KEY = String(m.get("OPENWA_KEY") || "");
  OWA_SESSION_DEFAULT = String(m.get("OPENWA_SESSION") || "");
  owaLoadedAt = Date.now();
}

async function owa(path: string, init: RequestInit = {}, timeoutMs = 25000) {
  const ctl = new AbortController();
  const t = setTimeout(() => ctl.abort(), timeoutMs);
  try {
    const r = await fetch(`${OWA_URL}/api${path}`, {
      ...init, signal: ctl.signal,
      headers: { "X-API-Key": OWA_KEY, "Content-Type": "application/json", Accept: "application/json, image/png", ...(init.headers || {}) },
    });
    const type = r.headers.get("content-type") || "";
    if (type.startsWith("image/")) {
      const b = new Uint8Array(await r.arrayBuffer());
      let bin = ""; for (let i = 0; i < b.length; i += 0x8000) bin += String.fromCharCode(...b.subarray(i, i + 0x8000));
      return { ok: r.ok, status: r.status, data: { image: `data:${type.split(";")[0]};base64,${btoa(bin)}` } };
    }
    const data = await r.json().catch(() => ({}));
    return { ok: r.ok, status: r.status, data };
  } catch (e) {
    const msg = (e as Error).name === "AbortError" ? "The WhatsApp server is waking up or not answering. Please try again in a minute." : (e as Error).message;
    return { ok: false, status: 0, data: { message: msg } };
  } finally { clearTimeout(t); }
}
const owaErr = (d: any, status: number) =>
  (Array.isArray(d?.message) ? d.message.join(", ") : d?.message || d?.error?.message || d?.error) || `WhatsApp server error ${status}`;
/** look for a status word anywhere in the session object */
function owaState(d: any): string {
  const x = d?.data ?? d;
  return String(x?.status ?? x?.state ?? x?.session?.status ?? x?.connectionState ?? "").toLowerCase();
}
const OWA_READY = /^(connected|ready|working|open|authenticated|online)$/;

// ---- the message templates (Meta must approve them once) ----
function templates(school: string, phone: string) {
  const sign = `धन्यवाद\nप्रधानाचार्य, ${school}${phone ? `\n📞 ${phone}` : ""}`;
  return {
    shs_complaint_v1: {
      params: 5,
      text: `*${school}*\n\nआदरणीय अभिभावक,\nआपके बच्चे *{{1}}* (कक्षा {{2}}) के बारे में सूचना:\n\n` +
        `🔴 *शिकायत:* {{3}}\n📅 दिनांक: {{4}}\n📝 विवरण: {{5}}\n\n` +
        `कृपया बच्चे से इस बारे में बात करें। किसी भी जानकारी के लिए स्कूल से संपर्क करें।\n\n${sign}`,
      example: ["Rahul Sharma", "5 – A", "Homework Not Completed (विषय: गणित)", "28 Nov 2026", "आपका बच्चा आज गृहकार्य पूरा करके नहीं लाया।"],
    },
    shs_good_v1: {
      params: 5,
      text: `*${school}*\n\nआदरणीय अभिभावक,\nआपके बच्चे *{{1}}* (कक्षा {{2}}) ने बहुत अच्छा काम किया है! 🌟\n\n` +
        `🟢 *अच्छा काम:* {{3}}\n📅 दिनांक: {{4}}\n📝 विवरण: {{5}}\n\n` +
        `कृपया बच्चे को शाबाशी दें! 👏\n\n${sign}`,
      example: ["Rahul Sharma", "5 – A", "Good Handwriting (विषय: हिंदी)", "28 Nov 2026", "आपके बच्चे ने कॉपी बहुत साफ़ और सुंदर लिखी है।"],
    },
    shs_monthly_v1: {
      params: 6,
      text: `*${school}*\n*{{1}} – मासिक प्रगति रिपोर्ट*\n\nआदरणीय अभिभावक,\nछात्र: *{{2}}* (कक्षा {{3}})\n\n` +
        `🗓️ उपस्थिति: {{4}}\n📚 विषयवार प्रगति: {{5}}\n⭐ प्रधानाचार्य की टिप्पणी: {{6}}\n\n${sign}`,
      example: ["November 2026", "Rahul Sharma", "5 – A", "22 / 24 दिन (92%)",
        "गणित – व्यवहार अच्छा, पढ़ाई उत्कृष्ट। हिंदी – व्यवहार अच्छा, पढ़ाई सामान्य।", "बच्चा मेहनती है, ऐसे ही पढ़ते रहें।"],
    },
    shs_documents_v1: {
      params: 4,
      text: `*${school}*\n\nआदरणीय अभिभावक,\nआपके बच्चे *{{1}}* (कक्षा {{2}}) के निम्न दस्तावेज़ अभी तक स्कूल में जमा नहीं हुए हैं:\n\n` +
        `📄 {{3}}\n📝 {{4}}\n\nकृपया ये दस्तावेज़ जल्द से जल्द स्कूल कार्यालय में जमा करें।\n\n${sign}`,
      example: ["Rahul Sharma", "5 – A", "1. जन्म प्रमाण पत्र  2. समग्र आईडी", "15 दिसंबर तक जमा करें।"],
    },
  } as Record<string, { params: number; text: string; example: string[] }>;
}

/** Meta does not allow new lines / tabs / 4+ spaces inside a parameter, nor empty ones. */
function clean(v: unknown, max = 600) {
  let s = String(v ?? "").replace(/[\r\n\t]+/g, " ").replace(/ {2,}/g, " ").trim();
  if (s.length > max) s = s.slice(0, max - 1).trimEnd() + "…";
  return s || "—";
}
function waPhone(raw: unknown) {
  let d = String(raw || "").replace(/\D/g, "").replace(/^0+/, "");
  if (d.length === 10) d = "91" + d;
  return /^91[6-9]\d{9}$/.test(d) ? d : "";
}
async function graph(path: string, init: RequestInit = {}) {
  const r = await fetch(`https://graph.facebook.com/${GV}/${path}`, {
    ...init,
    headers: { Authorization: `Bearer ${TOKEN}`, "Content-Type": "application/json", ...(init.headers || {}) },
  });
  const d = await r.json().catch(() => ({}));
  if (!r.ok) {
    const e = d?.error || {};
    const msg = e.error_user_msg || e.message || `WhatsApp error ${r.status}`;
    throw new Error(`${msg}${e.code ? ` (code ${e.code})` : ""}`);
  }
  return d;
}

const KINDS = ["complaint", "monthly", "summary", "documents", "absence", "fees", "fee_receipt", "result", "exam_tt", "certificate", "half_day", "exam_absent", "notebook"];

/** The record must exist and not be sent yet (documents can be reminded again). */
// deno-lint-ignore no-explicit-any
async function checkRecord(sb: any, kind: string, markId: string):
  Promise<{ studentId: string | null; prevStatus: string | null; studentName: string } | { error: string; status: number }> {
  if (kind === "absence") {
    const { data: s } = await sb.from("students").select("id, full_name").eq("id", markId).maybeSingle();
    if (!s) return { error: "Student not found", status: 404 };
    return { studentId: s.id, prevStatus: null, studentName: s.full_name };
  }
  if (kind === "fees") {
    const { data: s } = await sb.from("students").select("id, full_name").eq("id", markId).maybeSingle();
    if (!s) return { error: "Student not found", status: 404 };
    return { studentId: s.id, prevStatus: null, studentName: s.full_name };
  }
  if (kind === "result" || kind === "exam_tt" || kind === "exam_absent") {
    const m = /^(\d+):([0-9a-fA-F-]{36})$/.exec(markId);
    if (!m) return { error: "Record not found", status: 404 };
    const { data: e } = await sb.from("result_exams").select("id").eq("id", Number(m[1])).maybeSingle();
    if (!e) return { error: "Exam not found", status: 404 };
    const { data: s } = await sb.from("students").select("id, full_name").eq("id", m[2]).maybeSingle();
    if (!s) return { error: "Student not found", status: 404 };
    return { studentId: s.id, prevStatus: null, studentName: s.full_name };
  }
  if (kind === "notebook") {   // "week:student"; nb_messages runs as the signed-in admin / office user
    const m = /^(\d{4}-\d{2}-\d{2}):([0-9a-fA-F-]{36})$/.exec(markId);
    if (!m) return { error: "Record not found", status: 404 };
    const { data: l } = await sb.rpc("nb_messages", { p_week: m[1] });
    // deno-lint-ignore no-explicit-any
    const r = (Array.isArray(l) ? l : []).find((x: any) => x.student_id === m[2]);
    if (!r) return { error: "The copy of this child is complete now.", status: 409 };
    return { studentId: r.student_id, prevStatus: null, studentName: r.full_name };
  }
  if (kind === "half_day") {
    if (!/^\d+$/.test(markId)) return { error: "Half day record not found", status: 404 };
    const { data: h } = await sb.from("half_days").select("id, student_id, cancelled").eq("id", Number(markId)).maybeSingle();
    if (!h || h.cancelled) return { error: "Half day record not found", status: 404 };
    const { data: s } = await sb.from("students").select("full_name").eq("id", h.student_id).maybeSingle();
    return { studentId: h.student_id, prevStatus: null, studentName: s?.full_name || "" };
  }
  if (kind === "certificate") {
    if (!/^\d+$/.test(markId)) return { error: "Certificate not found", status: 404 };
    const { data: c } = await sb.from("certificates").select("id, student_id, cancelled").eq("id", Number(markId)).maybeSingle();
    if (!c || c.cancelled) return { error: "Certificate not found", status: 404 };
    const { data: s } = await sb.from("students").select("full_name").eq("id", c.student_id).maybeSingle();
    return { studentId: c.student_id, prevStatus: null, studentName: s?.full_name || "" };
  }
  if (kind === "fee_receipt") {
    if (!/^\d+$/.test(markId)) return { error: "Receipt not found", status: 404 };
    const { data: p } = await sb.from("fee_payments").select("id, student_id, cancelled").eq("id", Number(markId)).maybeSingle();
    if (!p || p.cancelled) return { error: "Receipt not found", status: 404 };
    const { data: s } = await sb.from("students").select("full_name").eq("id", p.student_id).maybeSingle();
    return { studentId: p.student_id, prevStatus: null, studentName: s?.full_name || "" };
  }
  if (kind === "documents") {
    const { data: s } = await sb.from("students").select("id, full_name").eq("id", markId).maybeSingle();
    if (!s) return { error: "Student not found", status: 404 };
    const { count } = await sb.from("student_documents").select("id", { count: "exact", head: true }).eq("student_id", markId).eq("status", "pending");
    if (!count) return { error: "No pending documents for this student.", status: 409 };
    return { studentId: s.id, prevStatus: null, studentName: s.full_name };
  }
  if (kind === "complaint") {
    const { data: c } = await sb.from("complaints").select("id, student_id, student_name, status, parent_notified_at, is_archived").eq("id", markId).maybeSingle();
    if (!c || c.is_archived) return { error: "Record not found", status: 404 };
    if (c.parent_notified_at) return { error: "Already sent to the parent.", status: 409 };
    return { studentId: c.student_id, prevStatus: c.status, studentName: c.student_name };
  }
  const tbl = kind === "monthly" ? "monthly_progress" : "monthly_summary";
  const { data: r } = await sb.from(tbl).select("student_id, month").eq("id", markId).maybeSingle();
  if (!r) return { error: "Record not found", status: 404 };
  const { data: sm } = await sb.from("monthly_summary").select("parent_notified_at").eq("student_id", r.student_id).eq("month", r.month).maybeSingle();
  if (sm?.parent_notified_at) return { error: "Already sent to the parent.", status: 409 };
  const { data: s } = await sb.from("students").select("full_name").eq("id", r.student_id).maybeSingle();
  return { studentId: r.student_id, prevStatus: null, studentName: s?.full_name || "" };
}

Deno.serve(async (req) => {
  if (req.method === "OPTIONS") return new Response("ok", { headers: CORS });
  if (req.method !== "POST") return json({ error: "Use POST" }, 405);
  try {
    const auth = req.headers.get("Authorization") || "";
    const jwt = auth.replace(/^Bearer\s+/i, "");
    if (!jwt) return json({ error: "Please log in again." }, 401);
    const sb = createClient(Deno.env.get("SUPABASE_URL")!, Deno.env.get("SUPABASE_ANON_KEY")!, {
      global: { headers: { Authorization: auth } }, auth: { persistSession: false },
    });
    const { data: u } = await sb.auth.getUser(jwt);
    if (!u?.user) return json({ error: "Please log in again." }, 401);
    const { data: prof } = await sb.from("profiles").select("role, is_active, full_name, school_id").eq("id", u.user.id).maybeSingle();
    if (!prof?.is_active || !["admin", "office_staff"].includes(prof.role)) {
      return json({ error: "WhatsApp is only for admin / office." }, 403);
    }
    const admin = createClient(Deno.env.get("SUPABASE_URL")!, Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!, {
      auth: { persistSession: false },
    });
    const body = await req.json().catch(() => ({}));
    const action = String(body?.action || "");
    const configured = !!(TOKEN && PHONE_ID && WABA_ID);
    await loadOwaFromDb(admin);
    // CodeNest: every school has its own WhatsApp session on the same OpenWA server
    const { data: school } = await admin.from("schools").select("id, code, status, features, wa_session").eq("id", prof.school_id).maybeSingle();
    if (school?.features?.whatsapp === false) return json({ error: "WhatsApp is not turned on for your school." }, 403);
    const { data: ms } = await sb.rpc("my_school");
    if (ms?.status === "suspended" && !ms?.is_developer) return json({ error: "Your school's subscription has ended. Please contact CodeNest." }, 403);
    let OWA_SESSION = String(school?.wa_session || (!school || school.code === "SHS" ? OWA_SESSION_DEFAULT : "")).trim();
    const OPENWA = !!(OWA_URL && OWA_KEY);
    // which secrets are present (names only, never values) — for troubleshooting
    console.log(JSON.stringify({ action, openwa: OPENWA, url: !!OWA_URL, key: !!OWA_KEY, session: !!OWA_SESSION, meta: configured }));

    const { data: st } = await sb.from("school_settings").select("school_name, phone").limit(1).maybeSingle();
    const T = templates(clean(st?.school_name || "SARASWATI HIGH SCHOOL PIRJHALAR", 120).toUpperCase(), String(st?.phone || "").trim());

    // ================= OpenWA (school's own number) =================
    if (OPENWA) {
      if (!OWA_SESSION && action === "send") {
        return json({ error: "WhatsApp is not linked for your school yet. Admin: Settings → WhatsApp → Show QR." }, 400);
      }
      if (!OWA_SESSION && action !== "qr") {
        // "detail", not "error": the app treats an "error" here as "not set up" and would hide the Show QR button
        return json({ provider: "openwa", configured: true, connected: false, state: "not linked", detail: "WhatsApp is not linked yet. Admin: press Show QR to link the school's number." });
      }
      if (action === "status") {
        const r = await owa(`/sessions/${encodeURIComponent(OWA_SESSION)}`, {}, 40000);
        console.log(JSON.stringify({ openwa_status: r.status, state: owaState(r.data), host: OWA_URL.replace(/^https?:\/\//, "") }));
        if (r.status === 401 || r.status === 403) {
          return json({ provider: "openwa", configured: true, connected: false, state: "unauthorized",
            detail: "The WhatsApp server (OpenWA) did not accept the API key. It was probably restarted and made a new key: put the new key in OPENWA_KEY." });
        }
        if (r.status === 404) {
          return json({ provider: "openwa", configured: true, connected: false, state: "not linked",
            detail: "The WhatsApp link was lost (the WhatsApp server was restarted). Press Show QR and scan it again." });
        }
        if (!r.ok) return json({ provider: "openwa", configured: true, connected: false, state: "unreachable", detail: owaErr(r.data, r.status) });
        const st = owaState(r.data);
        const x = r.data?.data ?? r.data;
        return json({ provider: "openwa", configured: true, connected: OWA_READY.test(st), state: st || "unknown",
          number: x?.phone || x?.phoneNumber || x?.me?.id || x?.me?.user || x?.wid || null, name: x?.name || x?.pushName || null });
      }
      if (action === "qr") {
        if (prof.role !== "admin") return json({ error: "Only the admin can link the WhatsApp number." }, 403);
        let needNew = !OWA_SESSION;
        if (!needNew) {
          // the session can disappear when the WhatsApp server restarts: make a new one
          const chk = await owa(`/sessions/${encodeURIComponent(OWA_SESSION)}`, {}, 40000);
          console.log(JSON.stringify({ openwa_chk: chk.status }));
          if (chk.status === 401 || chk.status === 403) return json({ error: "The WhatsApp server did not accept the API key (OPENWA_KEY). Update the key first." }, 502);
          if (chk.status === 404) needNew = true;
        }
        if (needNew && school) {
          // first time for this school: create its own session on the OpenWA server
          const sname = `school-${String(school.code).toLowerCase()}`;
          const c = await owa(`/sessions`, { method: "POST", body: JSON.stringify({ name: sname }) }, 40000);
          const cd = c.data?.data ?? c.data;
          let sid = c.ok ? String(cd?.id || cd?.sessionId || cd?.session?.id || "").trim() : "";
          console.log(JSON.stringify({ openwa_create: c.status, msg: c.ok ? "" : owaErr(c.data, c.status) }));
          if (!sid && c.status === 409) {
            // a session with this name is already on the server (an earlier try made it): use that one
            const l = await owa(`/sessions`, {}, 40000);
            const ld = l.data?.data ?? l.data;
            const arr: any[] = Array.isArray(ld) ? ld : (ld?.items || ld?.sessions || []);
            const hit = arr.find((s) => String(s?.name || "") === sname);
            sid = String(hit?.id || hit?.sessionId || "").trim();
            console.log(JSON.stringify({ openwa_list: l.status, found: !!sid }));
          }
          if (!sid) return json({ error: `Could not create the WhatsApp session: ${owaErr(c.data, c.status)}` }, 502);
          const up = await admin.from("schools").update({ wa_session: sid, updated_at: new Date().toISOString() }).eq("id", school.id);
          if (up.error) console.log(JSON.stringify({ school_update_error: up.error.message }));
          OWA_SESSION = sid;
          await owa(`/sessions/${encodeURIComponent(OWA_SESSION)}/start`, { method: "POST", body: "{}" }, 40000);
        }
        const r = await owa(`/sessions/${encodeURIComponent(OWA_SESSION)}/qr`, {}, 40000);
        if (!r.ok) {
          console.log(JSON.stringify({ openwa_qr: r.status, msg: owaErr(r.data, r.status) }));
          // the session may need to be started first
          await owa(`/sessions/${encodeURIComponent(OWA_SESSION)}/start`, { method: "POST", body: "{}" }, 40000);
          return json({ error: owaErr(r.data, r.status) + " — press Show QR again in a few seconds." }, 502);
        }
        const d = r.data?.data ?? r.data;
        const qr = d?.image || d?.qr || d?.qrCode || d?.qrcode || d?.base64 || d?.code || null;
        return json({ qr, raw: typeof qr === "string" && qr.startsWith("data:") ? null : qr });
      }
      if (action === "send") {
        const kind = String(body.kind || "");
        const markId = String(body.markId || "");
        let text = String(body.text || "").trim();
        // an older app sends only the template + its values: fill the template here
        if (!text && T[String(body.template || "")] && Array.isArray(body.params)) {
          const t = T[String(body.template)];
          text = t.text.replace(/\{\{(\d+)\}\}/g, (_m, n) => clean(body.params[Number(n) - 1]));
        }
        if (!KINDS.includes(kind) || !markId) return json({ error: "Bad request" }, 400);
        if (!text || text.length > 4000) return json({ error: "The message is empty or too long." }, 400);
        const to = waPhone(body.phone);
        if (!to) return json({ error: "Parent's mobile number is not valid." }, 400);
        const chk = await checkRecord(sb, kind, markId);
        if ("error" in chk) return json({ error: chk.error }, chk.status);

        const r = await owa(`/sessions/${encodeURIComponent(OWA_SESSION)}/messages/send-text`, {
          method: "POST", body: JSON.stringify({ chatId: `${to}@c.us`, text }),
        }, 45000);
        if (!r.ok) return json({ error: `Not sent: ${owaErr(r.data, r.status)}` }, 502);
        const d = r.data?.data ?? r.data;
        const wamid = String(d?.id?._serialized || d?.id?.id || d?.id || d?.messageId || d?.key?.id || crypto.randomUUID());

        const { data: mk, error: mkErr } = await sb.rpc("mark_parent_notified", { p_kind: kind, p_id: markId });
        await admin.from("wa_messages").insert({
          wamid, kind, record_id: markId, student_id: chk.studentId, student_name: chk.studentName, phone_last4: to.slice(-4),
          template: "openwa_text", prev_status: chk.prevStatus, resolved: !!mk?.resolved, sent_by: prof.full_name, status: "sent",
        });
        if (mkErr) return json({ wamid, warning: "Message sent, but the record could not be marked: " + mkErr.message });
        return json({ wamid, resolved: !!mk?.resolved });
      }
      if (action === "setup") return json({ error: "Templates are not needed with your own WhatsApp number." }, 400);
      return json({ error: "Unknown action" }, 400);
    }

    // ---------- status ----------
    if (action === "status") {
      if (!configured) return json({ configured: false });
      const out: Record<string, unknown> = { configured: true, templates: {} };
      try {
        const ph = await graph(`${PHONE_ID}?fields=display_phone_number,verified_name,quality_rating,messaging_limit_tier`);
        out.number = { display: ph.display_phone_number, name: ph.verified_name, quality: ph.quality_rating, tier: ph.messaging_limit_tier };
        const tl = await graph(`${WABA_ID}/message_templates?fields=name,status,language,category,rejected_reason&limit=200`);
        const mine: Record<string, unknown> = {};
        for (const t of tl.data || []) {
          if (T[t.name] && t.language === LANG) mine[t.name] = { status: t.status, category: t.category, reason: t.rejected_reason || "" };
        }
        for (const n of Object.keys(T)) if (!mine[n]) mine[n] = { status: "MISSING" };
        out.templates = mine;
      } catch (e) {
        out.error = (e as Error).message;
      }
      return json(out);
    }

    if (!configured) return json({ error: "WhatsApp API is not set up yet (WA_TOKEN / WA_PHONE_ID / WA_WABA_ID secrets)." }, 400);

    // ---------- setup (create templates) ----------
    if (action === "setup") {
      if (prof.role !== "admin") return json({ error: "Only the admin can create templates." }, 403);
      const tl = await graph(`${WABA_ID}/message_templates?fields=name,language&limit=200`);
      const have = new Set((tl.data || []).filter((t: { language: string }) => t.language === LANG).map((t: { name: string }) => t.name));
      const result: Record<string, string> = {};
      for (const [name, t] of Object.entries(T)) {
        if (have.has(name)) { result[name] = "already there"; continue; }
        try {
          await graph(`${WABA_ID}/message_templates`, {
            method: "POST",
            body: JSON.stringify({
              name, language: LANG, category: "UTILITY", parameter_format: "positional",
              components: [{ type: "BODY", text: t.text, example: { body_text: [t.example] } }],
            }),
          });
          result[name] = "submitted";
        } catch (e) { result[name] = "error: " + (e as Error).message; }
      }
      return json({ result });
    }

    // ---------- send ----------
    if (action === "send") {
      const kind = String(body.kind || "");
      const markId = String(body.markId || "");
      const tname = String(body.template || "");
      const t = T[tname];
      if (!KINDS.includes(kind) || !markId) return json({ error: "Bad request" }, 400);
      if (!t) return json({ error: "Unknown message template" }, 400);
      const params: string[] = Array.isArray(body.params) ? body.params.map((p: unknown) => clean(p)) : [];
      if (params.length !== t.params) return json({ error: "Wrong message data" }, 400);
      const to = waPhone(body.phone);
      if (!to) return json({ error: "Parent's mobile number is not valid." }, 400);

      // record must exist and not be sent yet (checked with the user's own rights)
      const chk = await checkRecord(sb, kind, markId);
      if ("error" in chk) return json({ error: chk.error }, chk.status);
      const { studentId, prevStatus, studentName } = chk;

      const sent = await graph(`${PHONE_ID}/messages`, {
        method: "POST",
        body: JSON.stringify({
          messaging_product: "whatsapp", recipient_type: "individual", to, type: "template",
          template: { name: tname, language: { code: LANG }, components: [{ type: "body", parameters: params.map((text) => ({ type: "text", text })) }] },
        }),
      });
      const wamid = sent?.messages?.[0]?.id;
      if (!wamid) throw new Error("WhatsApp did not accept the message.");

      const { data: mk, error: mkErr } = await sb.rpc("mark_parent_notified", { p_kind: kind, p_id: markId });
      await admin.from("wa_messages").insert({
        wamid, kind, record_id: markId, student_id: studentId, student_name: studentName, phone_last4: to.slice(-4),
        template: tname, prev_status: prevStatus, resolved: !!mk?.resolved, sent_by: prof.full_name,
      });
      if (mkErr) return json({ wamid, warning: "Message sent, but the record could not be marked: " + mkErr.message });
      return json({ wamid, resolved: !!mk?.resolved });
    }

    return json({ error: "Unknown action" }, 400);
  } catch (e) {
    return json({ error: (e as Error).message || "Something went wrong" }, 500);
  }
});
