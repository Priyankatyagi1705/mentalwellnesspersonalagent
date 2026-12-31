// "Inside Companion's mind": a page for a laptop beside the phone that shows the agent working, as it happens.
// It is private: the link carries its own key after the #, which never reaches a log. It can look but not change anything.
// It follows whoever used the app last. Events stay in memory only.
import { createHmac } from 'node:crypto';
import { readFileSync } from 'node:fs';
import { hostname } from 'node:os';
import * as P from './patterns.mjs';
import { moments } from './tools.mjs';
import { addDays, clock, local, weekdayName, weekdayOf } from './time.mjs';

const PAGE = readFileSync(new URL('../public/mind.html', import.meta.url));
const HEAD = { 'content-type': 'text/html; charset=utf-8', 'cache-control': 'no-store', 'referrer-policy': 'no-referrer', 'x-content-type-options': 'nosniff',
  'content-security-policy': "default-src 'none'; script-src 'unsafe-inline'; style-src 'unsafe-inline'; font-src https://cdn.jsdelivr.net; img-src data:; connect-src 'self'; frame-ancestors 'none'" };
const MAX = 400, WEEKS = 6;

export const liveKey = appKey => createHmac('sha256', appKey).update('live page').digest('base64url').slice(0, 24);
const preview = (t, n = 46) => t.length <= n ? t : t.slice(0, n).replace(/\s+\S*$/, '') + '…';

/** Six weeks of nights, one row per signal, as numbers only. Counts come from the same code that finds the pattern. */
export function chart(sig, insight, now, tz) {
  const today = local(now, tz).day, days = Array.from({ length: WEEKS * 7 }, (_, i) => addDays(today, i - WEEKS * 7)), from = days.at(-P.LOOKBACK);
  const hard = d => weekdayOf(d) === insight.weekday && d >= from, count = list => { const m = new Map(); for (const x of list) m.set(x.day, (m.get(x.day) ?? 0) + 1); return m; };
  const late = count(P.lateMessages(sig, tz)), wrote = count([...P.entries(sig.journal, tz), ...P.entries(sig.notes, tz)]);
  const slept = new Map(sig.sleep.map(n => [n.day, n.hours])), short = new Set(P.shortNights(sig).nights.map(n => n.day));
  const evenings = count(sig.calendar.map(e => local(e.start, tz)).filter(l => l.hour >= 17 && l.hour < 23));
  const row = (key, label, value, hit) => ({ key, label, values: days.map(value), hits: days.map(d => Boolean(hit(d))), count: days.filter(d => hard(d) && hit(d)).length, of: days.filter(hard).length });
  const rows = [
    sig.messages.length && row('texts', 'Late texts', d => late.get(d) ?? 0, d => late.has(d)),
    sig.sleep.length && row('sleep', 'Hours slept', d => slept.get(d) ?? 0, d => short.has(d)),
    sig.journal.length + sig.notes.length && row('notes', 'Wrote something down', d => wrote.has(d) ? 1 : 0, d => wrote.has(d)),
    sig.calendar.length && row('plans', 'Evenings with nothing planned', d => evenings.has(d) ? 1 : 0, d => !evenings.has(d)),
  ].filter(r => r && r.count);
  const before = days.filter(d => weekdayOf(d) === insight.weekday && d < from);
  return { day: weekdayName(insight.weekday), from: clock(insight.startHour), to: clock(insight.endHour), rows, days: days.map(d => hard(d) ? 2 : weekdayOf(d) === insight.weekday ? 1 : 0), better: before.filter(d => evenings.has(d)).length };
}

const KINDS = [[/^\/v1\/listen/, 'stt', 'Listened'], [/^\/v1\/speak/, 'voice', 'Said it out loud'], [/chat\/completions/, 'think', 'Thought it through'], [/documents\/search/, 'search', 'Looked for moments like it'],
  [/documents\/upsert/, 'index', 'Remembered what was shared'], [/documents\/delete/, 'forget', 'Forgot it for good'], [/files\/content/, 'copy', 'Kept a copy in their own Box']];

