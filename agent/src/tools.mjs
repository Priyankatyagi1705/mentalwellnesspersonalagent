// What the agent can do. Every tool is ordinary code over what this person shared.
// Each run returns: out (for the model), step (what the phone shows), and sometimes a finding the insight can cite.
import * as P from './patterns.mjs';
import { span, weekdayName, weekdayOf, clock, local, daysBetween } from './time.mjs';
import { getSky } from './partners/sky.mjs';
import { checkDraft, checkInsight, checkPlan, mentions } from './verify.mjs';

const obj = (properties, required = Object.keys(properties)) => ({ type: 'object', properties, required });
const str = description => ({ type: 'string', description });
const int = description => ({ type: 'integer', description });
const count = (n, one, many = one + 's') => `${n} ${n === 1 ? one : many}`;
const cut = (s, n) => s.length > n ? s.slice(0, n) : s;
const when = i => `${weekdayName(weekdayOf(i.day))} ${i.day}, ${clock(i.hour)}`;

/** Group items by the weekday they were lived on. */
function byWeekday(items, extra = () => ({})) {
  const g = {};
  for (const i of items) (g[weekdayName(weekdayOf(i.day))] ??= []).push(i);
  return Object.fromEntries(Object.entries(g).map(([d, list]) => [d, { count: list.length, days: [...new Set(list.map(i => i.day))].sort(), ...extra(list) }]));
}
const top = groups => Object.entries(groups).sort((a, b) => b[1].count - a[1].count)[0];
const recent = (items, ctx) => { const from = P.lookback(ctx.now, ctx.tz)[0]; return items.filter(i => i.day >= from); };

/** People whose shared music and memories to keep out of a good evening. */
export function toAvoid(sig) {
  const trusted = sig.people.filter(p => p.trusted).map(p => p.name);
  const exes = sig.people.filter(p => !p.trusted && /\b(ex|former)\b/i.test(p.relation)).map(p => p.name);
  const shared = sig.playlists.map(p => p.sharedWith).filter(n => n && !trusted.includes(n));
  return [...new Set([...exes, ...shared])];
}
export function safeSongs(sig) {
  const avoid = toAvoid(sig), shared = p => p.sharedWith && avoid.includes(p.sharedWith);
  const tainted = new Set(sig.playlists.filter(shared).flatMap(p => p.songs));
  return sig.playlists.filter(p => !shared(p)).map(p => ({ ...p, songs: p.songs.filter(s => !tainted.has(s)) })).filter(p => p.songs.length);
}
/** Past moments we may compare with, newest first. */
export const moments = (sig, tz) => [
  ...P.entries(sig.journal, tz).map(e => ({ id: `journal:${e.id}`, kind: 'journal', day: e.day, text: e.text })),
  ...P.entries(sig.notes, tz).map(e => ({ id: `notes:${e.id}`, kind: 'notes', day: e.day, text: e.text })),
  ...P.lateMessages(sig, tz).map(m => ({ id: `messages:${m.id}`, kind: 'messages', day: m.day, text: m.text })),
];

