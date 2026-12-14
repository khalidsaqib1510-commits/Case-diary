// Turns the Urdu reminder text into speech with Azure's Pakistani Urdu voice (ur-PK),
// stores it in the public 'call-audio' folder and returns its link for the call company.
// Secrets (Supabase > Edge Functions > Secrets): AZURE_SPEECH_KEY, AZURE_SPEECH_REGION (e.g. centralindia),
// optional AZURE_VOICE (default ur-PK-UzmaNeural; male: ur-PK-AsadNeural),
// optional CALL_AUDIO_FORMAT (default audio-16khz-32kbitrate-mono-mp3; for 8 kHz WAV: riff-8khz-16bit-mono-pcm).
import type { SupabaseClient } from "npm:@supabase/supabase-js@2";

const env = (k: string) => Deno.env.get(k) ?? "";
const xml = (s: string) => s.replace(/[<>&'"]/g, (c) => `&#${c.charCodeAt(0)};`);

export function ttsConfigured() {
  return env("AZURE_SPEECH_KEY") !== "" && env("AZURE_SPEECH_REGION") !== "";
}

const daysUr = ["اتوار", "پیر", "منگل", "بدھ", "جمعرات", "جمعہ", "ہفتہ"];
const monthsUr = ["جنوری", "فروری", "مارچ", "اپریل", "مئی", "جون", "جولائی", "اگست", "ستمبر", "اکتوبر", "نومبر", "دسمبر"];

/** The four things the client hears: who is calling, the case, the court and judge, the day and date. */
export function spokenText(r: { title: string; case_no: string; court_name: string; judge: string; hearing_date: string }, away: number) {
  const [y, m, d] = r.hearing_date.split("-").map(Number);
  const day = daysUr[new Date(y, m - 1, d).getDay()];
  const when = away === 1 ? "کل" : "پرسوں";
  const kase = r.title || (r.case_no ? `کیس نمبر ${r.case_no}` : "آپ کے مقدمے");
  const court = [r.judge && `جج صاحب ${r.judge} کی عدالت`, r.court_name].filter(Boolean).join("، ") || "عدالت";
  return `السلام علیکم۔ یہ کیس ڈائری کی طرف سے یاد دہانی ہے۔ ` +
    `مقدمہ ${kase} کی اگلی پیشی ${when}، ${day}، ${d} ${monthsUr[m - 1]} ${y} کو، ${court} میں ہے۔ ` +
    `براہ کرم وقت پر پہنچیں۔ شکریہ۔`;
}

export async function speechUrl(db: SupabaseClient, text: string, name: string): Promise<string> {
  if (!ttsConfigured()) throw new Error("text-to-speech not set up (AZURE_SPEECH_KEY)");
  const voice = env("AZURE_VOICE") || "ur-PK-UzmaNeural";
  const format = env("CALL_AUDIO_FORMAT") || "audio-16khz-32kbitrate-mono-mp3";
  const ssml = `<speak version="1.0" xml:lang="ur-PK"><voice name="${voice}"><prosody rate="-10%">` +
    `${xml(text)}<break time="800ms"/>${xml(text)}</prosody></voice></speak>`;
  const res = await fetch(`https://${env("AZURE_SPEECH_REGION")}.tts.speech.microsoft.com/cognitiveservices/v1`, {
    method: "POST",
    headers: {
      "Ocp-Apim-Subscription-Key": env("AZURE_SPEECH_KEY"),
      "Content-Type": "application/ssml+xml",
      "X-Microsoft-OutputFormat": format,
      "User-Agent": "case-diary",
    },
    body: ssml,
  });
  if (!res.ok) throw new Error(`speech ${res.status}: ${(await res.text()).slice(0, 200)}`);
  const ext = format.startsWith("riff") ? "wav" : "mp3";
  const path = `${name}.${ext}`;
  const { error } = await db.storage.from("call-audio").upload(path, await res.arrayBuffer(), {
    contentType: ext === "wav" ? "audio/wav" : "audio/mpeg",
    upsert: true,
  });
  if (error) throw new Error(`audio upload: ${error.message}`);
  return db.storage.from("call-audio").getPublicUrl(path).data.publicUrl;
}
