// The built-in rules: what Companion does when no model can be reached.
// Same tools, same checks, simpler words. Nothing here knows who the person is.
import { runTool } from './agent.mjs';
import { onWeekday } from './verify.mjs';
import { READING, PLANNING, SUBMIT_INSIGHT, SUBMIT_PLAN, mentions } from './tools.mjs';
import { weekdayName, weekdayOf, clock, hhmm, toHours, local } from './time.mjs';

const n = (count, one) => `${count} ${one}${count === 1 ? '' : 's'}`;
const time = hours => `${String(Math.floor(hours)).padStart(2, '0')}:${String(Math.round((hours % 1) * 60)).padStart(2, '0')}`;
/** One of their own sentences, the one that names the day when there is one. */
const inTheirWords = (text, day) => { const all = text.split(/(?<=[.!?])\s/); return (all.find(s => s.includes(day)) ?? all[0]).slice(0, 100); };

/** Reads everything, then hands in the strongest pattern. */
export async function insightByRules(ctx) {
  for (const name of Object.keys(READING)) await runTool(READING, name, {}, ctx);
  const best = ctx.told?.weekday ? { ...(ctx.patterns.find(p => p.weekday === ctx.told.weekday) ?? { part: ctx.told.part ?? 'evening', startHour: ctx.told.part === 'morning' ? 7 : 19, endHour: ctx.told.part === 'morning' ? 10 : 22, confidence: 'low' }), weekday: ctx.told.weekday } : ctx.patterns[0];
  if (!best) return;
  const day = weekdayName(best.weekday), stopped = ctx.findings.get('stopped_plans')?.items.filter(i => weekdayOf(i.day) === best.weekday) ?? [];
  const facts = {
    late_messages: items => [`${n(items.length, 'late-night text')} on ${day}s`],
    heavy_messages: items => ctx.findings.has('late_messages') ? [] : [`${n(items.length, 'heavier text')} on ${day}s`, inTheirWords(items.at(-1).text, day)],
    short_sleep: items => [`Slept ${Math.min(...items.map(i => i.value))} to ${Math.max(...items.map(i => i.value))} hours ${best.part === 'morning' ? 'the night before' : 'those nights'}`],
    journal: items => [`You wrote about it on ${n(new Set(items.map(i => i.day)).size, day)}`, inTheirWords(items.at(-1).text, day)],
    notes: items => [`${n(items.length, 'note')} written on ${day}s`, inTheirWords(items.at(-1).text, day)],
    stopped_plans: items => [`${items.at(-1).text} used to be on ${day}s`],
    told: items => ['You told me this yourself', items[0].text.slice(0, 120)],
  };
  const evidence = Object.entries(facts).flatMap(([finding, say]) => {
    const f = ctx.findings.get(finding), items = f && onWeekday(f, best);
    if (!items?.length) return [];
    const [fact, quote] = say(items);
    if (!fact) return [];
    return [{ finding, fact, ...(quote ? { quote } : {}) }];
  });
  if (ctx.told) evidence.sort((a, b) => (b.finding === 'told') - (a.finding === 'told'));
  const why = stopped.length ? `${stopped.at(-1).text} used to fill that time, and it stopped. The gap may be what makes it heavier.`
    : `Several things line up around then more than on your other days. It looks like a time that may ask more of you.`;
  await runTool({ submit_insight: SUBMIT_INSIGHT }, 'submit_insight', { weekday: best.weekday, startHour: best.startHour, endHour: best.endHour, headline: `${day} ${best.part}s look like your hardest time`, why, confidence: best.confidence, evidence: evidence.slice(0, 4) }, ctx);
}

