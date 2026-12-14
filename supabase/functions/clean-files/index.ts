// Runs once a day: deletes court-office files older than 7 days, so the server never fills up.
// The originals stay on the members' own phones and computers.
import { createClient } from "npm:@supabase/supabase-js@2";

Deno.serve(async (req) => {
  const db = createClient(Deno.env.get("SUPABASE_URL")!, Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!);
  const { data: ok } = await db.rpc("cron_secret_ok", { p: req.headers.get("x-cron-secret") ?? "" });
  if (ok !== true) return new Response("forbidden", { status: 403 });

  const cutoff = Date.now() - 7 * 24 * 3600 * 1000;
  const bucket = db.storage.from("court-files");
  let removed = 0;
  const { data: courts, error } = await bucket.list("", { limit: 1000 });
  if (error) return Response.json({ error: error.message }, { status: 500 });
  for (const folder of courts ?? []) {
    const { data: files } = await bucket.list(folder.name, { limit: 1000, sortBy: { column: "created_at", order: "asc" } });
    const old = (files ?? []).filter((f) => f.created_at && Date.parse(f.created_at) < cutoff).map((f) => `${folder.name}/${f.name}`);
    if (old.length) {
      await bucket.remove(old);
      removed += old.length;
      await db.from("court_messages").update({ file_path: "" }).in("file_path", old);
    }
  }
  return Response.json({ removed });
});
