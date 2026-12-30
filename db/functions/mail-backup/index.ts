// deno-lint-ignore-file
// @ts-nocheck
// mail-backup: asked every night by the admin's own Google script. Gives the whole school as a ZIP locked with the admin's password.
// Nothing leaves this function unlocked. The code is checked in the database; wrong code = nothing.
import * as X from "npm:xlsx@0.18.5";

/* ---------- a ZIP locked with AES-256 (WinZip AE-2: 7-Zip, WinRAR and ZArchiver open it) ----------
   Only web standards and plain code: the server does not have every part of node:crypto. */
const SB = new Uint8Array(256), T = new Uint32Array(256);
for (let p = 1, q = 1, i = 0; i < 255; i++) {
  p = (p ^ (p << 1) ^ (p & 128 ? 0x11b : 0)) & 255; q ^= q << 1; q ^= q << 2; q ^= q << 4; q &= 255; if (q & 128) q ^= 9;
  SB[p] = (q ^ (q << 1 | q >> 7) ^ (q << 2 | q >> 6) ^ (q << 3 | q >> 5) ^ (q << 4 | q >> 4) ^ 0x63) & 255;
}
SB[0] = 0x63;
for (let i = 0; i < 256; i++) { const s = SB[i], d = (s << 1 ^ (s & 128 ? 0x11b : 0)) & 255; T[i] = (d << 24 | s << 16 | s << 8 | (s ^ d)) >>> 0; }
// changes the data in place; the counter of this format starts at 1 and is little-endian
export function aesCtrLE(key: Uint8Array, data: Uint8Array): void {
  const w = new Uint32Array(60), kv = new DataView(key.buffer, key.byteOffset, 32), sub = (x: number) => (SB[x >>> 24] << 24 | SB[x >>> 16 & 255] << 16 | SB[x >>> 8 & 255] << 8 | SB[x & 255]) >>> 0;
  for (let i = 0; i < 8; i++) w[i] = kv.getUint32(i * 4);
  for (let i = 8, rc = 1; i < 60; i++) { let t = w[i - 1]; if (i % 8 === 0) { t = (sub((t << 8 | t >>> 24) >>> 0) ^ rc << 24) >>> 0; rc <<= 1; } else if (i % 8 === 4) t = sub(t); w[i] = w[i - 8] ^ t; }
  const r8 = (x: number) => x >>> 8 | x << 24, r16 = (x: number) => x >>> 16 | x << 16, r24 = (x: number) => x >>> 24 | x << 8, o = new Uint8Array(16);
  for (let at = 0, n = 1; at < data.length; at += 16, n++) {
    let a = ((n & 255) << 24 | (n >>> 8 & 255) << 16 | (n >>> 16 & 255) << 8 | n >>> 24) ^ w[0], b = w[1], c = w[2], d = w[3];
    for (let r = 4; r < 56; r += 4) {
      const e = T[a >>> 24] ^ r8(T[b >>> 16 & 255]) ^ r16(T[c >>> 8 & 255]) ^ r24(T[d & 255]) ^ w[r], f = T[b >>> 24] ^ r8(T[c >>> 16 & 255]) ^ r16(T[d >>> 8 & 255]) ^ r24(T[a & 255]) ^ w[r + 1],
        g = T[c >>> 24] ^ r8(T[d >>> 16 & 255]) ^ r16(T[a >>> 8 & 255]) ^ r24(T[b & 255]) ^ w[r + 2], h = T[d >>> 24] ^ r8(T[a >>> 16 & 255]) ^ r16(T[b >>> 8 & 255]) ^ r24(T[c & 255]) ^ w[r + 3];
      a = e; b = f; c = g; d = h;
    }
    const s = [a, b, c, d];
    for (let i = 0; i < 4; i++) { const x = (SB[s[i] >>> 24] << 24 | SB[s[(i + 1) & 3] >>> 16 & 255] << 16 | SB[s[(i + 2) & 3] >>> 8 & 255] << 8 | SB[s[(i + 3) & 3] & 255]) ^ w[56 + i]; o[i * 4] = x >>> 24; o[i * 4 + 1] = x >>> 16; o[i * 4 + 2] = x >>> 8; o[i * 4 + 3] = x; }
    for (let i = 0, e = Math.min(16, data.length - at); i < e; i++) data[at + i] ^= o[i];
  }
}
const glue = (l: Uint8Array[]) => { const o = new Uint8Array(l.reduce((a, x) => a + x.length, 0)); let i = 0; for (const x of l) { o.set(x, i); i += x.length; } return o; };
export async function lockedZip(name: string, data: Uint8Array, pass: string, at = new Date()): Promise<Uint8Array> {
  const enc = new Uint8Array(await new Response(new Blob([data]).stream().pipeThrough(new CompressionStream("deflate-raw"))).arrayBuffer()), salt = crypto.getRandomValues(new Uint8Array(16));
  const base = await crypto.subtle.importKey("raw", new TextEncoder().encode(pass), "PBKDF2", false, ["deriveBits"]);
  const k = new Uint8Array(await crypto.subtle.deriveBits({ name: "PBKDF2", hash: "SHA-1", salt, iterations: 1000 }, base, 528));
  aesCtrLE(k.slice(0, 32), enc);
  const hk = await crypto.subtle.importKey("raw", k.slice(32, 64), { name: "HMAC", hash: "SHA-1" }, false, ["sign"]);
  const mac = new Uint8Array(await crypto.subtle.sign("HMAC", hk, enc)).slice(0, 10);
  const nm = new TextEncoder().encode(name), size = enc.length + 28, ist = new Date(at.getTime() + 19800000);
  const extra = new Uint8Array([0x01, 0x99, 7, 0, 2, 0, 0x41, 0x45, 3, 8, 0]), common = new Uint8Array(26), v = new DataView(common.buffer);
  v.setUint16(0, 51, true); v.setUint16(2, 0x0801, true); v.setUint16(4, 99, true);
  v.setUint16(6, ist.getUTCHours() << 11 | ist.getUTCMinutes() << 5 | ist.getUTCSeconds() >> 1, true); v.setUint16(8, (ist.getUTCFullYear() - 1980) << 9 | (ist.getUTCMonth() + 1) << 5 | ist.getUTCDate(), true);
  v.setUint32(14, size, true); v.setUint32(18, data.length, true); v.setUint16(22, nm.length, true); v.setUint16(24, extra.length, true);
  const local = glue([new Uint8Array([80, 75, 3, 4]), common, nm, extra, salt, k.slice(64, 66), enc, mac]), cen = glue([new Uint8Array([80, 75, 1, 2, 51, 0]), common, new Uint8Array(14), nm, extra]);
  const end = new Uint8Array(22), e = new DataView(end.buffer); end.set([80, 75, 5, 6]); e.setUint16(8, 1, true); e.setUint16(10, 1, true); e.setUint32(12, cen.length, true); e.setUint32(16, local.length, true);
  return glue([local, cen, end]);
}

