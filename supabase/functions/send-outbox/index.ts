// Runs every minute while anything waits in the outbox: sends announcements and notices
// as SMS and spoken Urdu calls, many at a time, through the admin's Pakistani sender accounts.
import { createClient } from "npm:@supabase/supabase-js@2";
import { deliver, loadSenders } from "../_shared/senders.ts";
import { speechUrl } from "../_shared/tts.ts";

const intro: Record<string, string> = {
  announcement: "کیس ڈائری کی طرف سے اطلاع۔",
  court_off: "کیس ڈائری، عدالت بند ہونے کی اطلاع۔",
  judge_leave: "کیس ڈائری، جج صاحب کی چھٹی کی اطلاع۔",
  transfer: "کیس ڈائری، مقدمہ منتقل ہونے کی اطلاع۔",
  strike: "کیس ڈائری، ہڑتال کی اطلاع۔",
  strike_cancel: "کیس ڈائری، ہڑتال منسوخ ہونے کی اطلاع۔",
};

Deno.serve(async (req) => {
  const db = createClient(Deno.env.get("SUPABASE_URL")!, Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!);
  const { data: ok } = await db.rpc("cron_secret_ok", { p: req.headers.get("x-cron-secret") ?? "" });
  if (ok !== true) return new Response("forbidden", { status: 403 });

  const { data: rows, error } = await db.from("outbox")
    .select("id, broadcast_id, to_phone, kind, attempts, broadcasts(message, kind)")
    .eq("status", "pending").lt("attempts", 3).order("created_at").limit(2000);
  if (error) return Response.json({ error: error.message }, { status: 500 });
  const senders = await loadSenders(db);
  const audio = new Map<string, Promise<string>>(); // one spoken file per announcement
  const touched = new Set<string>();
  const started = Date.now();
  const report = { picked: rows.length, sent: 0, failed: 0 };

  // deno-lint-ignore no-explicit-any
  async function run(r: any) {
    const b = Array.isArray(r.broadcasts) ? r.broadcasts[0] : r.broadcasts;
    const text = `${intro[b.kind] ?? intro.announcement}\n${b.message}`;
    touched.add(r.broadcast_id);
    let patch: Record<string, unknown> = { attempts: r.attempts + 1 };
    try {
      const { sender, ref } = await deliver(senders, r.kind, r.to_phone, { text, speech: text }, () => {
        if (!audio.has(r.broadcast_id)) audio.set(r.broadcast_id, speechUrl(db, text, `b-${r.broadcast_id}`));
        return audio.get(r.broadcast_id)!;
      });
      patch = { ...patch, status: "sent", sender_name: sender, provider_ref: ref, error: "", sent_at: new Date().toISOString() };
      report.sent++;
    } catch (e) {
      const msg = String(e);
      const final = msg.includes("no active") || r.attempts + 1 >= 3;
      patch = { ...patch, status: final ? (msg.includes("no active") ? "skipped" : "failed") : "pending", error: msg.slice(0, 300) };
      report.failed++;
    }
    await db.from("outbox").update(patch).eq("id", r.id);
  }

  let next = 0;
  await Promise.all(Array.from({ length: Math.min(50, rows.length) }, async () => {
    while (next < rows.length && Date.now() - started < 50_000) await run(rows[next++]);
  }));
  for (const b of touched) await db.rpc("broadcast_counts", { b });
  return Response.json({ ...report, left: rows.length - next });
});
