// Plain statistics over what the person shared. No model, no assumptions about who they are:
// it asks which weekday and part of the day stands out from the rest of their own month.
import { lived, local, addDays, weekdayOf, weekdayName, daysBetween } from './time.mjs';

export const LOOKBACK = 28;
const HEAVY = /\b(miss (you|him|her|them|us)|dread\w*|can'?t (face|do|sleep|stop|breathe)|alone|lonely|cry\w*|awful|hate|scared|anxious|sick (about|to my)|stomach|hurts?|empty|worst|exhausted|panic\w*|overwhelm\w*|don'?t want to go|heavy)\b/i;
const WEIGHT = { messages: 1, journal: 1, notes: 0.7, sleep: 0.8, calendar: 0.3 };
export const PARTS = { morning: [5, 12], afternoon: [12, 17], evening: [17, 29] };
const partOf = hour => Object.keys(PARTS).find(p => hour >= PARTS[p][0] && hour < PARTS[p][1]);
const mean = xs => xs.reduce((a, b) => a + b, 0) / (xs.length || 1);
const median = xs => { const s = [...xs].sort((a, b) => a - b); return s[Math.floor(s.length / 2)]; };

export const plain = text => String(text ?? '').replace(/[\u2018\u2019]/g, "'").replace(/[\u201c\u201d]/g, '"');

export function lookback(now, tz) {
  const today = local(now, tz).day;
  return Array.from({ length: LOOKBACK }, (_, i) => addDays(today, i - LOOKBACK));
}

export function lateMessages(sig, tz, fromHour = 22) {
  return sig.messages.filter(m => m.fromMe).map(m => ({ ...m, ...lived(m.at, tz) })).filter(m => m.hour >= fromHour);
}
export function heavyMessages(sig, tz) {
  return sig.messages.filter(m => m.fromMe && HEAVY.test(plain(m.text))).map(m => ({ ...m, ...lived(m.at, tz) }));
}
export const entries = (list, tz) => list.map(e => ({ ...e, ...lived(e.at, tz) }));

export function shortNights(sig) {
  if (sig.sleep.length < 5) return { usual: null, nights: [] };
  const usual = median(sig.sleep.map(n => n.hours));
  return { usual, nights: sig.sleep.filter(n => n.hours <= usual - 1.5).map(n => ({ day: n.day, hours: n.hours })) };
}

/** Evenings (5 to 11 PM) with nothing in the calendar. */
export function emptyEvenings(sig, now, tz) {
  if (!sig.calendar.length) return [];
  const busy = new Set(sig.calendar.filter(e => { const l = local(e.start, tz); return l.hour >= 17 && l.hour < 23; }).map(e => local(e.start, tz).day));
  return lookback(now, tz).filter(d => !busy.has(d));
}

/** Something that used to happen every week and no longer does. */
export function stoppedPlans(sig, now, tz) {
  const groups = new Map();
  for (const e of sig.calendar) {
    const l = local(e.start, tz), key = `${e.title.trim().toLowerCase()}|${l.weekday}`;
    if (!groups.has(key)) groups.set(key, { title: e.title, weekday: l.weekday, hour: l.hour + l.minute / 60, days: [] });
    groups.get(key).days.push(l.day);
  }
  const today = local(now, tz).day;
  return [...groups.values()].filter(g => g.days.length >= 3).map(g => {
    g.days.sort();
    return { ...g, last: g.days.at(-1), weeksMissed: Math.floor(daysBetween(g.days.at(-1), today) / 7) };
  }).filter(g => g.weeksMissed >= 2);
}

/**
 * Compare every (weekday, part of day) with the person's other days.
 * A source counts by how much MORE often it shows up there than elsewhere, so something that
 * happens every day (journaling nightly, sleeping badly all week) scores nothing by itself.
 */
export function compareWeekdays(sig, now, tz) {
  const days = lookback(now, tz), inRange = new Set(days);
  const marks = [];
  const add = (source, day, hour) => inRange.has(day) && marks.push({ source, day, hour, part: partOf(hour) });
  const seen = new Set();
  for (const m of [...lateMessages(sig, tz), ...heavyMessages(sig, tz)]) if (!seen.has(m.id)) { seen.add(m.id); add('messages', m.day, m.hour); }
  for (const e of entries(sig.journal, tz)) add('journal', e.day, e.hour);
  for (const e of entries(sig.notes, tz)) add('notes', e.day, e.hour);
  const short = shortNights(sig).nights;
  for (const n of short) {
    marks.push({ source: 'sleep', day: n.day, part: 'evening' });              // the evening before the bad night
    marks.push({ source: 'sleep', day: addDays(n.day, 1), part: 'morning' });  // and the morning after it
  }
  for (const d of emptyEvenings(sig, now, tz)) marks.push({ source: 'calendar', day: d, part: 'evening' });
  const stopped = stoppedPlans(sig, now, tz);

  const found = [];
  for (let weekday = 1; weekday <= 7; weekday++) for (const part of Object.keys(PARTS)) {
    const here = days.filter(d => weekdayOf(d) === weekday), others = days.filter(d => weekdayOf(d) !== weekday);
    const mine = marks.filter(m => m.part === part && here.includes(m.day));
    let score = 0; const sources = {};
    for (const source of Object.keys(WEIGHT)) {
      const on = new Set(mine.filter(m => m.source === source).map(m => m.day));
      const off = new Set(marks.filter(m => m.source === source && m.part === part && others.includes(m.day)).map(m => m.day));
      const lift = on.size / here.length - off.size / others.length;
      if (on.size && lift > 0.15) { score += lift * WEIGHT[source]; sources[source] = [...on].sort(); }
    }
    const supportDays = new Set(Object.entries(sources).filter(([s]) => s !== 'calendar').flatMap(([, d]) => d));
    const felt = Object.keys(sources).filter(s => s !== 'calendar').length;
    if (supportDays.size < 2 || !Object.keys(sources).some(s => ['messages', 'journal', 'notes'].includes(s))) continue;
    const ritual = stopped.find(p => p.weekday === weekday && partOf(p.hour) === part);
    if (ritual) score += 0.3;
    const [startHour, endHour] = window(part, mine.filter(m => m.hour).map(m => m.hour), ritual?.hour);
    const confidence = supportDays.size >= 4 && felt >= 3 ? 'high' : supportDays.size >= 3 && felt >= 2 ? 'medium' : 'low';
    found.push({ weekday, name: weekdayName(weekday), part, startHour, endHour, score: +score.toFixed(2), confidence,
      weeksSeen: supportDays.size, weeksLookedAt: here.length, sources });
  }
  return found.sort((a, b) => b.score - a.score);
}

function window(part, hours, ritualHour) {
  const all = ritualHour == null ? hours : [...hours, ritualHour];
  const [lo, hi] = [PARTS[part][0], part === 'evening' ? 23 : PARTS[part][1]];
  const start = Math.max(lo, Math.min(Math.floor(Math.min(...all)), hi - 2));
  return [start, Math.max(start + 2, Math.min(hi, Math.floor(Math.max(...all)) + 1))];
}

export const averageSleep = (sig, keep) => +mean(sig.sleep.filter(keep).map(n => n.hours)).toFixed(1);