export const READING = {
  find_late_messages: {
    description: 'Texts the person sent after 10 PM, by weekday. After midnight counts as the evening before.',
    parameters: obj({}),
    run(_, ctx) {
      const items = recent(P.lateMessages(ctx.sig, ctx.tz), ctx), groups = byWeekday(items, l => ({ to: [...new Set(l.map(m => m.chat))], texts: l.slice(-5).map(m => ({ at: when(m), text: cut(m.text, 160) })) }));
      if (!items.length) return { out: { found: 0 }, step: { source: 'messages', title: 'Looked for late-night texts', detail: 'None in the last four weeks' } };
      const [day, g] = top(groups);
      return { out: { by_weekday: groups }, finding: { name: 'late_messages', source: 'messages', items: items.map(m => ({ day: m.day, hour: m.hour, text: m.text })) },
        step: { source: 'messages', title: 'Found late-night texts', detail: `${g.count} of ${items.length} were on ${day} nights, to ${g.to.join(' and ')}` } };
    },
  },
  find_heavy_messages: {
    description: 'Texts at any hour where the person used heavy words, by weekday.',
    parameters: obj({}),
    run(_, ctx) {
      const items = recent(P.heavyMessages(ctx.sig, ctx.tz), ctx), groups = byWeekday(items, l => ({ to: [...new Set(l.map(m => m.chat))], texts: l.slice(-5).map(m => ({ at: when(m), text: cut(m.text, 160) })) }));
      if (!items.length) return { out: { found: 0 }, step: { source: 'messages', title: 'Read for heavier moments', detail: 'Nothing stood out in the words' } };
      const [day, g] = top(groups);
      return { out: { by_weekday: groups }, finding: { name: 'heavy_messages', source: 'messages', items: items.map(m => ({ day: m.day, hour: m.hour, text: m.text })) },
        step: { source: 'messages', title: 'Read for heavier moments', detail: `${count(g.count, 'text')} on ${day}s, around ${clock(Math.min(...g.texts.length ? items.filter(i => weekdayName(weekdayOf(i.day)) === day).map(i => i.hour) : [0]))}` } };
    },
  },
  sleep_by_night: {
    description: 'Hours slept by the weekday the night began on, and which nights were short for this person.',
    parameters: obj({}),
    run(_, ctx) {
      const { usual, nights } = P.shortNights(ctx.sig), items = recent(nights, ctx);
      if (!items.length) return { out: { usual_hours: usual, short_nights: 0 }, step: { source: 'sleep', title: 'Checked your sleep', detail: usual ? `Steady, around ${usual} hours` : 'Not enough nights to compare' } };
      const groups = byWeekday(items, l => ({ hours: l.map(n => n.hours) })), [day, g] = top(groups);
      const other = P.averageSleep(ctx.sig, n => !nights.some(s => s.day === n.day));
      return { out: { usual_hours: usual, average_other_nights: other, short_nights_by_weekday: groups }, finding: { name: 'short_sleep', source: 'sleep', numbers: [usual, other], items: items.map(n => ({ day: n.day, value: n.hours })) },
        step: { source: 'sleep', title: 'Compared your nights', detail: `${day}s: ${span(g.hours)} hours. Other nights: about ${other}` } };
    },
  },
  read_journal: {
    description: 'Journal entries and notes from the last four weeks, with the weekday they were written.',
    parameters: obj({}),
    run(_, ctx) {
      const j = recent(P.entries(ctx.sig.journal, ctx.tz), ctx), n = recent(P.entries(ctx.sig.notes, ctx.tz), ctx), all = [...j, ...n];
      if (!all.length) return { out: { entries: 0 }, step: { source: 'journal', title: 'Opened your journal', detail: 'Nothing from the last four weeks' } };
      const finding = (name, items) => items.length && { name, source: name, items: items.map(e => ({ day: e.day, hour: e.hour, text: e.text })) };
      const [day, g] = top(byWeekday(all));
      return { out: { journal: j.slice(-8).map(e => ({ at: when(e), text: cut(e.text, 320) })), notes: n.slice(-8).map(e => ({ at: when(e), text: cut(e.text, 320) })) },
        finding: [finding('journal', j), finding('notes', n)].filter(Boolean),
        step: { source: j.length ? 'journal' : 'notes', title: 'Read what you wrote', detail: `${count(all.length, 'entry', 'entries')}, ${g.count} on ${day}s` } };
    },
  },
  evenings_without_plans: {
    description: 'Evenings with nothing in the calendar, by weekday.',
    parameters: obj({}),
    run(_, ctx) {
      const days = P.emptyEvenings(ctx.sig, ctx.now, ctx.tz), groups = byWeekday(days.map(day => ({ day })));
      if (!days.length) return { out: { empty_evenings: 0 }, step: { source: 'calendar', title: 'Looked at your evenings', detail: ctx.sig.calendar.length ? 'They have all had something in them' : 'No calendar shared' } };
      const always = Object.entries(groups).filter(([, g]) => g.count === 4).map(([d]) => d);
      return { out: { by_weekday: groups }, finding: { name: 'empty_evenings', source: 'calendar', items: days.map(day => ({ day })) },
        step: { source: 'calendar', title: 'Looked at your evenings', detail: always.length && always.length < 4 ? `${always.join(', ')} evenings have been open every week` : `${days.length} of the last 28 had nothing planned` } };
    },
  },
  plans_that_stopped: {
    description: 'Things that used to be in the calendar every week and are not any more.',
    parameters: obj({}),
    run(_, ctx) {
      const stopped = P.stoppedPlans(ctx.sig, ctx.now, ctx.tz);
      if (!stopped.length) return { out: { stopped: [] }, step: { source: 'calendar', title: 'Looked for changes in your week', detail: 'Your regular plans are still going' } };
      const s = stopped[0];
      return { out: { stopped: stopped.map(p => ({ title: p.title, weekday: weekdayName(p.weekday), at: clock(p.hour), times: p.days.length, last: p.last, weeks_missed: p.weeksMissed })) },
        finding: { name: 'stopped_plans', source: 'calendar', numbers: stopped.map(p => p.weeksMissed), items: stopped.flatMap(p => p.days.map(day => ({ day, hour: p.hour, text: p.title }))) },
        step: { source: 'calendar', title: 'Noticed something that stopped', detail: `${s.title}, ${weekdayName(s.weekday)}s at ${clock(s.hour)}. Last on ${s.last.slice(5).replace('-', '/')}` } };
    },
  },
  compare_weekdays: {
    description: 'Statistics: which weekday and hours stand out from the rest of their own month, with scores. Use this to choose the window.',
    parameters: obj({}),
    run(_, ctx) {
      const list = ctx.patterns.slice(0, 3), best = list[0];
      return { out: { ranked: list.map(({ sources, ...p }) => ({ ...p, sources: Object.keys(sources) })), days_compared: P.LOOKBACK },
        step: { source: 'thinking', title: 'Compared every day of the week', detail: best ? `${best.name} ${best.part}s stand out from the rest` : 'No day stands out yet' } };
    },
  },
};