/* ---------- the same Excel as Settings → Backup of the app ---------- */
function fmtDay(d: any): any {
    if (!d)
        return "—";
    const [y, m, day] = String(d).slice(0, 10).split("-").map(Number);
    if (!y)
        return "—";
    const months = ["Jan", "Feb", "Mar", "Apr", "May", "Jun", "Jul", "Aug", "Sep", "Oct", "Nov", "Dec"];
    return `${String(day).padStart(2, "0")} ${months[m - 1]} ${y}`;
}
function todayIST(): any {
    // YYYY-MM-DD in IST
    return new Intl.DateTimeFormat("en-CA", { timeZone: "Asia/Kolkata", year: "numeric", month: "2-digit", day: "2-digit" }).format(new Date());
}
function currentSession(date = new Date()) {
    const [y, m] = new Intl.DateTimeFormat("en-CA", { timeZone: "Asia/Kolkata", year: "numeric", month: "2-digit" })
        .format(date).split("-").map(Number);
    const start = m >= 4 ? y : y - 1;
    return `${start}-${String((start + 1) % 100).padStart(2, "0")}`;
}
const by = (rows, k) => new Map((rows || []).map((r) => [r[k], r]));
const day = (d) => (d ? fmtDay(d) : "");
const admSort = (a, b) => String(a.admission_no).localeCompare(String(b.admission_no), "en", { numeric: true });
/** the sheets of the Excel file: [name, columns [label, width, kind], rows] */
function sheets(d: any, dues: any): any {
    const cls = by(d.classes, "id"), stu = by(d.students, "id"), ids = by(d.student_ids, "student_id"), ses = currentSession();
    const rolls = new Map((d.student_rolls || []).filter((r) => r.session === ses).map((r) => [r.student_id, r.roll_no]));
    const route = by(d.bus_routes, "id"), bus = new Map((d.bus_students || []).map((b) => [b.student_id, route.get(b.route_id)?.name || ""]));
    const cl = (id) => cls.get(id)?.name || "";
    const order = (s) => cls.get(s?.class_id)?.sort_order ?? 99;
    const all = [...(d.students || [])].sort((a, b) => (b.is_active - a.is_active) || order(a) - order(b) || admSort(a, b));
    const out = [];
    out.push(["Students", [["Admission no.", 13], ["Roll no.", 9], ["Name", 24], ["Class", 13], ["Section", 8], ["Medium", 9], ["Father", 22], ["Mother", 22], ["Mobile", 13],
            ["Village / address", 22], ["Date of birth", 13], ["Gender", 8], ["Category", 10], ["Admission date", 14], ["PEN", 14], ["APAAR", 15], ["Samagra ID", 12], ["Bus route", 16], ["Status", 9]],
        all.map((s) => {
            const i = ids.get(s.id) || {};
            return [s.admission_no, rolls.get(s.id) || "", s.full_name, cl(s.class_id), s.section || "", s.medium || "", s.father_name || "", s.mother_name || "",
                s.parent_phone || "", s.address || "", day(s.date_of_birth), s.gender || "", i.category || "", day(i.admission_date), i.pen || "", i.apaar_id || "", i.sssm_id || "", bus.get(s.id) || "", s.is_active ? "Studying" : "Left"];
        })]);
    const pays = [...(d.fee_payments || [])].sort((a, b) => String(a.paid_on).localeCompare(b.paid_on) || a.id - b.id);
    const good = pays.filter((p) => !p.cancelled);
    out.push(["Fees received", [["Receipt no.", 15], ["Date", 13], ["Admission no.", 13], ["Name", 24], ["Class", 13], ["Session", 10], ["Amount", 11, "rs"], ["Fine", 8, "rs"], ["Mode", 10], ["Reference", 16], ["Received by", 18], ["Cancelled", 10], ["Reason", 26]],
        [...pays.map((p) => { const s = stu.get(p.student_id) || {}; return [p.receipt_no, day(p.paid_on), s.admission_no || "", s.full_name || "", cl(s.class_id), p.session, Number(p.amount), Number(p.fine || 0), p.mode || "", p.reference || "", p.received_by || "", p.cancelled ? "Yes" : "", p.cancel_reason || ""]; }),
            [], ["TOTAL (without cancelled)", "", "", "", "", "", good.reduce((a, p) => a + Number(p.amount), 0), good.reduce((a, p) => a + Number(p.fine || 0), 0)]]]);
    if (dues) {
        const r = [...dues.rows].sort((a, b) => order(stu.get(a.student_id)) - order(stu.get(b.student_id)) || admSort(a, b));
        const sum = (k) => r.reduce((a, x) => a + Number(x[k] || 0), 0);
        out.push(["Fees pending", [["Admission no.", 13], ["Name", 24], ["Class", 13], ["Father", 22], ["Mobile", 13], ["Fee of the year", 14, "rs"], ["Concession", 11, "rs"], ["Paid", 11, "rs"], ["Due now", 11, "rs"], ["Left for the year", 15, "rs"], ["Last payment", 13]],
            [...r.map((x) => [x.admission_no, x.full_name, x.class_name, x.father_name || "", x.parent_phone || "", Number(x.year_total), Number(x.concession), Number(x.paid), Number(x.balance_now), Number(x.balance_year), day(x.last_payment)]),
                [], ["TOTAL", "", "", "", "", sum("year_total"), sum("concession"), sum("paid"), sum("balance_now"), sum("balance_year")]]]);
    }
    // one sheet for each exam: a line for each child, a column for each subject
    const subj = by(d.result_subjects, "id"), exams = [...(d.result_exams || [])].sort((a, b) => String(a.session).localeCompare(b.session) || a.sort - b.sort);
    for (const e of exams) {
        const subs = [...new Set((d.result_subjects || []).filter((s) => s.exam_id === e.id).sort((a, b) => a.sort - b.sort).map((s) => s.subject))], m = new Map();
        for (const k of d.result_marks || []) {
            const s = subj.get(k.subject_id);
            if (s?.exam_id !== e.id)
                continue;
            const v = k.absent ? "AB" : k.grade || (k.theory == null && k.practical == null ? "" : Number(k.theory || 0) + Number(k.practical || 0));
            if (v === "")
                continue;
            const key = `${k.student_id}|${s.class_id}`;
            if (!m.has(key))
                m.set(key, { s: stu.get(k.student_id) || {}, c: s.class_id, v: {} });
            m.get(key).v[s.subject] = v;
        }
        if (!m.size)
            continue;
        const used = subs.filter((x) => [...m.values()].some((r) => r.v[x] !== undefined));
        out.push([`Marks ${e.name}${exams.some((x) => x !== e && x.name === e.name) ? ` ${e.session}` : ""}`, [["Admission no.", 13], ["Name", 24], ["Class", 13], ...used.map((x) => [x, Math.max(9, x.length + 2)])],
            [...m.values()].sort((a, b) => (cls.get(a.c)?.sort_order ?? 99) - (cls.get(b.c)?.sort_order ?? 99) || admSort(a.s, b.s)).map((r) => [r.s.admission_no || "", r.s.full_name || "", cl(r.c), ...used.map((x) => r.v[x] ?? "")])]);
    }
    // attendance: absent days of each month, and out of how many
    const months = [...new Set((d.attendance_days || []).map((a) => a.date.slice(0, 7)))].sort(), open = {}, off = {};
    for (const a of d.attendance_days || []) {
        const k = `${a.class_id}|${a.date.slice(0, 7)}`;
        open[k] = (open[k] || 0) + 1;
    }
    for (const a of d.attendance_marks || []) {
        const k = `${a.student_id}|${a.date.slice(0, 7)}`, w = a.status === "half" ? 0.5 : 1;
        off[k] = (off[k] || 0) + w;
    }
    if (months.length) {
        const mn = (x) => new Date(`${x}-15T00:00:00Z`).toLocaleDateString("en-GB", { month: "short", year: "numeric" });
        out.push(["Attendance", [["Admission no.", 13], ["Name", 24], ["Class", 13], ...months.flatMap((x) => [[`${mn(x)} – days`, 15], [`${mn(x)} – absent`, 17]])],
            all.filter((s) => s.is_active).map((s) => [s.admission_no, s.full_name, cl(s.class_id), ...months.flatMap((x) => [open[`${s.class_id}|${x}`] || "", open[`${s.class_id}|${x}`] ? off[`${s.id}|${x}`] || 0 : ""])])]);
    }
    out.push(["Complaints", [["Complaint no.", 16], ["Date", 13], ["Admission no.", 13], ["Name", 24], ["Class", 13], ["Category", 20], ["What happened", 50], ["Teacher", 20], ["Status", 12], ["Action taken", 40]],
        [...(d.complaints || [])].sort((a, b) => String(a.complaint_date).localeCompare(b.complaint_date)).map((c) => [c.complaint_no, day(c.complaint_date), c.admission_no || "", c.student_name || "", c.class_name || "", (c.categories?.length ? c.categories.join(", ") : c.category) || "", c.description || "", c.teacher_name || c.reporter_name || "", c.status || "", c.action_taken || ""])]);
    const ph = by(d.teacher_contacts, "teacher_dir_id");
    out.push(["Teachers", [["Name", 24], ["Subject", 20], ["Class teacher of", 16], ["Mobile", 13], ["Status", 9]],
        [...(d.teacher_directory || [])].sort((a, b) => a.name.localeCompare(b.name)).map((t) => [t.name, t.subject || "", cl(t.home_class_id), ph.get(t.id)?.phone || "", t.is_active ? "Working" : "Left"])]);
    return out;
}
function excel(d: any, dues: any, school: any): any {
    const wb = X.utils.book_new(), list = sheets(d, dues);
    const count = (r) => (r.findIndex((x) => !x.length) + 1 || r.length + 1) - 1;
    const first = X.utils.aoa_to_sheet([[school], ["BACKUP"], [`Made by itself for Gmail on ${fmtDay(todayIST())}`], [], ["Sheet", "Lines"], ...list.map(([n, , r]) => [n, count(r)]), [],
        ["Aadhaar and bank numbers are not in this Excel file. They are in the full backup file."], ["This file has children's details. Do not send it on WhatsApp."]]);
    first["!cols"] = [{ wch: 26 }, { wch: 10 }];
    X.utils.book_append_sheet(wb, first, "Read first");
    for (const [name, cols, rows] of list) {
        const ws = X.utils.aoa_to_sheet([cols.map((c) => c[0]), ...rows]);
        ws["!cols"] = cols.map((c) => ({ wch: c[1] }));
        ws["!autofilter"] = { ref: X.utils.encode_range({ s: { r: 0, c: 0 }, e: { r: count(rows), c: cols.length - 1 } }) };
        cols.forEach((c, i) => { if (c[2] === "rs")
            for (let r = 1; r <= rows.length; r++) {
                const x = ws[X.utils.encode_cell({ r, c: i })];
                if (x && x.t === "n")
                    x.z = "#,##0";
            } });
        X.utils.book_append_sheet(wb, ws, name.replace(/[\\/?*[\]:]/g, " ").slice(0, 31));
    }
    return new Uint8Array(X.write(wb, { bookType: "xlsx", type: "array", compression: true }));
}

