// Supabase "Send SMS" auth hook: delivers sign-in OTP codes through the admin's Pakistani SMS senders.
// Secret SEND_SMS_HOOK_SECRET = the hook secret Supabase shows (v1,whsec_...).
import { Webhook } from "npm:standardwebhooks@1";
import { createClient } from "npm:@supabase/supabase-js@2";
import { deliver, loadSenders } from "../_shared/senders.ts";

Deno.serve(async (req) => {
  const payload = await req.text();
  const secret = (Deno.env.get("SEND_SMS_HOOK_SECRET") ?? "").replace("v1,whsec_", "");
  try {
    const { user, sms } = new Webhook(secret).verify(payload, Object.fromEntries(req.headers)) as {
      user: { phone: string };
      sms: { otp: string };
    };
    const db = createClient(Deno.env.get("SUPABASE_URL")!, Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!);
    await deliver(await loadSenders(db), "sms", user.phone, { text: `کیس ڈائری کوڈ: ${sms.otp}\nیہ کوڈ کسی کو نہ بتائیں۔` });
    return Response.json({});
  } catch (e) {
    return Response.json({ error: { http_code: 500, message: String(e) } }, { status: 500 });
  }
});
