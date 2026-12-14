"""Hindi voice with Gemini TTS (Google AI Studio key in the GitHub secret GEMINI_API_KEY).
usage: python3 voice/tts.py <lines.txt> <out.wav> [voice]
All lines go in one request (free tier allows few requests a day); the lines are split later by their pauses."""
import base64, json, os, sys, time, urllib.request, urllib.error, wave

key = os.environ.get("GEMINI_API_KEY", "").strip()
if not key:
    sys.exit("GEMINI_API_KEY secret is missing: add it in GitHub → Settings → Secrets and variables → Actions")
src, out = sys.argv[1], sys.argv[2]
voice = sys.argv[3] if len(sys.argv) > 3 else "Kore"
lines = [l.strip() for l in open(src, encoding="utf-8") if l.strip()]
style = ("Read aloud in Hindi, in a warm, friendly and clear female teacher's voice, at a calm, moderate pace. "
         "Read each line exactly as written, and after every line pause for about one and a half seconds.")
text = style + "\n\n" + "\n".join(lines)
MODELS = ["gemini-2.5-flash-preview-tts", "gemini-3.1-flash-tts-preview", "gemini-2.5-pro-preview-tts"]
body = {"contents": [{"parts": [{"text": text}]}],
        "generationConfig": {"responseModalities": ["AUDIO"],
                             "speechConfig": {"voiceConfig": {"prebuiltVoiceConfig": {"voiceName": voice}}}}}
last = None
for model in MODELS:
    for attempt in range(3):
        req = urllib.request.Request(f"https://generativelanguage.googleapis.com/v1beta/models/{model}:generateContent",
                                     data=json.dumps(body).encode(), method="POST",
                                     headers={"Content-Type": "application/json", "x-goog-api-key": key})
        try:
            with urllib.request.urlopen(req, timeout=600) as r:
                res = json.load(r)
            part = res["candidates"][0]["content"]["parts"][0]["inlineData"]
            pcm = base64.b64decode(part["data"])
            rate = 24000
            mt = part.get("mimeType", "")
            if "rate=" in mt: rate = int(mt.split("rate=")[1].split(";")[0])
            with wave.open(out, "wb") as w:
                w.setnchannels(1); w.setsampwidth(2); w.setframerate(rate); w.writeframes(pcm)
            print(f"ok model={model} voice={voice} seconds={len(pcm) / 2 / rate:.1f}")
            sys.exit(0)
        except urllib.error.HTTPError as e:
            msg = e.read().decode(errors="replace")[:400]
            last = f"{model}: HTTP {e.code} {msg}"
            print(last)
            if e.code in (429, 500, 503): time.sleep(20); continue
            break
        except Exception as e:
            last = f"{model}: {type(e).__name__} {e}"; print(last); break
sys.exit("TTS failed: " + str(last))
