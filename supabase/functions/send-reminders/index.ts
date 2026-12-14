// Runs once a day (scheduled in phase2-cron.sql). Sends each client an SMS and a call
// 1 or 2 days before their hearing, as each lawyer chose. Works with the phone off:
// the server sends, not the lawyer's phone.
import { createClient } from "npm:@supabase/supabase-js@2";
import { callConfigured, placeCall, sendSms, smsConfigured } from "../_shared/senders.ts";

const monthsHi = ["जनवरी", "फ़रवरी", "मार्च", "अप्रैल", "मई", "जून", "जुलाई", "अगस्त", "सितंबर", "अक्टूबर", "नवंबर", "दिसंबर"];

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
  const dryRun = new URL(req.url).searchParams.get("dry") === "1";
  const { data: due, error } = await db.rpc("due_reminders");
  if (error) return Response.json({ error: error.message }, { status: 500 });

  const report = { due: due.length, sent: 0, failed: 0, skipped: 0, dryRun };
  for (const r of due) {
    const away = daysAway(r.hearing_date);
    const when = away === 1 ? "کل" : "پرسوں";
    const caseText = [r.title, r.case_no && `کیس نمبر ${r.case_no}${r.case_year ? "/" + r.case_year : ""}`]
      .filter(Boolean).join("، ");
    const sms = `یاد دہانی: ${r.client_name ? "محترم " + r.client_name + "، " : ""}آپ کے مقدمے ${caseText} کی پیشی ` +
      `${when} ${showDate(r.hearing_date)} کو ${r.court_name || "عدالت"} میں ہے۔ وکیل ${r.lawyer_name} ${r.lawyer_phone}۔ کیس ڈائری`;
    const [, m, d] = r.hearing_date.split("-").map(Number);
    const spoken = `नमस्ते। यह केस डायरी से याद दहानी है। आपके मुक़दमे की पेशी ${away === 1 ? "कल" : "परसों"}, ` +
      `${d} ${monthsHi[m - 1]} को है। ज़्यादा जानकारी के लिए अपने वकील से राबता करें। शुक्रिया।`;

    for (const kind of ["sms", "call"] as const) {
      const ready = kind === "sms" ? smsConfigured() : callConfigured();
      const key = { case_id: r.case_id, to_phone: r.client_phone, kind, hearing_date: r.hearing_date };
      const { data: prev } = await db.from("reminders").select("status").match(key).maybeSingle();
      if (prev && prev.status !== "failed") continue; // already done
      if (dryRun) continue;
      let row: Record<string, unknown> = { ...key, lawyer_id: r.lawyer_id };
      if (!ready) {
        row = { ...row, status: "skipped", error: `no ${kind} provider configured` };
        report.skipped++;
      } else {
        try {
          const ref = kind === "sms" ? await sendSms(r.client_phone, sms) : await placeCall(r.client_phone, spoken, showDate(r.hearing_date), away);
          row = { ...row, status: "sent", provider_ref: ref, error: "" };
          report.sent++;
        } catch (e) {
          row = { ...row, status: "failed", error: String(e).slice(0, 300) };
          report.failed++;
        }
      }
      await db.from("reminders").upsert(row, { onConflict: "case_id,to_phone,kind,hearing_date" });
    }
  }
  return Response.json(report);
});
