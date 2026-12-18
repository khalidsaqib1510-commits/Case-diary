// Sign in with an ID card number and password (old accounts: 6 digit PIN). The phone number behind the ID is never sent to the app:
// the function finds the account's login email itself and signs in with Supabase Auth, returning the
// session. 5 wrong PINs in 15 minutes lock that ID card for 15 minutes.
import { createClient } from "npm:@supabase/supabase-js@2";

const cors = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers": "authorization, x-client-info, apikey, content-type",
  "Access-Control-Allow-Methods": "POST, OPTIONS",
};

Deno.serve(async (req) => {
  if (req.method === "OPTIONS") return new Response("ok", { headers: cors });
  const json = (body: unknown, status = 200) => Response.json(body, { status, headers: cors });
  let cnic = "", pin = "", captcha = "";
  try {
    const b = await req.json();
    cnic = String(b.cnic ?? "").toUpperCase().replace(/[^0-9A-Z]/g, "");
    pin = String(b.pin ?? "").trim();
    captcha = String(b.captcha ?? "");
  } catch {
    return json({ error: "bad request" }, 400);
  }
  if (cnic.length < 5 || cnic.length > 20 || pin.length < 6 || pin.length > 72) return json({ error: "wrong" }, 400);

  const url = Deno.env.get("SUPABASE_URL")!;
  const admin = createClient(url, Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!);
  const { data: email, error } = await admin.rpc("login_email_for_id", { p_cnic: cnic });
  if (error) return json({ error: "server" }, 500);
  if (email === "locked") return json({ error: "locked" }, 429);
  if (!email) {
    await admin.rpc("login_try", { p_cnic: cnic, p_ok: false });
    return json({ error: "wrong" }, 401);
  }
  const anon = createClient(url, Deno.env.get("SUPABASE_ANON_KEY")!, { auth: { persistSession: false } });
  const { data, error: e2 } = await anon.auth.signInWithPassword({ email, password: pin, options: captcha ? { captchaToken: captcha } : undefined });
  await admin.rpc("login_try", { p_cnic: cnic, p_ok: !e2 });
  if (e2 || !data.session) return json({ error: "wrong" }, 401);
  return json({ refresh_token: data.session.refresh_token });
});
