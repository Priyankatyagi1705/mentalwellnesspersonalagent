// The model proposes, this file decides. Everything a person will read is checked against what is actually in their data.
// Each check returns plain sentences the model can act on; an empty list means it passed.
import { weekdayName, addDays, at, iso, toHours, local, clock, hhmm } from './time.mjs';
import { plain } from './patterns.mjs';

const NUMBER_WORDS = { one: 1, two: 2, three: 3, four: 4, five: 5, six: 6, seven: 7, eight: 8, nine: 9, ten: 10, eleven: 11, twelve: 12 };
const DIAGNOSIS = /\b(diagnos\w*|depress\w*|disorder|ptsd|trauma\w*|anxiety|addict\w*|insomnia|bipolar|clinical\w*|symptom\w*|therapy|therapist)\b/i;
const FEELINGS = /\b(sad|lonely|alone|hard|tough|rough|miss|missing|breakup|broke|ex|cry|anxious|hurt|dread|pain|grief|heart\w*|feel\w*|mood|cope|coping|mental|wellness|therapy|sleep|late[- ]night)\b/i;
const NO_TABLE = /\b(reserv\w*|booked|book (a|the) table|table (is|for|at)|tickets?)\b/i;
const escape = s => s.replace(/[.*+?^${}()|[\]\\]/g, '\\$&');
export const mentions = (text, name) => new RegExp(`\\b${escape(name)}\\b`, 'i').test(text);
const LEVELS = ['low', 'medium', 'high'];

/** What one finding shows on this weekday. A short night before a hard morning belongs to that morning. */
export function onWeekday(finding, pattern) {
  if (finding.told) return finding.items;
  const nightBefore = finding.source === 'sleep' && pattern.part === 'morning';
  const wanted = nightBefore ? (pattern.weekday + 5) % 7 + 1 : pattern.weekday;
  return finding.items.filter(i => new Date(`${i.day}T00:00Z`).getUTCDay() + 1 === wanted);
}

const MONTHS = ['jan', 'feb', 'mar', 'apr', 'may', 'jun', 'jul', 'aug', 'sep', 'oct', 'nov', 'dec'];
/** Takes out dates that really are in the finding ("Dec 6, 13 and 20", "12/6"), leaving counts to be checked. */
function withoutRealDates(text, items) {
  const days = new Set(items.map(i => i.day?.slice(5))), real = (m, d) => days.has(`${String(m).padStart(2, '0')}-${String(d).padStart(2, '0')}`);
  return plain(text)
    .replace(/\b(jan|feb|mar|apr|may|jun|jul|aug|sep|oct|nov|dec)[a-z]*\.? \d{1,2}(?:(?:, and |, | and | & )\d{1,2}\b(?! (?:short|late|text|night|entr|note)))*/gi, all => all.match(/\d+/g).every(d => real(MONTHS.indexOf(all.slice(0, 3).toLowerCase()) + 1, d)) ? '' : all)
    .replace(/\b(\d{1,2})\/(\d{1,2})\b/g, (all, m, d) => real(m, d) ? '' : all);
}
function numbersIn(text) {
  const found = [...text.toLowerCase().matchAll(/\d+(?:\.\d+)?|\b(?:one|two|three|four|five|six|seven|eight|nine|ten|eleven|twelve)\b/g)];
  return found.map(m => NUMBER_WORDS[m[0]] ?? Number(m[0]));
}
function allowedNumbers(items, finding, pattern) {
  const ok = new Set([items.length, new Set(items.map(i => i.day)).size, pattern.weeksLookedAt, pattern.startHour, pattern.endHour, pattern.startHour % 12 || 12, pattern.endHour % 12 || 12]);
  for (const i of items) {
    if (i.hour != null) { const h = Math.floor(i.hour) % 24; ok.add(h % 12 || 12); ok.add(h); ok.add(Math.round((i.hour % 1) * 60)); }
    if (i.text) for (const n of numbersIn(plain(i.text))) ok.add(n);   // a number they wrote themselves
    if (i.value != null) { ok.add(i.value); ok.add(Math.round(i.value)); ok.add(Math.round(i.value * 2) / 2); }
  }
  for (const n of finding.numbers ?? []) { ok.add(n); ok.add(Math.round(n)); }
  return ok;
}

