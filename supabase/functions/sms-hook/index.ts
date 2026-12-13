// Supabase "Send SMS" auth hook: Supabase calls this to deliver sign-in OTP codes,
// so any Pakistani SMS company can be used instead of the built-in providers.
// Secret SEND_SMS_HOOK_SECRET = the hook secret Supabase shows (v1,whsec_...).
import { Webhook } from "npm:standardwebhooks@1";
import { sendSms } from "../_shared/senders.ts";

Deno.serve(async (req) => {
  const payload = await req.text();
  const secret = (Deno.env.get("SEND_SMS_HOOK_SECRET") ?? "").replace("v1,whsec_", "");
  try {
    const { user, sms } = new Webhook(secret).verify(payload, Object.fromEntries(req.headers)) as {
      user: { phone: string };
      sms: { otp: string };
    };
    await sendSms(user.phone, `کیس ڈائری کوڈ: ${sms.otp}\nیہ کوڈ کسی کو نہ بتائیں۔`);
    return Response.json({});
  } catch (e) {
    return Response.json({ error: { http_code: 500, message: String(e) } }, { status: 500 });
  }
});
