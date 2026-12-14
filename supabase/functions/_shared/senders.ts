// Sends SMS and calls through the sender accounts the admin adds in the app (table public.senders).
// Each sender is an HTTP API of a Pakistani company (SMS gateway, robocall, or a gateway app on a spare phone).
// The message goes through a sender on the same network as the receiver when there is one
// (by number prefix, a best guess because numbers can be ported), then any other active sender.
//
// Placeholders in url / body: {to} = 923001234567, {to0} = 03001234567, {text} = message,
// {date} = hearing date dd-mm-yyyy, {days} = 1 or 2, {audio} = link to the spoken Urdu message (calls),
// {speech} = the same message as text, for companies that speak text themselves. In url they are URL-encoded, in body JSON-escaped.
import type { SupabaseClient } from "npm:@supabase/supabase-js@2";

export type Kind = "sms" | "call";
type Sender = {
  id: string; max_parallel: number; name: string; kind: Kind; network: string; method: string; url: string; body: string; headers: string; priority: number;
};

export function intl(phone: string): string {
  const d = phone.replace(/\D/g, "");
  if (d.startsWith("92")) return d;
  if (d.startsWith("0")) return "92" + d.slice(1);
  return d;
}

/** Network by the number's prefix (03XX). Ported numbers keep their old prefix, so this is a guess. */
export function networkOf(phone: string): string {
  const p = "0" + intl(phone).slice(2, 5); // e.g. 0300
  const n = Number(p.slice(1, 3)); // 30..34
  if (p === "0355") return "scom";
  if (n === 30 || n === 32) return "jazz";
  if (n === 31 || p === "0370") return "zong";
  if (n === 33) return "ufone";
  if (n === 34) return "telenor";
  return "any";
}

export async function loadSenders(db: SupabaseClient): Promise<Sender[]> {
  const { data } = await db.from("senders").select().eq("active", true).order("priority");
  return (data ?? []) as Sender[];
}

/** Senders to try for this receiver, best first: same network, then 'any', then the rest. */
export function pick(senders: Sender[], kind: Kind, phone: string): Sender[] {
  const net = networkOf(phone);
  const rank = (s: Sender) => (s.network === net ? 0 : s.network === "any" ? 1 : 2);
  return senders.filter((s) => s.kind === kind).sort((a, b) => rank(a) - rank(b) || a.priority - b.priority);
}

// Limits how many messages each account sends at once (a single SIM can do only one call at a time).
const busy = new Map<string, number>();
async function withSlot<T>(s: Sender, fn: () => Promise<T>): Promise<T> {
  const max = Math.max(1, s.max_parallel || 5);
  while ((busy.get(s.id) ?? 0) >= max) await new Promise((r) => setTimeout(r, 100));
  busy.set(s.id, (busy.get(s.id) ?? 0) + 1);
  try {
    return await fn();
  } finally {
    busy.set(s.id, (busy.get(s.id) ?? 1) - 1);
  }
}

async function callApi(s: Sender, vars: Record<string, string>): Promise<string> {
  const fill = (t: string, esc: (v: string) => string) =>
    Object.entries(vars).reduce((acc, [k, v]) => acc.replaceAll(`{${k}}`, esc(v)), t);
  const url = fill(s.url, encodeURIComponent);
  let headers: Record<string, string> = {};
  try {
    headers = JSON.parse(s.headers || "{}");
  } catch { /* bad JSON: no extra headers */ }
  const res = s.method === "POST"
    ? await fetch(url, {
      method: "POST",
      headers: { "Content-Type": "application/json", ...headers },
      body: fill(s.body, (v) => JSON.stringify(v).slice(1, -1)),
    })
    : await fetch(url, { headers });
  const out = (await res.text()).slice(0, 300);
  if (!res.ok) throw new Error(`${s.name} ${res.status}: ${out}`);
  return out;
}

/** Tries each suitable sender until one works. Returns which sender was used. */
export async function deliver(
  senders: Sender[], kind: Kind, phone: string,
  vars: { text?: string; date?: string; days?: string; speech?: string },
  audio?: () => Promise<string>,
): Promise<{ sender: string; ref: string }> {
  const list = pick(senders, kind, phone);
  if (!list.length) throw new Error(`no active ${kind} sender`);
  const to = intl(phone);
  const all: Record<string, string> = { to, to0: "0" + to.slice(2), text: "", date: "", days: "", speech: "", ...vars };
  const errors: string[] = [];
  for (const s of list) {
    try {
      if ((s.url + s.body).includes("{audio}") && all.audio === undefined) {
        if (!audio) throw new Error("no audio for this message");
        all.audio = await audio();
      }
      return { sender: s.name, ref: await withSlot(s, () => callApi(s, all)) };
    } catch (e) {
      errors.push(String(e));
    }
  }
  throw new Error(errors.join(" | ").slice(0, 300));
}