/** Returns { errors } or { insight }. Sources and days are filled in from the finding, never taken from the model. */
export function checkInsight(input, { patterns, findings, id, told, name }) {
  const errors = [];
  let pattern = patterns.find(p => p.weekday === input.weekday && input.startHour < p.endHour && input.endHour > p.startHour);
  if (!pattern && told?.weekday === input.weekday)   // the person corrected us: their word is enough, but we say we are less sure
    pattern = { weekday: input.weekday, part: input.startHour < 12 ? 'morning' : 'evening', startHour: input.startHour, endHour: input.endHour, confidence: 'low', weeksLookedAt: 4 };
  if (!pattern) return { errors: [`Nothing computed supports ${weekdayName(input.weekday) ?? 'that day'} ${input.startHour}-${input.endHour}. Supported: ${patterns.map(p => `weekday ${p.weekday} (${p.name}) ${p.startHour}-${p.endHour}`).join('; ') || 'none'}.`] };
  if (Math.abs(input.startHour - pattern.startHour) > 1 || Math.abs(input.endHour - pattern.endHour) > 1) errors.push(`Use the computed hours ${pattern.startHour}-${pattern.endHour}.`);

  const evidence = [];
  const once = (input.evidence ?? []).filter((e, i, all) => all.findIndex(x => x.finding === e.finding) === i);   // one fact per finding
  for (const [n, e] of once.slice(0, 4).entries()) {
    const finding = findings.get(e.finding);
    if (!finding) { errors.push(`evidence ${n + 1}: "${e.finding}" is not a finding. Use one of: ${[...findings.keys()].join(', ')}.`); continue; }
    const items = onWeekday(finding, pattern);
    if (!items.length) { errors.push(`evidence ${n + 1}: ${e.finding} has nothing on ${weekdayName(pattern.weekday)}.`); continue; }
    const wrong = numbersIn(withoutRealDates(e.fact ?? '', items)).filter(x => !allowedNumbers(items, finding, pattern).has(x));
    if (wrong.length) errors.push(`evidence ${n + 1}: ${wrong.join(', ')} does not match the data. ${finding.name} on that weekday: ${items.length} item(s) on ${new Set(items.map(i => i.day)).size} day(s).`);
    if (!e.fact || e.fact.length > 90) errors.push(`evidence ${n + 1}: fact must be 1 to 90 characters.`);
    if (DIAGNOSIS.test(e.fact)) errors.push(`evidence ${n + 1}: state what was observed, no clinical words.`);
    const limit = plain(e.fact).match(/\b(under|below|less than|over|more than|above) (\d+(?:\.\d+)?)/i), values = items.map(i => i.value).filter(v => v != null);
    if (limit && values.length && !values.every(v => /under|below|less/i.test(limit[1]) ? v < +limit[2] : v > +limit[2])) errors.push(`evidence ${n + 1}: "${limit[0]}" is not true of every night (${values.join(', ')}).`);
    for (const [, said] of plain(e.fact).matchAll(/"([^"]{4,})"/g)) if (!items.some(i => plain(i.text).includes(said.replace(/[.,]$/, '')))) errors.push(`evidence ${n + 1}: the words in quotation marks are not in ${e.finding}.`);
    let quote = null;
    if (e.quote) {
      const source = items.find(i => i.text?.includes(e.quote)) ?? items.find(i => i.text && plain(i.text).includes(plain(e.quote)));
      if (!source) errors.push(`evidence ${n + 1}: the quote is not in ${e.finding} on that weekday. Copy an exact piece of the text, or leave the quote out.`);
      else quote = source.text.includes(e.quote) ? e.quote : source.text.substr(plain(source.text).indexOf(plain(e.quote)), e.quote.length);
    }
    evidence.push({ id: `e${n + 1}`, source: finding.source, fact: e.fact, days: [...new Set(items.map(i => i.day))].filter(Boolean).sort(), ...(quote ? { quote } : {}) });
  }
  if (evidence.length < (told ? 1 : 2)) errors.push('Give at least 2 pieces of evidence from different findings.');
  if (!input.headline || input.headline.length > 70) errors.push('headline must be 1 to 70 characters.');
  if (!mentions(input.headline ?? '', weekdayName(pattern.weekday)) && !mentions(input.headline ?? '', weekdayName(pattern.weekday) + 's')) errors.push(`headline must name ${weekdayName(pattern.weekday)}.`);
  if (name && mentions(`${input.headline} ${input.why}`, name)) errors.push('Speak to them as "you" and "your", not by name.');
  if (!input.why || input.why.length > 260) errors.push('why must be 1 to 260 characters.');
  if (DIAGNOSIS.test(`${input.headline} ${input.why}`)) errors.push('Never diagnose or use clinical words.');
  if (!/\b(may|might|could|looks?|seems?|probably|perhaps|maybe)\b/i.test(input.why ?? '')) errors.push('why is a guess, so word it as one (may, seems, looks like).');
  if (errors.length) return { errors };
  const confidence = LEVELS[Math.min(LEVELS.indexOf(pattern.confidence), Math.max(0, LEVELS.indexOf(input.confidence)))];
  return { insight: { id, headline: input.headline, why: input.why, weekday: pattern.weekday, startHour: pattern.startHour, endHour: pattern.endHour, confidence, evidence } };
}

