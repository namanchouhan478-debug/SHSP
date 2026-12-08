// ai-summary — one student's AI summary from the last 12 months of daily
// records (complaints + good work) and monthly progress / attendance.
// Only ADMIN / OFFICE. The student's name, phone and internal notes are NOT
// sent to the AI — only dates, categories, descriptions and ratings.
// The answer is kept in ai_summaries and reused until the records change.
// Secret: GEMINI_API_KEY.
import { createClient } from "npm:@supabase/supabase-js@2";

const CORS = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers": "authorization, x-client-info, apikey, content-type",
  "Access-Control-Allow-Methods": "POST, OPTIONS",
};
const json = (body: unknown, status = 200) =>
  new Response(JSON.stringify(body), { status, headers: { ...CORS, "Content-Type": "application/json" } });

const MODELS = ["gemini-flash-lite-latest", "gemini-3.5-flash-lite", "gemini-flash-latest"];
const SCHEMA = {
  type: "OBJECT",
  properties: {
    overall: { type: "STRING", enum: ["good", "mixed", "concern"] },
    headline: { type: "STRING" },
    strengths: { type: "ARRAY", items: { type: "STRING" } },
    concerns: { type: "ARRAY", items: { type: "STRING" } },
    trend: { type: "STRING", enum: ["improving", "steady", "worse", "unknown"] },
    trend_note: { type: "STRING" },
    suggestion: { type: "STRING" },
    parent_tip: { type: "STRING" },
  },
  required: ["overall", "headline", "strengths", "concerns", "trend", "trend_note", "suggestion", "parent_tip"],
};

async function sha(text: string) {
  const h = new Uint8Array(await crypto.subtle.digest("SHA-256", new TextEncoder().encode(text)));
  return Array.from(h, (b) => b.toString(16).padStart(2, "0")).join("");
}
const cut = (v: unknown, n: number) => String(v ?? "").replace(/\s+/g, " ").trim().slice(0, n);