export function createLive({ store, now = s => new Date(Date.now() + s.clockOffset) }) {
  let events = [], n = 0, current = null, watched = 0, app = null;
  const boot = Date.now().toString(36);
  const add = (kind, title, detail, via, ms = 0, data = {}) => { events.push({ n: ++n, kind, title, detail: String(detail ?? '').slice(0, 170), via, ms: Math.round(ms), data }); if (events.length > MAX) events.shift(); };
  const follow = s => { if (s.id !== current) { current = s.id; events = []; add('reset', '', '', 'local'); } };
  const stars = s => moments(s.signals, s.timezone).slice(0, 40).map(m => ({ id: m.id, day: weekdayName(weekdayOf(m.day)), text: preview(m.text) }));

  return {
    /** Times every connector call. Passes everything through unchanged. */
    watch(gateway) {
      const call = gateway.call;
      gateway.call = async function (provider, path, init, timeout) {
        const from = performance.now(), known = KINDS.find(([at]) => at.test(path));
        const note = ok => known && add(known[1], ok ? known[2] : `${known[2]}: no answer`, ok ? '' : 'Carried on without it', provider, performance.now() - from, { path: `/v1/gateway/${provider}/…${path.split('?')[0].replace(/namespaces\/[^/]+/, 'namespaces/…')}` });
        try { const res = await call.call(this, provider, path, init, timeout); note(true); return res; } catch (e) { note(false); throw e; }
      };
      return gateway;
    },
    attach(all) { app = all; },
    follow,
    /** Forgetting on the phone forgets here too. */
    forget() { events = []; add('reset', '', '', 'local'); },
    /** Sees each event the phone is sent. */
    saw(s, e) {
      follow(s);
      if (e.type === 'step') add('step', e.step.title, e.step.detail, e.step.source === 'sky' ? 'open-meteo' : 'local');
      else if (e.type === 'heard') void this.heard(s, e.text);
      else if (e.type === 'reply') add('reply', 'Answered', `“${preview(e.text, 120)}”`, 'local');
      else if (e.type === 'safety') add('safety', 'Showed real people to call', 'Stopped everything else', 'local');
      else if (e.type === 'insight') { const x = store.session(s.id); if (x) add('pattern', 'Found the hard hours', e.insight.headline, 'local', 0, { chart: chart(x.signals, e.insight, now(x), x.timezone) }); }
      else if (e.type === 'plan') add('plan', e.plan.title, `${e.plan.items.length} options for ${weekdayName(weekdayOf(e.plan.day))}. Nothing happens without a yes`, 'local');
    },
    /** A new star, and the older ones it is most like. Skipped for dangerous words, and when no one is watching. */
    async heard(s, text) {
      if (app.soundsDangerous(text)) return;
      const id = `said:${n + 1}`; add('note', 'A new star', `“${preview(text)}”`, 'local', 0, { id, day: 'Now', text: preview(text) });
      if (Date.now() - watched > 15_000) return;
      try {
        const { by, found } = await app.recall.search(s.id, moments(s.signals, s.timezone), text, 3);
        add('match', found.length ? `Found ${found.length} like it` : 'Nothing like it yet', found.length ? 'Closest in meaning' : 'It gets its own place in the sky', by, 0, { id, similar: found.map(m => ({ id: m.id, score: Number.isFinite(m.score) ? m.score : null })) });
      } catch { /* the page is only a view, so it never gets in the way */ }
    },
    good(s, total) { follow(s); add('moment', 'Kept a good evening', 'It never goes out', 'local', 0, { count: total }); },
    page: res => res.writeHead(200, HEAD).end(PAGE),
    mind() {
      const s = current && store.session(current), on = p => Boolean(app.gateway.base(p));
      return { sprite: ['deepgram', 'pinecone', 'box', 'openrouter'].some(on) ? hostname() : null, connectors: { deepgram: on('deepgram'), pinecone: on('pinecone'), box: on('box'), openrouter: on('openrouter') }, boot, last: n, name: s?.name ?? '', gold: s?.goodEvenings ?? 0, notes: s ? stars(s) : [] };
    },
    since(from) { watched = Date.now(); return { events: events.filter(e => e.n > from), last: n, boot }; },
  };
}
