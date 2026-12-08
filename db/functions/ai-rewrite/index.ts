// ai-rewrite — turns a short teacher note into polite, simple Hindi for a
// WhatsApp message to parents. Only logged-in ADMIN / OFFICE users may call it.
// Only the note text is sent to Gemini (never the student's name, class or phone).
// Secret needed: GEMINI_API_KEY (Supabase → Edge Functions → Secrets).
import { createClient } from "npm:@supabase/supabase-js@2";

const CORS = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers": "authorization, x-client-info, apikey, content-type",
  "Access-Control-Allow-Methods": "POST, OPTIONS",
};
const json = (body: unknown, status = 200) =>
  new Response(JSON.stringify(body), { status, headers: { ...CORS, "Content-Type": "application/json" } });

const MODELS = ["gemini-flash-lite-latest", "gemini-3.5-flash-lite", "gemini-flash-latest"];

const BASE =
  "You rewrite a short note written by an Indian school teacher (often Hinglish, Roman Hindi, broken Hindi or English, may have spelling mistakes) " +
  "into clear, correct, polite, simple Hindi in Devanagari script (always output Hindi, even if the input is English or already Hindi — then just correct and clean it), to be sent to the student's parents on WhatsApp. " +
  "Keep every fact exactly as given; do not add new facts, reasons, names, dates, numbers, threats or punishments. " +
  "Refer to the student as \"आपका बच्चा\" (or \"आपकी बच्ची\" only if the note clearly says girl). " +
  "Keep English school words people use (homework, copy, uniform, test, marks, subject names) when natural. " +
  "No greeting, no sign-off, no emojis, no quotation marks, no headings. Output only the rewritten text, at most 2–3 short sentences.";

const KIND: Record<string, string> = {
  complaint: "This is a complaint/concern about the student. Be respectful and calm, not harsh; you may end with a gentle request to the parents to pay attention.",
  good: "This is praise for good work by the student. Make it warm and encouraging.",
  action: "This describes what the school did about a complaint. State it plainly and politely.",
  observation: "This is the class teacher's monthly observation about the student's studies and behaviour. Keep it balanced and helpful.",
  principal: "This is the principal's monthly remark for the parents. Make it dignified, encouraging and clear.",
  note: "This is a short note from the school office about documents the parents still have to submit (for example a last date). Keep it short, polite and clear.",
};

Deno.serve(async (req) => {
  if (req.method === "OPTIONS") return new Response("ok", { headers: CORS });
  if (req.method !== "POST") return json({ error: "Use POST" }, 405);
  try {
    const auth = req.headers.get("Authorization") || "";
    const token = auth.replace(/^Bearer\s+/i, "");
    if (!token) return json({ error: "Please log in again." }, 401);
    const sb = createClient(Deno.env.get("SUPABASE_URL")!, Deno.env.get("SUPABASE_ANON_KEY")!, {
      global: { headers: { Authorization: auth } },
      auth: { persistSession: false },
    });
    const { data: u } = await sb.auth.getUser(token);
    if (!u?.user) return json({ error: "Please log in again." }, 401);
    const { data: prof } = await sb.from("profiles").select("role, is_active").eq("id", u.user.id).maybeSingle();
    if (!prof?.is_active || !["admin", "office_staff"].includes(prof.role)) {
      return json({ error: "AI is only for admin / office." }, 403);
    }
    // CodeNest: the school may have AI turned off, or be suspended
    const { data: ms } = await sb.rpc("my_school");
    if (ms?.status === "suspended" && !ms?.is_developer) return json({ error: "Your school's subscription has ended. Please contact CodeNest." }, 403);
    if (ms?.features?.ai === false) return json({ error: "AI is not turned on for your school." }, 403);

    const body = await req.json().catch(() => ({}));
    const text = String(body?.text ?? "").trim();
    const kind = KIND[body?.kind] ? body.kind : "complaint";
    if (!text) return json({ error: "Type something first." }, 400);
    if (text.length > 1000) return json({ error: "Text is too long (max 1000 characters)." }, 400);

    const key = Deno.env.get("GEMINI_API_KEY");
    if (!key) return json({ error: "The AI key is not set yet." }, 500);

    let lastErr = "";
    for (const model of MODELS) {
      const r = await fetch(`https://generativelanguage.googleapis.com/v1beta/models/${model}:generateContent`, {
        method: "POST",
        headers: { "x-goog-api-key": key, "Content-Type": "application/json" },
        body: JSON.stringify({
          systemInstruction: { parts: [{ text: `${BASE} ${KIND[kind]}` }] },
          contents: [{ role: "user", parts: [{ text }] }],
          generationConfig: { temperature: 0.3, maxOutputTokens: 400 },
        }),
      });
      if (r.ok) {
        const d = await r.json();
        const out = (d?.candidates?.[0]?.content?.parts || [])
          .filter((p: { thought?: boolean; text?: string }) => !p.thought && p.text)
          .map((p: { text: string }) => p.text).join("").trim().replace(/^["“”']+|["“”']+$/g, "");
        if (out) return json({ text: out.slice(0, 1000) });
        lastErr = "empty answer";
        continue;
      }
      lastErr = `${r.status}`;
      if (r.status === 429) return json({ error: "The free AI limit is used up for now. Try again later, or type the Hindi yourself." }, 429);
      if (r.status === 400 || r.status === 401 || r.status === 403) {
        const t = await r.text();
        if (/API key|PERMISSION|UNAUTHENTICATED/i.test(t)) return json({ error: "The AI key is not working. A new key is needed." }, 500);
      }
      // 404 (model gone) / 5xx → try the next model
    }
    return json({ error: `AI is not working right now (${lastErr}). Please try again later.` }, 502);
  } catch (e) {
    return json({ error: `AI error: ${(e as Error).message}` }, 500);
  }
});