Deno.serve(async (req) => {
  if (req.method === "OPTIONS") return new Response("ok", { headers: CORS });
  if (req.method !== "POST") return json({ error: "Use POST" }, 405);
  try {
    const auth = req.headers.get("Authorization") || "";
    const token = auth.replace(/^Bearer\s+/i, "");
    if (!token) return json({ error: "Please log in again." }, 401);
    const sb = createClient(Deno.env.get("SUPABASE_URL")!, Deno.env.get("SUPABASE_ANON_KEY")!, {
      global: { headers: { Authorization: auth } }, auth: { persistSession: false },
    });
    const { data: u } = await sb.auth.getUser(token);
    if (!u?.user) return json({ error: "Please log in again." }, 401);
    const { data: prof } = await sb.from("profiles").select("role, is_active, full_name").eq("id", u.user.id).maybeSingle();
    if (!prof?.is_active || !["admin", "office_staff"].includes(prof.role)) return json({ error: "AI summary is only for admin / office." }, 403);
    // CodeNest: the school may have AI turned off, or be suspended
    const { data: ms } = await sb.rpc("my_school");
    if (ms?.status === "suspended" && !ms?.is_developer) return json({ error: "Your school's subscription has ended. Please contact CodeNest." }, 403);
    if (ms?.features?.ai === false) return json({ error: "AI is not turned on for your school." }, 403);
    const admin = createClient(Deno.env.get("SUPABASE_URL")!, Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!, { auth: { persistSession: false } });

    const body = await req.json().catch(() => ({}));
    const sid = String(body?.student_id || "");
    const lang = body?.lang === "en" ? "en" : "hi";
    if (!/^[0-9a-f-]{36}$/i.test(sid)) return json({ error: "Bad request" }, 400);

    const since = new Date(Date.now() - 365 * 864e5).toISOString().slice(0, 10);
    const [c, m, s] = await Promise.all([
      sb.from("complaints").select("complaint_date, record_type, categories, subjects, status, description, action_taken")
        .eq("student_id", sid).eq("is_archived", false).gte("complaint_date", since).order("complaint_date", { ascending: false }).limit(150),
      sb.from("monthly_progress").select("month, subject, behaviour, studies, observation")
        .eq("student_id", sid).gte("month", since.slice(0, 7) + "-01").order("month", { ascending: false }).limit(150),
      sb.from("monthly_summary").select("month, working_days, present_days, principal_remark")
        .eq("student_id", sid).gte("month", since.slice(0, 7) + "-01").order("month", { ascending: false }).limit(24),
    ]);
    if (c.error || m.error || s.error) return json({ error: (c.error || m.error || s.error)!.message }, 500);
    const recs = c.data || [], mons = m.data || [], sums = s.data || [];
    if (!recs.length && !mons.length && !sums.some((x) => x.present_days != null || x.principal_remark)) {
      return json({ empty: true });
    }

    // compact text for the AI (no names, no phone, no internal notes)
    const lines: string[] = [];
    lines.push(`Today: ${new Date().toISOString().slice(0, 10)}`);
    lines.push(`DAILY RECORDS (${recs.length}, newest first):`);
    for (const r of recs) {
      lines.push(`- ${r.complaint_date} | ${r.record_type === "appreciation" ? "GOOD WORK" : "COMPLAINT"} | ${(r.categories || []).join(", ")}` +
        `${(r.subjects || []).length ? ` | subject: ${r.subjects.join(", ")}` : ""} | status: ${r.status || "-"} | ${cut(r.description, 260)}` +
        `${r.action_taken ? ` | action: ${cut(r.action_taken, 120)}` : ""}`);
    }
    lines.push(`MONTHLY PROGRESS (behaviour / studies / teacher observation):`);
    for (const x of mons) lines.push(`- ${String(x.month).slice(0, 7)} | ${x.subject} | behaviour: ${x.behaviour || "-"} | studies: ${x.studies || "-"} | ${cut(x.observation, 200)}`);
    lines.push(`ATTENDANCE & PRINCIPAL REMARK:`);
    for (const x of sums) {
      if (x.present_days == null && !x.principal_remark) continue;
      lines.push(`- ${String(x.month).slice(0, 7)} | ${x.present_days != null ? `present ${x.present_days}${x.working_days ? ` of ${x.working_days} days` : " days"}` : "attendance -"}` +
        `${x.principal_remark ? ` | principal: ${cut(x.principal_remark, 200)}` : ""}`);
    }
    const data = lines.join("\n");
    const fp = await sha(lang + "|v1|" + data.replace(/^Today: .*\n/, ""));

    if (!body?.force) {
      const { data: old } = await admin.from("ai_summaries").select("fingerprint, summary, created_at").eq("student_id", sid).eq("lang", lang).maybeSingle();
      if (old && old.fingerprint === fp) return json({ summary: old.summary, created_at: old.created_at, cached: true, records: recs.length });
    }

    const key = Deno.env.get("GEMINI_API_KEY");
    if (!key) return json({ error: "The AI key is not set yet." }, 500);
    const language = lang === "hi" ? "simple, clear Hindi in Devanagari (English school words like homework, test, uniform are fine)" : "simple, clear English";
    const prompt =
      "You are helping the principal of an Indian school understand ONE student quickly. Below are the student's records for the last 12 months. " +
      `Write in ${language}. Refer to the student as "बच्चा"/"the student" (no name). Be fair and balanced: mention good things first, ` +
      "base everything ONLY on the records (do not invent), give counts and months where useful (e.g. '3 homework complaints in November'). " +
      "Return JSON: overall (good = mostly positive, mixed, concern = needs attention); headline (one sentence); strengths (0–4 short points); " +
      "concerns (0–4 short points, most important first); trend (improving / steady / worse / unknown, comparing recent months with earlier ones) and trend_note (one sentence); " +
      "suggestion (one or two practical steps for the school); parent_tip (one kind, practical sentence the school can tell the parents).\n\n" + data;

    let lastErr = "";
    for (const model of MODELS) {
      const r = await fetch(`https://generativelanguage.googleapis.com/v1beta/models/${model}:generateContent`, {
        method: "POST",
        headers: { "x-goog-api-key": key, "Content-Type": "application/json" },
        body: JSON.stringify({
          contents: [{ role: "user", parts: [{ text: prompt }] }],
          generationConfig: { temperature: 0.2, maxOutputTokens: 1200, responseMimeType: "application/json", responseSchema: SCHEMA },
        }),
      });
      if (r.ok) {
        const d = await r.json();
        const txt = (d?.candidates?.[0]?.content?.parts || [])
          .filter((p: { thought?: boolean; text?: string }) => !p.thought && p.text).map((p: { text: string }) => p.text).join("").trim();
        let out: Record<string, unknown> | null = null;
        try { out = JSON.parse(txt.replace(/^```(?:json)?\s*|\s*```$/g, "")); } catch { /* next model */ }
        if (!out) { lastErr = "unreadable answer"; continue; }
        const list = (v: unknown) => (Array.isArray(v) ? v.map((x) => cut(x, 300)).filter(Boolean).slice(0, 5) : []);
        const summary = {
          overall: ["good", "mixed", "concern"].includes(String(out.overall)) ? out.overall : "mixed",
          headline: cut(out.headline, 300), strengths: list(out.strengths), concerns: list(out.concerns),
          trend: ["improving", "steady", "worse", "unknown"].includes(String(out.trend)) ? out.trend : "unknown",
          trend_note: cut(out.trend_note, 300), suggestion: cut(out.suggestion, 500), parent_tip: cut(out.parent_tip, 400),
        };
        const now = new Date().toISOString();
        await admin.from("ai_summaries").upsert({ student_id: sid, lang, fingerprint: fp, summary, records: recs.length + mons.length, created_by: prof.full_name, created_at: now });
        return json({ summary, created_at: now, cached: false, records: recs.length });
      }
      lastErr = `${r.status}`;
      if (r.status === 429) return json({ error: "The free AI limit is used up for now. Please try again later." }, 429);
      if (r.status === 400 || r.status === 401 || r.status === 403) {
        const t = await r.text();
        if (/API key|PERMISSION|UNAUTHENTICATED/i.test(t)) return json({ error: "The AI key is not working. A new key is needed." }, 500);
      }
    }
    return json({ error: `AI is not working right now (${lastErr}). Please try again later.` }, 502);
  } catch (e) {
    return json({ error: `AI error: ${(e as Error).message}` }, 500);
  }
});
