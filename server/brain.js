// The parts of Companion that are plain code: similarity, the pattern, safety, and the sunset.
import { DAYS, clock, eveningOf, localHour, weekday } from './time.js';

/* Safety. Broad on purpose: a false alarm only shows a help card. */
const DANGER = [
  /\b(kill(ing)? (myself|me)|suicid\w*|self.?harm\w*|overdos\w*)\b/,
  /\b(end(ing)? (my (own )?life|it all)|take my (own )?life|(want|wanna|going) (to )?(die|be dead)|wish i (was|were) dead|better off (dead|without me))\b/,
  /\b(don'?t|do not) want to (be alive|live|wake up|be here any ?more)\b/,
  /\b(hurt(ing)?|cut(ting)?|harm(ing)?|burn(ing)?) myself\b/,
  /\bno (reason|point) (to|in) (live|living|being alive)\b/,
  /\b(he|she|they|someone|my \w+) (is |are )?(hit|hits|hitting|chok\w+|beat|beats|beating|threaten\w*|going to (kill|hurt)) me\b/,
  /\b(i'?m|i am|i feel|not) (not safe|unsafe|in danger)\b|\bnot safe (at home|here|with (him|her|them))\b/,
];
export function needsSupport(text) {
  const t = text.toLowerCase().replace(/[\u2018\u2019]/g, "'").replace(/\s+/g, ' ');
  return DANGER.some((r) => r.test(t));
}

/* Local matching, used when Pinecone is not connected: cosine over word stems, with a few word families folded together and counted double. */
const STOP = new Set('a an and are as at be been but by did do does for from had has have he her him his i if im in is it its just me my not of on or our out own she so some that the their them then there they this to too up us was we were what when which who will with would you your again still really very got get all am about after before one more much no yes day today tonight'.split(' '));
const FAMILY = {
  text: 'text texts message messages chat chats thread threads dm dms convo',
  read: 'read reading reread rereading scroll scrolling scrolled',
  old: 'old ex past',
  run: 'run running jog ran gym yoga',
  work: 'work boss meeting deadline project office standup',
  food: 'food dinner lunch cook cooking ramen noodles thai pasta',
  sleep: 'sleep asleep awake insomnia bed',
  family: 'mum mom dad sister brother family',
};
const fold = Object.fromEntries(Object.entries(FAMILY).flatMap(([k, v]) => v.split(' ').map((w) => [w, k])));
export function tokens(text) {
  return text.toLowerCase().replace(/[\u2018\u2019']/g, '').replace(/\bre-?read/g, 'read').split(/[^a-z0-9]+/)
    .filter((w) => w.length > 1 && !STOP.has(w))
    .map((w) => fold[w] ?? w.replace(/(ing|ed|es|s)$/, (m) => (w.length - m.length >= 3 ? '' : m)));
}
export const LOCAL_MIN = 0.35;
export function localSimilar(text, notes, top = 3) {
  const known = new Set(Object.keys(FAMILY));
  const vec = (d) => new Map([...new Set(d)].map((w) => [w, known.has(w) ? 2 : 1]));
  const len = (v) => Math.sqrt([...v.values()].reduce((s, x) => s + x * x, 0)) || 1;
  const a = vec(tokens(text)), la = len(a);
  return notes.map((n) => {
    const b = vec(tokens(n.text));
    let dot = 0;
    for (const [w, x] of a) dot += x * (b.get(w) ?? 0);
    return { note: n, score: dot / (la * len(b)) };
  }).filter((m) => m.score >= LOCAL_MIN).sort((x, y) => y.score - x.score).slice(0, top);
}

/* The pattern: counted from the stored nights, message times and notes. No model is involved. */
const median = (a) => { const s = [...a].sort((x, y) => x - y), m = s.length >> 1; return s.length % 2 ? s[m] : (s[m - 1] + s[m]) / 2; };
const mean = (a) => (a.length ? a.reduce((x, y) => x + y, 0) / a.length : 0);
export const LATE = 25.5; // 1:30 AM
export const SHORT = 5; // hours
export const WEEKS = 4; // the pattern is what the last four of a weekday have in common
export const isLateText = (iso) => { const h = localHour(new Date(iso)); return h >= 23 || h < 5; };
export function lateByEvening(times) {
  const c = new Map();
  for (const t of times) if (isLateText(t)) { const e = eveningOf(t); c.set(e, (c.get(e) ?? 0) + 1); }
  return c;
}
/** The notes on that weekday that are about the same thing: whichever one has the most look-alikes, and those. */
function topicOf(here) {
  let best = [];
  for (const n of here) {
    const group = [n, ...localSimilar(n.text, here.filter((o) => o.id !== n.id), 50).map((m) => m.note)];
    if (group.length > best.length) best = group;
  }
  return best;
}
/** The note closest to all the others. scores(a, b) comes from Pinecone when it is connected. */
export function mostTypical(topic, score = (a, b) => localSimilar(a.text, [b], 1)[0]?.score ?? 0) {
  const rank = topic.map((n) => ({ n, s: mean(topic.filter((o) => o !== n).map((o) => score(n, o))) })).sort((a, b) => b.s - a.s);
  return rank[0]?.n ?? null;
}
export function findPattern({ nights, notes, chat }) {
  const texts = lateByEvening(chat.times), noted = new Set(notes.map((n) => eveningOf(n.at)));
  const all = nights.map((n) => ({ ...n, lateTexts: texts.get(n.date) ?? 0, short: n.slept < SHORT }));
  // The weekday where late texts and short sleep meet most often.
  const days = DAYS.map((_, d) => all.filter((n) => weekday(n.date) === d).slice(-WEEKS));
  const hits = days.map((ns) => mean(ns.map((n) => (n.lateTexts > 0) + n.short)));
  const day = hits.indexOf(Math.max(...hits)), mine = days[day], dates = new Set(mine.map((n) => n.date));
  const topic = topicOf(notes.filter((n) => dates.has(eveningOf(n.at)))), topicOn = new Set(topic.map((n) => eveningOf(n.at)));
  const words = new Set(topic.flatMap((n) => tokens(n.text)));
  const signals = [
    { key: 'texts', label: `Texted ${chat.name} past 11 PM`, detail: 'Messages', of: (n) => n.lateTexts > 0, value: (n) => n.lateTexts },
    { key: 'sleep', label: `Slept under ${SHORT} hours`, detail: 'Sleep', of: (n) => n.short, value: (n) => n.slept },
    { key: 'notes', label: words.has('text') && words.has('old') ? 'Old texts came up' : 'The same thing came up', detail: 'Voice notes', of: (n) => topicOn.has(n.date), value: (n) => (topicOn.has(n.date) ? 1 : noted.has(n.date) ? 0.5 : 0) },
    { key: 'plans', label: 'Nothing planned', detail: 'Calendar', of: (n) => !n.evening, value: (n) => Number(Boolean(n.evening)) },
  ].map((s) => ({ key: s.key, label: s.label, detail: s.detail, count: mine.filter(s.of).length, of: mine.length, values: all.map(s.value) }));
  const starts = topic.map((n) => { const h = localHour(new Date(n.at)); return h < 5 ? h + 24 : h; });
  const from = starts.length ? Math.floor(Math.min(...starts)) : 20, to = Math.round(median(mine.map((n) => n.asleep)));
  // The same weekday earlier on, when there were plans: did she sleep?
  const before = all.filter((n) => weekday(n.date) === day && !dates.has(n.date)), withPlans = before.filter((n) => n.evening && !n.short && !n.lateTexts);
  const pattern = {
    day: DAYS[day], from: clock(from, true), to: clock(to, true),
    nights: all.map((n) => ({ date: n.date, sunday: weekday(n.date) === 0, asleepAt: clock(n.asleep), late: n.asleep > LATE, free: !n.evening, note: noted.has(n.date), lateTexts: n.lateTexts, asleepHours: n.slept, evening: n.evening })),
    reasons: signals.filter((s) => s.count > 0).map(({ label, detail, count, of }) => ({ label, detail, count, of })),
    quote: null,
    via: 'sample', // the nights are sample data, so the app must say so
  };
  // For the judges' page: numbers per night, no words and no calendar titles.
  const chart = { day: pattern.day, from: pattern.from, to: pattern.to, rows: signals, days: all.map((n) => (dates.has(n.date) ? 2 : weekday(n.date) === day ? 1 : 0)), better: withPlans.length };
  return { pattern, topic, chart };
}

/* Sunset, by the NOAA solar equations. Good to about a minute at this latitude. */
export function sunset(date, lat = 37.76, lon = -122.51) {
  const rad = Math.PI / 180;
  const calc = (t) => {
    const T = ((t / 864e5) + 2440587.5 - 2451545) / 36525;
    const L = (280.46646 + T * (36000.76983 + T * 0.0003032)) % 360, M = 357.52911 + T * (35999.05029 - 0.0001537 * T), e = 0.016708634 - T * 0.000042037;
    const C = Math.sin(M * rad) * (1.914602 - T * 0.004817) + Math.sin(2 * M * rad) * 0.019993 + Math.sin(3 * M * rad) * 0.000289;
    const om = 125.04 - 1934.136 * T, lam = L + C - 0.00569 - 0.00478 * Math.sin(om * rad);
    const eps = 23.439291 - T * 0.0130042 + 0.00256 * Math.cos(om * rad), dec = Math.asin(Math.sin(eps * rad) * Math.sin(lam * rad));
    const y = Math.tan((eps / 2) * rad) ** 2;
    const eq = (4 / rad) * (y * Math.sin(2 * L * rad) - 2 * e * Math.sin(M * rad) + 4 * e * y * Math.sin(M * rad) * Math.cos(2 * L * rad) - 0.5 * y * y * Math.sin(4 * L * rad) - 1.25 * e * e * Math.sin(2 * M * rad));
    const ha = Math.acos(Math.cos(90.833 * rad) / (Math.cos(lat * rad) * Math.cos(dec)) - Math.tan(lat * rad) * Math.tan(dec)) / rad;
    return Date.parse(date + 'T00:00:00Z') + (720 - 4 * (lon - ha) - eq) * 6e4;
  };
  return new Date(calc(calc(Date.parse(date + 'T12:00:00Z') + 12 * 36e5)));
}

/**
 * Will it be pink? Colour comes from sunlight catching middle and high cloud from below, and low cloud
 * (or fog, common at Ocean Beach) blocks it. So: low cloud under 40%, and middle or high cloud between 15% and 85%.
 * A clear sky still sets warm, but we do not promise pink for it. This is a rule of thumb, not a forecast product.
 */
export function pink({ low, mid, high }) {
  const canvas = Math.max(mid, high);
  if (low < 40 && canvas >= 15 && canvas <= 85) return 'Good chance of pink';
  if (low < 40 && canvas < 15) return 'Clear and golden';
  return 'Might be grey';
}
