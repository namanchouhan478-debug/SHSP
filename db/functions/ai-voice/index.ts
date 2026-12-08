// ai-voice — "Speak to fill": a teacher speaks a complaint / good remark,
// Gemini turns the recording into form fields (student name, class, category,
// subject, description). Nothing is saved here: the teacher checks the form
// and submits it herself. Any logged-in, active user may call it.
// Secret needed: GEMINI_API_KEY (already set for ai-rewrite).
import { createClient } from "npm:@supabase/supabase-js@2";

const CORS = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers": "authorization, x-client-info, apikey, content-type",
  "Access-Control-Allow-Methods": "POST, OPTIONS",
};
const json = (body: unknown, status = 200) =>
  new Response(JSON.stringify(body), { status, headers: { ...CORS, "Content-Type": "application/json" } });

const MODELS = ["gemini-flash-lite-latest", "gemini-3.5-flash-lite", "gemini-flash-latest"];
const MAX_B64 = 4_000_000; // ≈ 3 MB of audio (more than 60 s of 16 kHz mono WAV)

const strList = (v: unknown, max = 40) =>
  Array.isArray(v) ? v.map((x) => String(x ?? "").slice(0, 60)).filter(Boolean).slice(0, max) : [];

const SCHEMA = {
  type: "OBJECT",
  properties: {
    transcript: { type: "STRING" },
    record_type: { type: "STRING", enum: ["complaint", "good"] },
    student_name: { type: "STRING" },
    student_name_hi: { type: "STRING" },
    class_name: { type: "STRING" },
    section: { type: "STRING" },
    categories: { type: "ARRAY", items: { type: "STRING" } },
    subjects: { type: "ARRAY", items: { type: "STRING" } },
    description: { type: "STRING" },
  },
  required: ["transcript", "record_type", "student_name", "class_name", "categories", "subjects", "description"],
};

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
    const { data: prof } = await sb.from("profiles").select("is_active").eq("id", u.user.id).maybeSingle();
    if (!prof?.is_active) return json({ error: "Your account is not active." }, 403);
    // CodeNest: the school may have AI turned off, or be suspended
    const { data: ms } = await sb.rpc("my_school");
    if (ms?.status === "suspended" && !ms?.is_developer) return json({ error: "Your school's subscription has ended. Please contact CodeNest." }, 403);
    if (ms?.features?.ai === false) return json({ error: "AI is not turned on for your school." }, 403);

    const body = await req.json().catch(() => ({}));
    const audio = String(body?.audio || "");
    const mime = /^audio\/(wav|x-wav|mp3|mpeg|ogg|flac|aac|webm|mp4)$/.test(String(body?.mime)) ? String(body.mime) : "audio/wav";
    if (!audio || audio.length < 2000) return json({ error: "The recording is too short. Please speak again." }, 400);
    if (audio.length > MAX_B64) return json({ error: "The recording is too long. Please keep it under 1 minute." }, 400);
    const classes = strList(body?.classes);
    const cats = strList(body?.categories);
    const goodCats = strList(body?.good_categories);
    const subjects = strList(body?.subjects);

    const key = Deno.env.get("GEMINI_API_KEY");
    if (!key) return json({ error: "The AI key is not set yet." }, 500);

    const prompt =
      "You are filling a school record form from a teacher's voice note (Indian school, the teacher speaks Hindi, Hinglish, a local dialect or English). " +
      "Listen and return JSON only:\n" +
      "- transcript: what the teacher said, written in the script she used (Devanagari for Hindi).\n" +
      "- record_type: \"good\" if it praises the student (good work), otherwise \"complaint\".\n" +
      "- student_name: the student's name in English letters the way an Indian school register would spell it (e.g. \"Rahul Sharma\"); empty if not said.\n" +
      "- student_name_hi: the same name in Devanagari; empty if not said.\n" +
      `- class_name: exactly one of ${JSON.stringify(classes)} if the class was said (\"paanchvi\" / \"5th\" / \"class 5\" → \"Class 5\", KG1 → LKG, KG2 → UKG), else empty.\n` +
      "- section: the section letter if said (A/B/C), else empty.\n" +
      `- categories: for a complaint choose 1–2 from ${JSON.stringify(cats)}; for good work choose 1–2 from ${JSON.stringify(goodCats)}. Use exactly these words.\n` +
      `- subjects: subjects mentioned, only from ${JSON.stringify(subjects)} (maths/ganit → Maths, angrezi → English, vigyan → Science); empty if none.\n` +
      "- description: a clear, polite, factual note of what happened, 1–3 short sentences, in simple Hindi (Devanagari) if she spoke Hindi or Hinglish, " +
      "else English. Do not include the student's name or class in it. Do not add facts she did not say.";

    let lastErr = "";
    for (const model of MODELS) {
      const r = await fetch(`https://generativelanguage.googleapis.com/v1beta/models/${model}:generateContent`, {
        method: "POST",
        headers: { "x-goog-api-key": key, "Content-Type": "application/json" },
        body: JSON.stringify({
          contents: [{ role: "user", parts: [{ text: prompt }, { inline_data: { mime_type: mime, data: audio } }] }],
          generationConfig: { temperature: 0.1, maxOutputTokens: 800, responseMimeType: "application/json", responseSchema: SCHEMA },
        }),
      });
      if (r.ok) {
        const d = await r.json();
        const txt = (d?.candidates?.[0]?.content?.parts || [])
          .filter((p: { thought?: boolean; text?: string }) => !p.thought && p.text).map((p: { text: string }) => p.text).join("").trim();
        let out: Record<string, unknown> | null = null;
        try { out = JSON.parse(txt.replace(/^```(?:json)?\s*|\s*```$/g, "")); } catch { /* try next model */ }
        if (!out) { lastErr = "unreadable answer"; continue; }
        const s = (v: unknown, n = 200) => String(v ?? "").trim().slice(0, n);
        const okCats = new Set([...cats, ...goodCats]);
        return json({
          transcript: s(out.transcript, 1500),
          record_type: out.record_type === "good" ? "good" : "complaint",
          student_name: s(out.student_name, 100),
          student_name_hi: s(out.student_name_hi, 100),
          class_name: classes.includes(s(out.class_name)) ? s(out.class_name) : "",
          section: s(out.section, 5).toUpperCase(),
          categories: strList(out.categories).filter((c) => okCats.has(c)).slice(0, 3),
          subjects: strList(out.subjects).filter((c) => subjects.includes(c)),
          description: s(out.description, 2000),
        });
      }
      lastErr = `${r.status}`;
      if (r.status === 429) return json({ error: "The free AI limit is used up for now. Please fill the form by typing." }, 429);
      if (r.status === 400 || r.status === 401 || r.status === 403) {
        const t = await r.text();
        if (/API key|PERMISSION|UNAUTHENTICATED/i.test(t)) return json({ error: "The AI key is not working. A new key is needed." }, 500);
        lastErr = "400";
      }
    }
    return json({ error: `AI could not understand the recording right now (${lastErr}). Please try again or type.` }, 502);
  } catch (e) {
    return json({ error: `AI error: ${(e as Error).message}` }, 500);
  }
});
