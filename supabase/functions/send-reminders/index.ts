// Runs once a day (scheduled in phase2.sql). Sends each client an SMS and a call 1 or 2 days
// before their hearing, as each lawyer chose, through the admin's Pakistani sender accounts.
// Works with the lawyer's phone off: the server sends, not the phone.
import { createClient } from "npm:@supabase/supabase-js@2";
import { deliver, loadSenders } from "../_shared/senders.ts";
import { speechUrl, spokenText } from "../_shared/tts.ts";

function showDate(ymd: string) {
  const [y, m, d] = ymd.split("-");
  return `${d}-${m}-${y}`;
}
function daysAway(ymd: string) {
  const today = new Date(new Date().toLocaleString("en-US", { timeZone: "Asia/Karachi" }));
  today.setHours(0, 0, 0, 0);
  const [y, m, d] = ymd.split("-").map(Number);
  return Math.round((new Date(y, m - 1, d).getTime() - today.getTime()) / 86400000);
}

Deno.serve(async (req) => {
  const db = createClient(Deno.env.get("SUPABASE_URL")!, Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!);
  // The daily job sends a secret kept in the database vault; nobody else can start a run.
  const { data: ok } = await db.rpc("cron_secret_ok", { p: req.headers.get("x-cron-secret") ?? "" });
  if (ok !== true) return new Response("forbidden", { status: 403 });

  const { data: due, error } = await db.rpc("due_reminders");
  if (error) return Response.json({ error: error.message }, { status: 500 });
  const senders = await loadSenders(db);

  const report = { due: due.length, sent: 0, failed: 0, left: 0 };
  const started = Date.now();
  type Job = { r: (typeof due)[number]; kind: "sms" | "call" };
  const jobs: Job[] = due.flatMap((r: Job["r"]) => [{ r, kind: "sms" as const }, { r, kind: "call" as const }]);

  // Many messages go out at the same time; each account's own limit is kept in deliver().
  async function run({ r, kind }: Job) {
    const away = daysAway(r.hearing_date);
    const when = away === 1 ? "کل" : "پرسوں";
    const caseText = [r.title, r.case_no && `کیس نمبر ${r.case_no}${r.case_year ? "/" + r.case_year : ""}`]
      .filter(Boolean).join("، ");
    const place = [r.judge && "جج صاحب " + r.judge, r.court_name].filter(Boolean).join("، ") || "عدالت";
    const text = `یاد دہانی: ${r.client_name ? "محترم " + r.client_name + "، " : ""}آپ کے مقدمے ${caseText} کی پیشی ` +
      `${when} ${showDate(r.hearing_date)} کو ${place} میں ہے۔ وکیل ${r.lawyer_name} ${r.lawyer_phone}۔ کیس ڈائری`;
    const key = { case_id: r.case_id, to_phone: r.client_phone, kind, hearing_date: r.hearing_date };
    const { data: prev } = await db.from("reminders").select("status, attempts").match(key).maybeSingle();
    if (prev && (prev.status === "sent" || prev.attempts >= 3)) return;
    let row: Record<string, unknown> = { ...key, lawyer_id: r.lawyer_id, attempts: (prev?.attempts ?? 0) + 1 };
    try {
      const speech = spokenText(r, away);
      const { sender, ref } = await deliver(senders, kind, r.client_phone,
        { text, speech, date: showDate(r.hearing_date), days: String(away) },
        () => speechUrl(db, speech, `${r.case_id}-${r.hearing_date}`));
      row = { ...row, status: "sent", sender_name: sender, provider_ref: ref, error: "" };
      report.sent++;
    } catch (e) {
      const msg = String(e);
      row = { ...row, status: msg.includes("no active") ? "skipped" : "failed", error: msg.slice(0, 300) };
      report.failed++;
    }
    await db.from("reminders").upsert(row, { onConflict: "case_id,to_phone,kind,hearing_date" });
  }

  // Up to 50 at once; stop starting new ones after 100 seconds (the next run, 15 minutes later, continues).
  let next = 0;
  await Promise.all(Array.from({ length: Math.min(50, jobs.length) }, async () => {
    while (next < jobs.length && Date.now() - started < 100_000) await run(jobs[next++]);
  }));
  report.left = jobs.length - next;
  return Response.json(report);
});
