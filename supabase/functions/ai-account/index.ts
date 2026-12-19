// AI Team Service accounts (Irfan, Dec 19 2026).
// "make": the owner alone makes a new AI account. The normal signup checks (ID card, licence, captcha, password
//   rules) do not apply: the sign-in is made here with the server key, then ai_account_make() fills the profile
//   with the owner's own rights.
// "open": the owner, or a team member with the "ai" permission, opens an AI account on their phone to post or
//   delete its content. A one-time sign-in code is made here; no password is ever shown or stored on the phone.
import { createClient } from "npm:@supabase/supabase-js@2";

const cors = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers": "authorization, x-client-info, apikey, content-type",
  "Access-Control-Allow-Methods": "POST, OPTIONS",
};

function randomPassword(): string {
  const s = "abcdefghjkmnpqrstuvwxyzABCDEFGHJKLMNPQRSTUVWXYZ23456789";
  const a = crypto.getRandomValues(new Uint32Array(28));
  return Array.from(a, (n) => s[n % s.length]).join("") + "7a";
}

const emailOf = (phone: string) => `${phone}@phone.casediary.app`;

Deno.serve(async (req) => {
  if (req.method === "OPTIONS") return new Response("ok", { headers: cors });
  const json = (body: unknown, status = 200) => Response.json(body, { status, headers: cors });
  const auth = req.headers.get("Authorization") ?? "";
  if (!auth.startsWith("Bearer ")) return json({ error: "sign in" }, 401);
  let body: Record<string, unknown>;
  try {
    body = await req.json();
  } catch {
    return json({ error: "bad request" }, 400);
  }
  const url = Deno.env.get("SUPABASE_URL")!;
  const caller = createClient(url, Deno.env.get("SUPABASE_ANON_KEY")!, {
    global: { headers: { Authorization: auth } },
    auth: { persistSession: false },
  });
  const admin = createClient(url, Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!, { auth: { persistSession: false } });

  if (body.action === "make") {
    const name = String(body.name ?? "").trim().slice(0, 80);
    const cls = String(body.class ?? "");
    const sub = String(body.sub ?? "").slice(0, 60);
    const voice = String(body.voice ?? "").slice(0, 200);
    if (!name || !["lawyer", "public", "judge", "staff", "clerk"].includes(cls)) return json({ error: "bad request" }, 400);
    const { data: owner } = await caller.rpc("is_admin");
    if (owner !== true) return json({ error: "owner only" }, 403);
    const { data: nums, error: e1 } = await caller.rpc("ai_next_number");
    const n = (nums as Array<{ phone: string; cnic: string }> | null)?.[0];
    if (e1 || !n) return json({ error: "run phase38-ai-accounts.sql first" }, 500);
    const { data: made, error: e2 } = await admin.auth.admin.createUser({
      email: emailOf(n.phone), password: randomPassword(), email_confirm: true, user_metadata: { pw: true, ai: true },
    });
    if (e2 || !made.user) return json({ error: "could not make the sign-in" }, 500);
    const { error: e3 } = await caller.rpc("ai_account_make", {
      p_user: made.user.id, p_name: name, p_class: cls, p_sub: sub, p_voice: voice, p_phone: n.phone, p_cnic: n.cnic,
    });
    if (e3) {
      await admin.auth.admin.deleteUser(made.user.id);
      return json({ error: e3.message }, 500);
    }
    return json({ id: made.user.id, phone: n.phone });
  }

  if (body.action === "open") {
    const id = String(body.id ?? "");
    if (!/^[0-9a-f-]{36}$/.test(id)) return json({ error: "bad request" }, 400);
    const { data: phone } = await caller.rpc("ai_can_open", { p_user: id });
    if (typeof phone !== "string" || !phone) return json({ error: "not allowed" }, 403);
    const { data: link, error } = await admin.auth.admin.generateLink({ type: "magiclink", email: emailOf(phone) });
    if (error || !link?.properties?.hashed_token) return json({ error: "could not open" }, 500);
    return json({ token_hash: link.properties.hashed_token });
  }

  return json({ error: "bad request" }, 400);
});