const ONLY = ["students", "student_ids", "classes", "student_rolls", "bus_routes", "bus_students", "fee_payments", "result_subjects", "result_exams", "result_marks",
  "attendance_days", "attendance_marks", "complaints", "teacher_contacts", "teacher_directory"];
const say = (o: unknown, status = 200) => new Response(JSON.stringify(o), { status, headers: { "Content-Type": "application/json" } });
class Stop extends Error { constructor(public why: string, public code = 400) { super(why); } }

export async function handle(req: Request, env: (k: string) => string | undefined, net: typeof fetch): Promise<Response> {
  if (req.method !== "POST") return say({ why: "post" }, 405);
  let b: any; try { b = JSON.parse((await req.text()).slice(0, 2000)); } catch { return say({ why: "form" }, 400); }
  if (!/^[0-9a-f]{64}$/.test(String(b?.code || ""))) return say({ why: "code" }, 403);
  const key = env("SUPABASE_SERVICE_ROLE_KEY")!, url = env("SUPABASE_URL")!;
  const rpc = async (f: string, p: Record<string, unknown>) => {
    const r = await net(`${url}/rest/v1/rpc/${f}`, { method: "POST", headers: { apikey: key, Authorization: `Bearer ${key}`, "Content-Type": "application/json" }, body: JSON.stringify({ p_code: b.code, ...p }) });
    const t = await r.text(); if (r.ok) return t ? JSON.parse(t) : null;
    let m = ""; try { m = JSON.parse(t).message || ""; } catch { /* not json */ }
    if (m === "code") throw new Stop("code", 403);
    if (m === "admin") throw new Stop("admin", 403);
    console.error(f, r.status, m.slice(0, 200)); throw new Stop("database", 502);
  };
  try {
    if (b.do === "done") { await rpc("mail_backup_done", { p_rows: Number(b.rows) || 0, p_bytes: Number(b.bytes) || 0, p_error: b.error ? String(b.error).slice(0, 200) : null }); return say({ ok: true }); }
    if (b.do !== "full" && b.do !== "excel") return say({ why: "form" }, 400);
    const now = await rpc("mail_backup_begin", {}); if (now.why) throw new Stop(now.why, 429);
    const full = b.do === "full", list = now.tables.filter((t: any) => full || ONLY.includes(t.t)), d: Record<string, any[]> = {};
    const read = async ({ t }: { t: string }) => {
      const rows: any[] = []; let n = 0;
      do { const r = await rpc("mail_backup_part", { p_table: t, p_from: rows.length, p_n: 2000 }); n = r.n; for (const x of r.rows) rows.push(x); if (!r.rows.length) break; } while (rows.length < n);
      if (rows.length !== n) throw new Stop("busy", 409);
      d[t] = rows;
    };
    for (let i = 0; i < list.length; i += 6) await Promise.all(list.slice(i, i + 6).map(read));
    const lines = list.reduce((a: number, t: any) => a + d[t.t].length, 0), day1 = todayIST(), nm = String(now.school || "School").replace(/[^A-Za-z0-9]+/g, "_").replace(/^_+|_+$/g, "").slice(0, 40) || "School";
    let file: Uint8Array, name: string;
    if (full) {
      const tables = Object.fromEntries(list.map((t: any) => [t.t, d[t.t]]));
      file = new TextEncoder().encode(JSON.stringify({ kind: "SHSP full backup", version: 1, school: now.school, taken_at: now.at, counts: Object.fromEntries(list.map((t: any) => [t.t, d[t.t].length])), tables }));
      name = `Full_Backup_${nm}_${day1}.json`;   // not .gz: Gmail refuses an archive inside a locked archive
    } else {
      let dues = null; if (now.fees) dues = await rpc("mail_backup_dues", {});
      file = excel(d, dues, String(now.school || "")); name = `Backup_${nm}_${day1}.xlsx`;
    }
    const zip = await lockedZip(name, file, now.pass);
    return new Response(zip, { headers: { "Content-Type": "application/zip", "Cache-Control": "no-store", "X-Name": name.replace(/\.\w+$/, ".zip"), "X-Rows": String(lines) } });
  } catch (e) {
    if (e instanceof Stop) return say({ why: e.why }, e.code);
    console.error(String(e?.stack || e).slice(0, 500)); return say({ why: "server" }, 500);
  }
}
const D = (globalThis as any).Deno;
if (D?.serve) D.serve((r: Request) => handle(r, (k) => D.env.get(k), fetch));
