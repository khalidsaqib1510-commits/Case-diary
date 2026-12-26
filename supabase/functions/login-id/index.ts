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
  let cnic = "", phone = "", pin = "", captcha = "";
  try {
    const b = await req.json();
    cnic = String(b.cnic ?? "").toUpperCase().replace(/[^0-9A-Z]/g, "");
    phone = String(b.phone ?? "").replace(/[^0-9]/g, "");
    pin = String(b.pin ?? "").trim();
    captcha = String(b.captcha ?? "");
  } catch {
    return json({ error: "bad request" }, 400);
  }
  // by mobile number (phone) or by ID card number (cnic); tries are counted on the same lock table
  const byPhone = phone.length > 0;
  const key = byPhone ? "ph" + phone : cnic;
  if (byPhone ? (phone.length < 7 || phone.length > 20) : (cnic.length < 5 || cnic.length > 20)) return json({ error: "wrong" }, 400);
  if (pin.length < 6 || pin.length > 72) return json({ error: "wrong" }, 400);

  const url = Deno.env.get("SUPABASE_URL")!;
  const admin = createClient(url, Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!);
  // the lock (5 wrong tries in 15 minutes) and, for old servers, the <phone>@phone.casediary.app address
  const { data: lockOrEmail, error } = await admin.rpc("login_email_for_id", { p_cnic: key });
  if (error) return json({ error: "server" }, 500);
  if (lockOrEmail === "locked") return json({ error: "locked" }, 429);
  // the account's real login addresses (an account made with Gmail does not use the phone address)
  const emails: string[] = [];
  const { data: real } = await admin.rpc("login_emails", { p_by: byPhone ? "phone" : "cnic", p_value: byPhone ? phone : cnic });
  for (const e of (real as string[] | null) ?? []) if (e && !emails.includes(e)) emails.push(e);
  if (!byPhone && lockOrEmail && !emails.includes(lockOrEmail)) emails.push(lockOrEmail);
  if (!emails.length) {
    await admin.rpc("login_try", { p_cnic: key, p_ok: false });
    return json({ error: "wrong" }, 401);
  }
  const anon = createClient(url, Deno.env.get("SUPABASE_ANON_KEY")!, { auth: { persistSession: false } });
  for (const email of emails) {
    const { data, error: e2 } = await anon.auth.signInWithPassword({ email, password: pin, options: captcha ? { captchaToken: captcha } : undefined });
    if (!e2 && data.session) {
      await admin.rpc("login_try", { p_cnic: key, p_ok: true });
      return json({ refresh_token: data.session.refresh_token });
    }
  }
  await admin.rpc("login_try", { p_cnic: key, p_ok: false });
  return json({ error: "wrong" }, 401);
});