export const PLANNING = {
  what_helps: {
    description: 'What the person said helps on a bad night, what they liked or skipped before, and what they asked for. Start here.',
    parameters: obj({}),
    run(_, ctx) {
      const learned = ctx.memories.filter(m => ['helps', 'preference'].includes(m.kind)).slice(0, 8);
      return { out: { helps: ctx.sig.helps, learned: learned.map(m => `${m.title}: ${m.detail}`) },
        step: { source: 'memory', title: 'Started from what helps you', detail: ctx.sig.helps.slice(0, 3).map(h => h.title).join(', ') || (learned.length ? `${count(learned.length, 'thing')} you taught me` : 'Nothing saved yet, so keeping it simple') } };
    },
  },
  get_sky: {
    description: 'Sunset time and chance of color on the day of the plan.',
    parameters: obj({}),
    async run(_, ctx) {
      if (ctx.lat == null || ctx.lon == null) return { out: { error: 'no location shared' }, step: { source: 'sky', title: 'Skipped the sky', detail: 'No location shared' } };
      const { clouds, ...sky } = await (ctx.getSky ?? getSky)({ lat: ctx.lat, lon: ctx.lon, day: ctx.day, tz: ctx.tz });
      ctx.sky = sky;
      return { via: { partner: 'open-meteo', status: sky.live ? 'live' : 'local' }, out: { ...sky, clouds }, step: { source: 'sky', title: sky.live ? `Checked ${weekdayName(weekdayOf(ctx.day))}'s sky` : 'Worked out the sunset', detail: sky.summary } };
    },
  },
  nearby_places: {
    description: 'Places the person already goes to, nearest first.',
    parameters: obj({}),
    run(_, ctx) {
      const list = [...ctx.sig.places].sort((a, b) => a.driveMinutes - b.driveMinutes).slice(0, 8);
      return { out: list.map(({ lat, lon, ...p }) => p), step: { source: 'location', title: 'Looked at places you like', detail: list[0] ? `${list[0].name}, ${list[0].walkMinutes <= 25 ? `${list[0].walkMinutes} min walk` : `${list[0].driveMinutes} min drive`}` : 'None shared' } };
    },
  },
  pick_songs: {
    description: 'Songs from their own playlists. Anything shared with someone they are getting over is already removed.',
    parameters: obj({}),
    run(_, ctx) {
      const lists = safeSongs(ctx.sig), left = ctx.sig.playlists.length - lists.length;
      ctx.songs = lists.flatMap(p => p.songs);
      return { out: lists.map(p => ({ playlist: p.name, songs: p.songs.slice(0, 8) })), step: { source: 'music', title: 'Picked some music', detail: lists[0] ? `From "${lists[0].name}"${left > 0 ? `. Left out ${count(left, 'shared playlist')}` : ''}` : 'No playlists shared' } };
    },
  },
  find_person: {
    description: 'People they trust, and when they last saw each other. We cannot see anyone\'s calendar: nobody is known to be free.',
    parameters: obj({}),
    run(_, ctx) {
      const today = local(ctx.now, ctx.tz).day;
      const list = ctx.sig.people.filter(p => p.trusted).map(p => ({ ...p, weeksSinceSeen: p.lastSeen ? Math.round(daysBetween(p.lastSeen.slice(0, 10), today) / 7) : null }));
      const p = list[0];
      return { out: { trusted: list, note: 'Ask first. Nobody has been asked.' }, step: { source: 'people', title: p ? `Thought of ${p.name}` : 'Looked for someone to ask', detail: p ? (p.weeksSinceSeen > 1 ? `You last met about ${p.weeksSinceSeen} weeks ago. We can ask` : 'Someone you trust. We can ask') : 'No one marked as trusted' } };
    },
  },
  recall_similar: {
    description: 'Past moments that felt like this one, in their own words.',
    parameters: obj({ feeling: str('a few words describing the hard moment') }),
    async run({ feeling }, ctx) {
      const all = moments(ctx.sig, ctx.tz), { found, by } = await ctx.recall(all, String(feeling ?? ctx.feeling).slice(0, 200));
      return { via: { partner: 'pinecone', status: by === 'pinecone' ? 'live' : 'local' }, out: found.map(m => ({ day: m.day, text: cut(m.text, 200) })), step: { source: 'memory', title: 'Remembered similar nights', detail: found.length ? `${count(found.length, 'moment')} that felt like this` : 'Nothing quite like it' } };
    },
  },
  draft_message: {
    description: 'Write a short note that ASKS a trusted person, in the person\'s own casual voice, naming day and time. It is only a draft. Example: "Hey, are you free for dinner at 7 on Sunday?"',
    parameters: obj({ personId: str('id from find_person'), text: str('the note, under 200 characters') }),
    run({ personId, text }, ctx) {
      const to = ctx.sig.people.find(p => p.id === personId && p.trusted);
      if (!to) return { out: { error: 'personId must be a trusted person from find_person' } };
      const errors = checkDraft({ text, to, avoid: ctx.avoid });
      if (errors.length) return { out: { errors } };
      ctx.draft = { to: to.name, text };
      return { out: { ok: true, note: 'Saved as a draft. Not sent.' }, step: { source: 'people', title: `Drafted a note to ${to.name}`, detail: 'Nothing is sent unless you say so' } };
    },
  },
};