/** Rejects any words that say someone else is free, coming or has agreed, unless they really said yes. */
export function claimsAnswer(text, people, confirmed = []) {
  for (const sentence of plain(text).split(/(?<=[.!?])\s+|\n/)) {
    const asking = /\b(ask|asks|asking|if|whether|invite|would|could|want to|text|message|call|reach out|not asked|see if)\b/i.test(sentence) || sentence.trim().endsWith('?');
    for (const person of people) {
      if (confirmed.includes(person.id) || !mentions(sentence, person.name)) continue;
      const name = escape(person.name);
      const says = new RegExp(`\\b${name}\\b(?:'s|'ll| is| will| has| can)?(?: \\w+)? (?:be )?(?:free|available|coming|joining|expecting|waiting|in|said yes|agreed|there|on (?:her|his|their) way|confirmed)\\b`, 'i');
      if ((says.test(sentence) && !/\b(if|whether)\b/i.test(sentence) && !sentence.trim().endsWith('?')) || (!asking && new RegExp(`\\b(with|join|meet|see) ${name}\\b`, 'i').test(sentence)))
        return `"${sentence.trim()}" sounds as if ${person.name} already said yes. Nobody has answered. Say "Ask ${person.name} ..." instead.`;
    }
    if (!asking && /\b(she|he|they)(?:'s|'re|'ll| is| are| will) (?:be )?(?:free|available|coming|joining|waiting|expecting)\b/i.test(sentence)) return `"${sentence.trim()}" claims an answer nobody gave.`;
  }
  return null;
}

/** A note to someone. It has to ask, and it must not tell them anything private. */
export function checkDraft({ text, to, avoid }) {
  const errors = [];
  if (!text || text.length > 200) errors.push('The note must be 1 to 200 characters.');
  if (!text?.includes('?')) errors.push(`The note must ask ${to.name} a question, such as "are you free for dinner at 7 on Sunday?"`);
  if (avoid.some(n => mentions(text ?? '', n)) || /\b(breakup|broke up|therap\w*|my app|companion|depress\w*|can'?t sleep)\b/i.test(text ?? '')) errors.push('Leave out private details: no exes, no health, no mention of this app.');
  if (NO_TABLE.test(text ?? '')) errors.push('Do not claim or promise a reservation.');
  return errors;
}

/** Everything about a plan. ctx: { day, now, tz, places, people, avoid, songs, sky, draft, helps, asks, window, id } */
export function checkPlan(input, ctx) {
  const errors = [], { day, now, tz, people, avoid } = ctx;
  const confirmed = Object.entries(ctx.asks ?? {}).filter(([, a]) => a.status === 'confirmed').map(([id]) => id);
  const items = [], counts = {}, used = new Set();
  const raw = input.items ?? [];
  if (raw.length < 2 || raw.length > 5) errors.push('Offer 2 to 5 options.');
  let previous = 0;
  for (const [n, i] of raw.slice(0, 5).entries()) {
    const label = `item ${n + 1}`, text = `${i.title}. ${i.detail}`;
    if (!/^([01]\d|2[0-3]):[0-5]\d$/.test(i.time ?? '')) { errors.push(`${label}: time must look like 18:30.`); continue; }
    const when = at(day, i.time, tz), hour = toHours(i.time);
    if (when <= now) errors.push(`${label}: ${i.time} has already passed.`);
    if (+when < previous) errors.push(`${label}: put items in time order.`);
    if (hour >= 23 || hour < 5) errors.push(`${label}: nothing after 11 PM.`);
    if (hour < ctx.window.startHour - 5 || hour > ctx.window.endHour + 4) errors.push(`${label}: too far from the hard hours. Stay between ${ctx.window.startHour - 5}:00 and ${Math.min(22, ctx.window.endHour + 4)}:59.`);
    previous = +when;
    if (!i.title || i.title.length > 48) errors.push(`${label}: title must be 1 to 48 characters.`);
    if (!i.detail || i.detail.length > 140) errors.push(`${label}: detail must be 1 to 140 characters.`);
    if (i.placeId && !ctx.places.some(p => p.id === i.placeId)) errors.push(`${label}: placeId is not one of their places.`);
    if (i.kind === 'sunset') {
      if (!ctx.sky) errors.push(`${label}: call get_sky before offering a sunset.`);
      else if (Math.abs(+when - +new Date(ctx.sky.sunset)) > 45 * 60_000) errors.push(`${label}: sunset is at ${hhmm(ctx.sky.sunset, tz)}.`);
    }
    if (i.kind === 'walk' && ctx.sky && ctx.window.startHour >= 15 && +when > +new Date(ctx.sky.sunset) + 30 * 60_000) errors.push(`${label}: it is dark by then. Start a walk before sunset, ${hhmm(ctx.sky.sunset, tz)}.`);
    const person = people.find(p => p.id === i.personId) ?? people.find(p => !avoid.includes(p.name) && mentions(text, p.name));
    if (i.personId && !people.some(p => p.id === i.personId && p.trusted)) errors.push(`${label}: personId is not a trusted person.`);
    let status = 'ready', detail = i.detail;
    if (person) {
      const asked = ctx.asks?.[person.id];
      status = asked && asked.time === i.time ? asked.status : 'askFirst';
      if (status !== 'confirmed' && !mentions(i.title, person.name)) errors.push(`${label}: title must be like "Ask ${person.name} to dinner".`);
      else if (status !== 'confirmed' && !/^(ask|see if|invite)\b/i.test(i.title)) errors.push(`${label}: start the title with "Ask ${person.name}".`);
      if (status === 'askFirst' && !/not asked yet/i.test(detail)) detail = `${detail.replace(/\s*$/, '').replace(/([^.!?])$/, '$1.')} Not asked yet.`;
    }
    if (i.helpId) used.add(i.helpId);
    counts[i.kind] = (counts[i.kind] ?? 0) + 1;
    items.push({ id: `${i.kind}-${counts[i.kind]}`, at: iso(when, tz), kind: i.kind, title: i.title, detail, ...(i.placeId ? { placeId: i.placeId } : {}), status, person: person?.id });
  }

  const shown = [input.title, input.intro, ...raw.flatMap(i => [i.title, i.detail])].join('\n');
  const claim = claimsAnswer(shown, people, confirmed);
  if (claim) errors.push(claim);
  for (const name of avoid) if (mentions(shown, name)) errors.push(`Do not bring up ${name}.`);
  if (NO_TABLE.test(shown)) errors.push('We cannot know about tables, bookings or tickets. Leave them out.');
  if (DIAGNOSIS.test(shown)) errors.push('No clinical words.');
  if (!input.title || input.title.length > 48) errors.push('title must be 1 to 48 characters.');
  if (!input.intro || input.intro.length > 180) errors.push('intro must be 1 to 180 characters.');

  const songs = input.songs ?? [];
  for (const s of songs) if (!ctx.songs.includes(s)) errors.push(`"${s}" is not a song they can be given. Copy titles exactly from pick_songs.`);
  const usable = ctx.helps.filter(h => ['person', 'place', 'food', 'music'].includes(h.kind));
  const covered = usable.filter(h => used.has(h.id) || (h.kind === 'music' && songs.length));
  if (!ctx.relaxed && covered.length < Math.min(2, usable.length)) errors.push(`Build from what they said helps first. Set helpId for: ${usable.map(h => `${h.id} (${h.title})`).join(', ')}.`);

  const notice = input.notification ?? '';
  if (!notice || notice.length > 80) errors.push('notification must be 1 to 80 characters.');
  if (people.some(p => mentions(notice, p.name)) || avoid.some(n => mentions(notice, n)) || mentions(notice, ctx.name || '\0')) errors.push('notification must not contain any name.');
  if (FEELINGS.test(notice)) errors.push('notification shows on a lock screen. Nothing about feelings, sleep or the past.');

  const asked = items.find(i => i.status === 'askFirst');
  let message = null;
  if (asked) {
    const person = people.find(p => p.id === asked.person);
    if (!ctx.draft || ctx.draft.to !== person.name) errors.push(`Write the note to ${person.name}: set note, a question that names the day and time.`);
    else if (!saysTime(ctx.draft.text, hhmm(asked.at, tz))) errors.push(`The note to ${person.name} must name the same time as the item, ${clock(toHours(hhmm(asked.at, tz)))}.`);
    else message = ctx.draft;
  }
  if (errors.length) return { errors: [...new Set(errors)] };
  const place = ctx.places.find(p => p.id === items.find(i => i.placeId)?.placeId);
  const plan = { id: ctx.id, title: input.title, intro: input.intro, day, items, songs, notification: notice, notifyAt: iso(notifyAt({ day, now, tz, first: items[0], ask: !!message }), tz) };
  if (ctx.sky) plan.sky = ctx.sky;
  if (message) plan.message = message;
  if (place) plan.place = place;
  return { plan };
}

export function saysTime(text, time) {
  const h = toHours(time), hour = Math.floor(h) % 12 || 12, min = time.slice(3);
  return new RegExp(min === '00' ? `\\b${hour}(:00)?\\b(?!:)` : `\\b${hour}:${min}\\b`).test(text);
}

/** One nudge. With someone to ask it comes the day before or sooner, so they have time to answer. Never late at night. */
function notifyAt({ day, now, tz, first, ask }) {
  const today = local(now, tz).day;
  if (ask && today < day) {
    const tonight = at(today, '18:00', tz);
    return tonight > now ? tonight : at(addDays(today, 1), today < addDays(day, -1) ? '18:00' : '09:00', tz);
  }
  return new Date(Math.max(+at(day, '09:00', tz), +now + 60_000, +new Date(first.at) - 60 * 60_000));
}
