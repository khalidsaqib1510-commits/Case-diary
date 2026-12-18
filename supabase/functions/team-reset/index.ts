// The app team gives a one-time temporary password to a person who forgot theirs (after checking the person
// outside the app). Only a signed-in team member with the "lawyers" or "public" permission can do this: the
// request is read and closed with the caller's own rights, the password is changed with the server key.
// The person must set their own password after signing in with the temporary one.
import { createClient } from "npm:@supabase/supabase-js@2";

const cors = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers": "authorization, x-client-info, apikey, content-type",
  "Access-Control-Allow-Methods": "POST, OPTIONS",
};

function tempPassword(): string {
  const letters = "abcdefghjkmnpqrstuvwxyz", digits = "23456789";
  const pick = (s: string) => s[crypto.getRandomValues(new Uint32Array(1))[0] % s.length];
  let p = "";
  for (let i = 0; i < 6; i++) p += pick(letters);
  for (let i = 0; i < 4; i++) p += pick(digits);
  return p;
}

Deno.serve(async (req) => {
  if (req.method === "OPTIONS") return new Response("ok", { headers: cors });
  const json = (body: unknown, status = 200) => Response.json(body, { status, headers: cors });
  const auth = req.headers.get("Authorization") ?? "";
  if (!auth.startsWith("Bearer ")) return json({ error: "sign in" }, 401);
  let id = "";
  try {
    id = String((await req.json()).id ?? "");
  } catch {
    return json({ error: "bad request" }, 400);
  }
  if (!/^[0-9a-f-]{36}$/.test(id)) return json({ error: "bad request" }, 400);

  const url = Deno.env.get("SUPABASE_URL")!;
  const caller = createClient(url, Deno.env.get("SUPABASE_ANON_KEY")!, {
    global: { headers: { Authorization: auth } },
    auth: { persistSession: false },
  });
  // the caller's own rights decide: reset_requests() is empty for anyone outside the team
  const { data: list, error } = await caller.rpc("reset_requests");
  if (error) return json({ error: "not allowed" }, 403);
  const row = (list as Array<{ id: string; user_id: string | null }>).find((r) => r.id === id);
  if (!row) return json({ error: "not found" }, 404);
  if (!row.user_id) return json({ error: "no account matches this number and ID card" }, 409);

  const admin = createClient(url, Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!, { auth: { persistSession: false } });
  const temp = tempPassword();
  const { error: e2 } = await admin.auth.admin.updateUserById(row.user_id, { password: temp, user_metadata: { pw: false } });
  if (e2) return json({ error: "could not change the password" }, 500);
  await caller.rpc("reset_decide", { p_id: id, p_status: "done" });
  return json({ password: temp });
});