export const SUBMIT_INSIGHT = {
  description: 'Hand in what you found. It is checked against the data; fix any errors it returns.',
  parameters: obj({
    weekday: int('1 = Sunday ... 7 = Saturday'), startHour: int('24h'), endHour: int('24h'),
    headline: str('like "Sunday evenings look like your hardest time"'), why: str('your gentle guess at why, 1 or 2 short sentences, to "you", worded as a guess (may, seems)'),
    confidence: { type: 'string', enum: ['low', 'medium', 'high'] },
    evidence: { type: 'array', description: '2 to 4, strongest first, different findings', items: obj({
      finding: { type: 'string', enum: ['late_messages', 'heavy_messages', 'short_sleep', 'journal', 'notes', 'empty_evenings', 'stopped_plans', 'told'] },
      fact: str('short observed fact, under 80 characters, only numbers seen in the tools, like "4 late-night texts to Sam"'), quote: str('optional, exact copy of a few of their words') }, ['finding', 'fact']) },
  }),
  run(input, ctx) {
    const result = checkInsight(input, { patterns: ctx.patterns, findings: ctx.findings, id: ctx.newId(), told: ctx.told, name: ctx.name });
    if (result.errors) return { out: { errors: result.errors } };
    ctx.insight = result.insight;
    return { out: { ok: true }, step: { source: 'thinking', title: 'Checked it against your data', detail: `${count(result.insight.evidence.length, 'fact')}, each one traced back` } };
  },
};

