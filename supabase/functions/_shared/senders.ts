// Sends SMS and voice calls through whichever provider is configured in the
// function's secrets (Supabase > Edge Functions > Secrets). No secret lives in code.
//
// SMS, Pakistani gateway (any company with an HTTP API):
//   SMS_API_URL    e.g. https://example-sms.pk/api/send?key=XXXX&to={to}&text={text}&mask=CaseDiary
//                  {to} becomes 923001234567, {to0} becomes 03001234567, {text} the message (URL-encoded)
//   SMS_API_METHOD GET (default) or POST (then SMS_API_BODY is sent, with the same placeholders, JSON-escaped)
//   SMS_API_HEADERS optional JSON of extra headers, e.g. {"x-api-key":"..."}
// The same settings work with an SMS gateway app on a spare Android phone with a bundle SIM
// (for example textbee.dev): SMS_API_METHOD=POST,
//   SMS_API_URL=https://api.textbee.dev/api/v1/gateway/devices/<device id>/send-sms
//   SMS_API_HEADERS={"x-api-key":"<key>"}  SMS_API_BODY={"recipients":["+{to}"],"message":"{text}"}
// SMS or calls through Twilio:
//   TWILIO_ACCOUNT_SID, TWILIO_AUTH_TOKEN, TWILIO_FROM (a Twilio number, +1...)
//   SMS_VIA=twilio forces Twilio for SMS even when SMS_API_URL is set.
// Calls through a Pakistani robocall / voice-broadcast company (shows a Pakistani number):
//   CALL_API_URL   e.g. https://portal.robocall.pk/api/calls?api_key=XXXX&caller_id={to}&voice_id=12&text1={date}
//                  {to} = 923001234567, {to0} = 03001234567, {date} = hearing date dd-mm-yyyy, {days} = 1 or 2
//   CALL_API_HEADERS optional JSON of extra headers. When CALL_API_URL is set it is used instead of Twilio.
// Calls through Twilio (shows a foreign number):
//   CALL_AUDIO_URL  optional public .mp3 of a recorded Urdu message; otherwise a spoken Hindi/Urdu text is used.

const env = (k: string) => Deno.env.get(k) ?? "";

export function intl(phone: string): string {
  const d = phone.replace(/\D/g, "");
  if (d.startsWith("92")) return d;
  if (d.startsWith("0")) return "92" + d.slice(1);
  return d;
}

export function smsConfigured(): boolean {
  return env("SMS_API_URL") !== "" || twilioConfigured();
}
export function callConfigured(): boolean {
  return env("CALL_API_URL") !== "" || twilioConfigured();
}
export function twilioConfigured(): boolean {
  return env("TWILIO_ACCOUNT_SID") !== "" && env("TWILIO_AUTH_TOKEN") !== "" && env("TWILIO_FROM") !== "";
}

async function twilio(path: string, form: Record<string, string>): Promise<string> {
  const sid = env("TWILIO_ACCOUNT_SID");
  const res = await fetch(`https://api.twilio.com/2010-04-01/Accounts/${sid}/${path}`, {
    method: "POST",
    headers: {
      Authorization: "Basic " + btoa(`${sid}:${env("TWILIO_AUTH_TOKEN")}`),
      "Content-Type": "application/x-www-form-urlencoded",
    },
    body: new URLSearchParams(form),
  });
  const body = await res.json().catch(() => ({}));
  if (!res.ok) throw new Error(`Twilio ${res.status}: ${body.message ?? ""}`);
  return body.sid ?? "";
}

export async function sendSms(phone: string, text: string): Promise<string> {
  const to = intl(phone);
  if (env("SMS_API_URL") && env("SMS_VIA") !== "twilio") {
    const fill = (t: string, esc: (s: string) => string) =>
      t.replaceAll("{to}", esc(to)).replaceAll("{to0}", esc("0" + to.slice(2))).replaceAll("{text}", esc(text));
    const method = (env("SMS_API_METHOD") || "GET").toUpperCase();
    const url = fill(env("SMS_API_URL"), encodeURIComponent);
    const res = method === "POST"
      ? await fetch(url, {
        method: "POST",
        headers: { "Content-Type": "application/json", ...JSON.parse(env("SMS_API_HEADERS") || "{}") },
        body: fill(env("SMS_API_BODY"), (s) => JSON.stringify(s).slice(1, -1)),
      })
      : await fetch(url, { headers: JSON.parse(env("SMS_API_HEADERS") || "{}") });
    const out = (await res.text()).slice(0, 300);
    if (!res.ok) throw new Error(`SMS ${res.status}: ${out}`);
    return out;
  }
  if (twilioConfigured()) return await twilio("Messages.json", { To: "+" + to, From: env("TWILIO_FROM"), Body: text });
  throw new Error("no SMS provider configured");
}

const xml = (s: string) => s.replace(/[<>&'"]/g, (c) => `&#${c.charCodeAt(0)};`);

export async function placeCall(phone: string, spoken: string, date = "", days = 1): Promise<string> {
  if (env("CALL_API_URL")) {
    const to = intl(phone);
    const url = env("CALL_API_URL").replaceAll("{to}", to).replaceAll("{to0}", "0" + to.slice(2))
      .replaceAll("{date}", encodeURIComponent(date)).replaceAll("{days}", String(days));
    const res = await fetch(url, { headers: JSON.parse(env("CALL_API_HEADERS") || "{}") });
    const out = (await res.text()).slice(0, 300);
    if (!res.ok) throw new Error(`Call ${res.status}: ${out}`);
    return out;
  }
  if (!twilioConfigured()) throw new Error("no call provider configured");
  const audio = env("CALL_AUDIO_URL");
  const say = `<Say language="hi-IN" voice="Google.hi-IN-Standard-A">${xml(spoken)}</Say>`;
  const twiml = audio
    ? `<Response><Play>${xml(audio)}</Play>${say}</Response>`
    : `<Response>${say}<Pause length="1"/>${say}</Response>`;
  return await twilio("Calls.json", { To: "+" + intl(phone), From: env("TWILIO_FROM"), Twiml: twiml });
}