/** Builds options from what the person said helps, then from their places, people and music. */
export async function planByRules(ctx) {
  for (const name of ['what_helps', 'get_sky', 'nearby_places', 'pick_songs', 'find_person']) await runTool(PLANNING, name, {}, ctx);
  await runTool(PLANNING, 'recall_similar', { feeling: ctx.feeling }, ctx);
  const { sig, window: w, day, tz } = ctx, items = [], helps = kind => sig.helps.filter(h => h.kind === kind), evening = w.startHour >= 15;
  const earliest = Math.max(w.startHour - 4, day === local(ctx.now, tz).day ? toHours(hhmm(ctx.now, tz)) + 0.5 : 0);
  const sunset = evening && ctx.sky ? toHours(hhmm(ctx.sky.sunset, tz)) : null;

  const placeHelp = helps('place')[0];
  const place = sig.places.find(p => placeHelp && (mentions(`${placeHelp.title} ${placeHelp.detail}`, p.name) || mentions(p.name, placeHelp.title))) ?? [...sig.places].sort((a, b) => a.driveMinutes - b.driveMinutes)[0];
  if (place) {
    const start = sunset && sunset - 0.5 >= earliest ? sunset - 0.5 : Math.max(earliest, w.startHour - (evening ? 1 : 0));
    const way = place.walkMinutes <= 25 ? `${place.walkMinutes} minutes on foot` : `${place.driveMinutes} minutes by car`;
    items.push({ time: time(start), kind: 'walk', title: `Fresh air at ${place.name}`.slice(0, 48), detail: `It is ${way}.${sunset && ctx.sky ? ` The sun sets at ${clock(sunset)}.` : ' Even a short loop counts.'}`, placeId: place.id, ...(placeHelp ? { helpId: placeHelp.id } : {}) });
  }
  const personHelp = helps('person')[0];
  const trusted = sig.people.filter(p => p.trusted);
  const person = trusted.find(p => personHelp && mentions(`${personHelp.title} ${personHelp.detail}`, p.name)) ?? trusted[0];
  if (person) {
    const hour = Math.max(earliest, w.startHour), kind = evening ? 'meal' : 'call', what = evening ? 'dinner' : 'a quick call';
    items.push({ time: time(hour), kind, title: `Ask ${person.name} to ${evening ? 'dinner' : 'talk'}`, detail: `A question, not a plan yet.`, personId: person.id, ...(personHelp ? { helpId: personHelp.id } : {}) });
    ctx.pendingDraft = { personId: person.id, text: `Hey ${person.name}, are you free for ${what} at ${clock(hour).replace(' AM', evening ? '' : ' AM').replace(' PM', '')} on ${weekdayName(weekdayOf(day))}?` };
  }
  const food = helps('food')[0], music = helps('music')[0], songs = ctx.songs.slice(0, 5);
  const later = Math.min(22, w.startHour + 1);
  if (food) items.push({ time: time(Math.max(earliest, later)), kind: 'meal', title: food.title.slice(0, 48), detail: (food.detail || 'Something you like, at your own pace.').slice(0, 140), helpId: food.id });
  if (songs.length) items.push({ time: time(Math.max(earliest, Math.min(22.25, w.startHour + 1.5))), kind: 'music', title: 'Your own music, just for you', detail: `Starting with ${songs[0]}.`.slice(0, 140), ...(music ? { helpId: music.id } : {}) });
  if (items.length < 3) items.push({ time: time(Math.max(earliest, Math.min(22.5, w.startHour + 2))), kind: 'rest', title: 'A slow, easy hour', detail: 'Something warm to drink, and nothing you have to do.' });
  items.sort((a, b) => a.time.localeCompare(b.time));

  if (ctx.pendingDraft) await runTool(PLANNING, 'draft_message', ctx.pendingDraft, ctx);
  const name = weekdayName(weekdayOf(day));
  return runTool({ submit_plan: SUBMIT_PLAN }, 'submit_plan', { title: `A gentler ${name}`, intro: `A few ideas for ${name}, built from what helps you. Pick one, a few, or none.`, notification: `A few ideas for ${name} are ready.`, items, songs }, ctx);
}

/** What the words ask for, by simple phrases. Used only when no model can be reached. */
export function readTalk(text, { context, people, plan, itemId }) {
  const t = text.toLowerCase().replace(/[\u2019]/g, "'");
  if (plan) {
    const dropped = people.filter(p => new RegExp(`\\b(not|without|don'?t want|no)\\b[^.]{0,25}\\b${p.name.toLowerCase()}\\b`).test(t)).map(p => p.name);
    if (dropped.length) return { does: 'without', names: dropped };
    const move = t.match(/\b(earlier|sooner|later)\b/);
    const item = plan.items.find(i => i.id === itemId) ?? plan.items.find(i => (i.title + ' ' + i.kind).toLowerCase().split(/\W+/).some(w => w.length > 3 && t.includes(w))) ?? (t.includes('dinner') && plan.items.find(i => i.kind === 'meal'));
    const said = t.match(/\b(?:at|to|like|around|for) (\d{1,2})(?::([0-5]\d))?\b/);
    if (item && said && +said[1] <= 12) { const to = +said[1] % 12 + (plan.items[0].at.slice(11, 13) >= '12' ? 12 : 0) + (said[2] ?? 0) / 60; return { does: 'move', item, to }; }
    if (move && item) return { does: 'move', item, by: move[1] === 'later' ? 1 : -1 };
  }
  if (context === 'insight' && /\b(no|not|actually|wrong|isn'?t|more like|it'?s (the|on))\b/.test(t)) return { does: 'correct' };
  if (/\b(today|tonight|yesterday|this morning|felt|feel|was hard|because|miss)\b/.test(t)) return { does: 'log' };
  return { does: 'listen' };
}
/** The weekday and part of day in a correction, if they named one. */
export function readCorrection(text) {
  const t = text.toLowerCase(), named = [1, 2, 3, 4, 5, 6, 7].filter(d => t.includes(weekdayName(d).toLowerCase()));
  const kept = named.filter(d => !new RegExp(`\\b(not|isn'?t) (really )?(on )?${weekdayName(d).toLowerCase()}`).test(t));
  return { weekday: kept.at(-1), part: /\bmorning/.test(t) ? 'morning' : /\b(evening|night)/.test(t) ? 'evening' : undefined };
}