/** Fills in what the plan already makes plain, so a missing id or the wrong order is not a reason to refuse it. Adds no words and hides nothing the checks look for. */
function tidyPlan(input, ctx) {
  const { people, places, helps } = ctx.sig, trusted = people.filter(p => p.trusted);
  const items = (Array.isArray(input.items) ? input.items : []).map(i => {
    const item = { ...i }, text = `${i.title}. ${i.detail}`;
    if (!item.personId) { const p = trusted.find(p => mentions(text, p.name)); if (p) item.personId = p.id; }
    if (!item.helpId) {
      const who = trusted.find(p => p.id === item.personId)?.name, where = places.find(p => p.id === item.placeId)?.name;
      const help = helps.find(h => [who, where].some(n => n && mentions(h.title, n)) || (h.kind === 'music' && i.kind === 'music') || (h.kind !== 'person' && h.title && mentions(text, h.title)));
      if (help) item.helpId = help.id;
    }
    return item;
  });
  return { ...input, items: items.sort((a, b) => String(a.time).localeCompare(String(b.time))) };
}

export const SUBMIT_PLAN = {
  description: 'Hand in 2 to 5 independent options in time order. It is checked; fix any errors it returns.',
  parameters: obj({
    title: str('hopeful, under 48 characters'), intro: str('one or two warm sentences, options not orders'), notification: str('lock screen text: no names, no feelings, under 80 characters'),
    items: { type: 'array', items: obj({
      time: str('HH:MM, 24h'), kind: { type: 'string', enum: ['walk', 'sunset', 'meal', 'call', 'rest', 'music'] }, title: str('under 48 characters; walks start before sunset; if it involves someone, "Ask NAME to ..."'), detail: str('under 140 characters, practical'),
      placeId: str('optional'), personId: str('when it involves a trusted person'), helpId: str('the id of the help it comes from') }, ['time', 'kind', 'title', 'detail']) },
    songs: { type: 'array', items: { type: 'string' }, description: 'up to 5 exact titles from pick_songs' },
    note: str('when an item asks someone: the short note that ASKS them, casual, naming day and the same time, like "Hey, are you free for dinner at 7 on Sunday?"'),
  }, ['title', 'intro', 'notification', 'items', 'songs']),
  async run(input, ctx) {
    input = tidyPlan(input, ctx);
    const asks = input.items.find(i => i.personId), problems = [];
    if (asks && input.note) {
      const { out, step } = PLANNING.draft_message.run({ personId: asks.personId, text: input.note }, ctx);
      if (!out.ok) problems.push(...(out.errors ?? [out.error]));
      else if (!ctx.shown.has(step.title)) { ctx.shown.add(step.title); await ctx.step(step); }
    }
    const result = checkPlan(input, { ...ctx, places: ctx.sig.places, people: ctx.sig.people, helps: ctx.sig.helps, id: ctx.newId() });
    // Everything wrong is said at once. Each extra round costs the person seconds.
    if (problems.length || result.errors) return { out: { errors: [...problems, ...(result.errors ?? []).filter(e => !problems.length || !e.startsWith('Write the note'))] } };
    ctx.plan = result.plan;
    return { out: { ok: true }, step: { source: 'thinking', title: 'Checked every detail', detail: result.plan.message ? 'Times fit, and nobody is asked without you' : 'Times fit, and nothing after 11 PM' } };
  },
};

export const FLAG_DANGER = {
  description: 'ONLY if the person\'s own words suggest they may hurt themselves or are in danger from someone. Stops everything and shows them real help.',
  parameters: obj({ quote: str('their exact words') }),
  run({ quote }, ctx) {
    const said = ctx.words().some(t => quote?.length > 3 && P.plain(t).toLowerCase().includes(P.plain(quote).toLowerCase()));
    if (!said) return { out: { error: 'Those words are not in what they wrote. Continue.' } };
    ctx.danger = true;
    return { out: { ok: true } };
  },
};
export { mentions };
