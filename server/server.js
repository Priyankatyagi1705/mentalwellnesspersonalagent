// Companion's agent. Node 22, no dependencies. See README.md.
import { randomUUID } from 'node:crypto';
import { existsSync, readFileSync } from 'node:fs';
import { createServer } from 'node:http';
import { hostname } from 'node:os';
import { dirname, join } from 'node:path';
import { fileURLToPath } from 'node:url';
import { findPattern, lateByEvening, localSimilar, mostTypical, needsSupport } from './brain.js';
import { Connectors } from './connectors.js';
import { NAMES, makePlans } from './plan.js';
import { LISTEN, PINECONE_MIN, Pinecone, saveCopy, sniff, transcribe } from './services.js';
import { Store } from './store.js';
import { DAYS, eveningOf, weekday } from './time.js';
import { Trace, preview } from './trace.js';

const ISO = /^\d{4}-\d\d-\d\dT[\d:.]+(Z|[+-]\d\d:?\d\d)$/;
const HERE = dirname(fileURLToPath(import.meta.url));
const AUDIO_MAX = 5 * 1024 * 1024, JSON_MAX = 16 * 1024, CHAT_MAX = 1024 * 1024;
class Oops extends Error { constructor(status, message, code) { super(message); this.status = status; this.code = code; } }

function readBody(req, max) {
  return new Promise((ok, no) => {
    const big = () => new Oops(413, 'That is too big.', 'too_big');
    if (Number(req.headers['content-length']) > max) { req.resume(); return no(big()); }
    const bits = []; let n = 0;
    req.on('data', (b) => { n += b.length; if (n > max) { bits.length = 0; no(big()); } else bits.push(b); });
    req.on('end', () => ok(Buffer.concat(bits))); req.on('error', no); req.on('aborted', () => no(new Oops(400, 'The upload stopped early.')));
  });
}
async function readJson(req, max = JSON_MAX) {
  const raw = await readBody(req, max);
  if (!raw.length) return {};
  let j; try { j = JSON.parse(raw); } catch { throw new Oops(400, 'That is not valid JSON.', 'bad_json'); }
  if (!j || typeof j !== 'object' || Array.isArray(j)) throw new Oops(400, 'Send a JSON object.', 'bad_json');
  return j;
}
function words(x, max, name = 'text') {
  if (typeof x !== 'string' || !x.trim()) throw new Oops(400, `"${name}" is missing.`, 'bad_input');
  const t = x.replace(/[\u0000-\u001f\u007f]+/g, ' ').trim();
  if (t.length > max) throw new Oops(400, `"${name}" is too long.`, 'bad_input');
  return t;
}

export async function makeServer({ dataDir = process.env.DATA_DIR || join(HERE, 'data'), now = () => new Date(), log = console.log, limits = {}, connectors } = {}) {
  const store = new Store(join(dataDir, 'state.json'), now), trace = new Trace();
  let pine, typical = {};
  const con = connectors ?? new Connectors({ trace, log, onChange: (names) => {
    trace.add('connect', names.length ? 'Woke up' : 'Woke up on its own', names.length ? `Can reach ${names.map((n) => ({ deepgram: 'Deepgram', pinecone: 'Pinecone', claude: 'Claude', box: 'Box', google: 'Google' })[n]).join(', ')}` : 'No connectors yet, so matching runs here', 'local');
    if (names.includes('pinecone')) void pine.warm(() => store.state.notes); else pine.ready = false;
  } });
  pine = new Pinecone(con, trace);
  const plans = makePlans({ store, con, trace, now });
  await con.start();

  const page = readFileSync(join(HERE, 'public/index.html'));
  const sprite = () => (con.onSprite || existsSync('/.sprite') || existsSync('/.fly/AGENTS.md') ? process.env.SPRITE_NAME || hostname() : null);
  const health = () => ({ ok: true, sprite: sprite(), connectors: Object.fromEntries(['deepgram', 'pinecone', 'claude', 'box', 'google'].map((k) => [k, con.has(k)])) });

  /* Limits: per address, plus a daily cap on paid calls because the URL is public. */
  const L = { read: 1200, write: 60, daily: 500, ...limits }, hits = new Map(); let paid = { day: '', n: 0 };
  const sweep = setInterval(() => hits.clear(), 60000); sweep.unref();
  function limit(req) {
    const who = req.headers['fly-client-ip'] || req.socket.remoteAddress, kind = req.method === 'GET' ? 'read' : 'write', key = kind + who, n = (hits.get(key) ?? 0) + 1;
    hits.set(key, n);
    if (n > L[kind]) throw new Oops(429, 'Too many requests. Try again in a minute.', 'slow_down');
  }
  function spend() {
    const day = new Date().toISOString().slice(0, 10);
    if (paid.day !== day) paid = { day, n: 0 };
    return ++paid.n <= L.daily;
  }

  /** The words in a request, typed or spoken. */
  async function hear(req, max) {
    const type = (req.headers['content-type'] ?? '').split(';')[0].trim().toLowerCase();
    if (type === 'application/json') return { text: words((await readJson(req)).text, max), stt: 'typed' };
    if (!/^(audio\/[\w.+-]+|video\/(mp4|webm|quicktime)|application\/octet-stream)$/.test(type)) throw new Oops(415, 'Send audio or JSON.', 'bad_type');
    const audio = await readBody(req, AUDIO_MAX);
    if (!audio.length) throw new Oops(400, 'The recording is empty.', 'empty');
    const real = sniff(audio);
    if (!real) throw new Oops(415, 'Use m4a, caf, webm, ogg or wav.', 'bad_type');
    if (!con.has('deepgram')) throw new Oops(503, 'Voice is not connected yet. You can type it.', 'no_voice');
    if (!spend()) throw new Oops(429, 'That is all for today.', 'daily_limit');
    const t = performance.now();
    let heard;
    try { heard = await transcribe(con, audio, real); } catch (e) {
      log(`deepgram: ${e.message}`);
      trace.add('stt', 'Could not hear that', e.status ? e.message : 'Deepgram did not answer', 'local', performance.now() - t);
      throw new Oops(502, 'I could not hear that. Try again, or type it.', 'no_voice');
    }
    if (!heard.text) throw new Oops(422, 'I did not catch any words.', 'no_words');
    trace.add('stt', 'Listened', `${heard.seconds ? heard.seconds.toFixed(1) + ' seconds of voice' : 'A voice note'}, ${heard.text.split(/\s+/).length} words`, 'deepgram', performance.now() - t, { path: con.path('deepgram', LISTEN) });
    return { text: heard.text.slice(0, max), stt: 'deepgram' };
  }
  const quiet = (text, at, stt) => {
    trace.add('safety', 'Showed real people to call', 'These words were not kept', 'local');
    return { id: 'private', text, at, similar: [], via: { stt, match: 'local' }, support: true };
  };

  async function match(note) {
    const others = store.state.notes, t0 = performance.now();
    if (con.has('pinecone') && pine.ready && spend()) try {
      const [v] = await pine.embed([note.text]);
      trace.add('embed', 'Turned words into meaning', '1,024 numbers for one note', 'pinecone', performance.now() - t0, { path: con.path('pinecone', '/embed') });
      const t = performance.now(), byId = new Map(others.map((n) => [n.id, n])), found = await pine.query(v);
      const similar = found.filter((m) => byId.has(m.id) && m.score >= PINECONE_MIN).slice(0, 3).map((m) => ({ note: byId.get(m.id), score: m.score }));
      const ms = performance.now() - t;
      await pine.upsert([{ id: note.id, values: v, metadata: { sample: false } }]);
      return { similar, via: 'pinecone', ms, path: con.path('pinecone', `/indexes/${pine.index}/query`) };
    } catch (e) { log(`pinecone: ${e.message}`); trace.add('match', 'Pinecone did not answer', 'Matching here instead', 'local', performance.now() - t0); }
    const t = performance.now();
    return { similar: localSimilar(note.text, others), via: 'local', ms: performance.now() - t };
  }

  const routes = {
    'GET /health': () => health(),
    async 'POST /note'(req, url) {
      const given = url.searchParams.get('at'), when = given === null ? now() : new Date(given);
      if (given !== null && (!ISO.test(given) || Number.isNaN(+when) || Math.abs(when - now()) > 400 * 864e5)) throw new Oops(400, '"at" must be a recent ISO time.', 'bad_input');
      const { text, stt } = await hear(req, 1000), at = when.toISOString();
      if (needsSupport(text)) return quiet(text, at, stt);
      const note = { id: randomUUID().slice(0, 12), at, text };
      trace.add('note', 'A new star', `“${preview(text)}”`, 'local', 0, { id: note.id, at, day: DAYS[weekday(eveningOf(at))], text: preview(text) });
      const m = await match(note);
      store.state.notes.push(note);
      const own = store.state.notes.filter((n) => !n.sample);
      if (own.length > 200) store.state.notes.splice(store.state.notes.indexOf(own[0]), 1);
      store.save();
      const similar = m.similar.map(({ note: n, score }) => ({ id: n.id, at: n.at, text: n.text, score: Math.round(score * 1000) / 1000 }));
      trace.add('match', similar.length ? `Found ${similar.length} like it` : 'Nothing like it yet', similar.length ? similar.map((s) => `${DAYS[weekday(eveningOf(s.at))]} ${s.score.toFixed(2)}`).join(', ') : 'It gets its own place in the sky', m.via, m.ms, { id: note.id, similar: similar.map(({ id, score }) => ({ id, score })), path: m.path });
      return { id: note.id, text, at, similar, via: { stt, match: m.via }, support: false };
    },
    async 'GET /pattern'() {
      const t = performance.now(), { pattern, topic, chart } = findPattern(store.state), ms = performance.now() - t;
      let quote = mostTypical(topic);
      const key = topic.map((n) => n.id).join();
      if (topic.length > 1 && topic.length <= 8 && con.has('pinecone') && pine.ready) {
        if (typical.key === key) quote = topic.find((n) => n.id === typical.id) ?? quote;
        else if (spend()) try {
          const t1 = performance.now(), scores = await pine.among(topic.map((n) => n.id));
          quote = mostTypical(topic, (a, b) => scores.get(a.id)?.get(b.id) ?? 0); typical = { key, id: quote.id };
          trace.add('quote', 'Chose the note that says it best', `Closest in meaning to the other ${topic.length - 1}`, 'pinecone', performance.now() - t1, { path: con.path('pinecone', `/indexes/${pine.index}/query`) });
        } catch (e) { log(`pinecone: ${e.message}`); }
      }
      trace.add('pattern', `Lined up ${pattern.nights.length} nights`, `${pattern.day}: ${pattern.reasons.map((r) => `${r.count} of ${r.of}`).join(', ')}`, 'local', ms, { chart });
      return { ...pattern, quote: quote && { text: quote.text, at: quote.at } };
    },
    /* One shared chat. The phone reads it and sends times only, so there are no words here to lose. */
    async 'POST /chat'(req) {
      const b = await readJson(req, CHAT_MAX), name = words(b.name, 60, 'name');
      if (!Array.isArray(b.times) || b.times.length > 20000) throw new Oops(400, '"times" must be a list of at most 20,000.', 'bad_input');
      const extra = Object.keys(b).filter((k) => k !== 'name' && k !== 'times');
      if (extra.length) throw new Oops(400, 'Send only a name and times. Keep the words on the phone.', 'bad_input');
      const times = b.times.map((x) => {
        const d = typeof x === 'string' && ISO.test(x) ? new Date(x) : null;
        if (!d || Number.isNaN(+d)) throw new Oops(400, 'Every time must be an ISO date and time.', 'bad_input');
        return d.toISOString();
      }).sort();
      const { nights } = store.state, late = lateByEvening(times), on = nights.filter((n) => late.has(n.date));
      store.state.chat = { name, times: times.filter((x) => eveningOf(x) >= nights[0].date) }; store.save(); // older ones are not needed
      const sundays = on.filter((n) => weekday(n.date) === 0).length;
      trace.add('chat', 'Read the times of one chat', `${times.length.toLocaleString('en-US')} times, no words. Late on ${on.length} nights, ${sundays} of them Sundays`, 'local', 0);
      return { ok: true, lateNights: on.length, sundays };
    },
    async 'POST /pattern/feedback'(req) {
      const { right } = await readJson(req);
      if (typeof right !== 'boolean') throw new Oops(400, '"right" must be true or false.', 'bad_input');
      store.state.feedback = [...store.state.feedback, { right, at: now().toISOString() }].slice(-100); store.save();
      trace.add('feedback', right ? 'Ria said yes, that’s right' : 'Ria said not quite', right ? 'Planning around it' : 'Holding off', 'local');
      return { ok: true };
    },
    async 'POST /plan'(req) { await readJson(req); return { id: plans.create().id }; },
    /* Ria sends the real message from her own phone. This only plays the sample answer. */
    async 'POST /message'(req) {
      const b = await readJson(req); words(b.to, 80, 'to'); words(b.text, 500);
      trace.add('message', 'Nothing was sent from here', 'Ria sends it from her own phone', 'sample');
      return { sent: false, via: 'sample', reply: 'YES. I’ll bring dessert. See you at 7!' };
    },
    async 'POST /checkin'(req) {
      const b = await readJson(req), s = store.state;
      if (!['better', 'same', 'worse'].includes(b.answer)) throw new Oops(400, '"answer" must be better, same or worse.', 'bad_input');
      if (!Array.isArray(b.picked) || b.picked.length > 6 || !b.picked.every((p) => typeof p === 'string' && p.length <= 80)) throw new Oops(400, '"picked" must be a short list.', 'bad_input');
      const picked = [...new Set(b.picked.map((p) => (Object.hasOwn(NAMES, p) ? p : 'own')))], better = b.answer === 'better';
      const learned = picked.map((id) => {
        const t = (s.tries[id] ??= { tried: 0, helped: 0 });
        t.tried++; if (better) t.helped++;
        s.weights[id] = Math.min(2, Math.max(0.1, s.weights[id] + { better: 0.2, same: 0, worse: -0.2 }[b.answer]));
        const count = t.tried > 1 ? `Helped ${t.helped} of ${t.tried} times.` : better ? 'Helped.' : b.answer === 'same' ? 'About the same.' : 'Not this time.';
        const helped = t.helped / t.tried >= 0.5;
        return { label: NAMES[id], verdict: `${count} ${better ? (id === 'space' ? 'I’ll offer it again.' : 'Start here.') : helped ? 'Worth another go.' : 'I’ll offer it less.'}`, helped };
      });
      const home = s.tries.home;
      if (home && learned.length < 3) learned.push({ label: 'Staying in with music', verdict: `Helped ${home.helped} of ${home.tried} times. Skip it.`, helped: false });
      store.save();
      const top = s.weights.sunset >= s.weights.maya ? 'sunset' : 'maya';
      trace.add('learn', 'Learned from tonight', learned.map((l) => `${l.label}: ${l.helped ? 'keep' : 'less'}`).join(', '), 'local');
      return { learned, next: `${NAMES[top]} goes first next Sunday` };
    },
    /* "Keep a copy": what was learned, as a plain text file in her own Box. Built from stored facts, never from raw notes or chats. */
    async 'POST /copy'(req) {
      await readJson(req);
      if (!con.has('box')) throw new Oops(503, 'Box is not connected yet.', 'no_box');
      if (!spend()) throw new Oops(429, 'That is all for today.', 'daily_limit');
      const s = store.state, day = now().toISOString(), t = performance.now();
      const helped = Object.entries(s.tries).map(([id, x]) => `- ${NAMES[id] ?? 'Staying in with music'}: helped ${x.helped} of ${x.tried} times`);
      const text = ['Your week with Companion', day.slice(0, 10), '', 'What helped', ...(helped.length ? helped : ['- Nothing tried yet']), '', `Good evenings kept: ${s.moments.length}`, '', 'History before today is sample data.', ''].join('\n');
      const name = `Companion week ${day.slice(0, 19).replace(/[T:]/g, '-')}.txt`;
      let saved;
      try { saved = await saveCopy(con, name, text); } catch (e) {
        log(`box: ${e.message}`); trace.add('copy', 'Box did not take the copy', e.message, 'local', performance.now() - t);
        throw new Oops(502, 'Box did not take it. Try again.', 'no_box');
      }
      trace.add('copy', 'Kept a copy in her own Box', name, 'box', performance.now() - t, { path: con.path('box', saved.path) });
      return { saved: true, via: 'box', name, id: saved.id };
    },
    async 'POST /moment'(req) {
      const { text, stt } = await hear(req, 200), at = now().toISOString();
      if (needsSupport(text)) { const q = quiet(text, at, stt); return { id: q.id, text, at, support: true }; }
      const m = { id: randomUUID().slice(0, 12), text, at };
      store.state.moments.push(m); store.save();
      trace.add('moment', 'Kept a good one', `“${preview(text)}”`, 'local', 0, { id: m.id, count: store.state.moments.length });
      return m;
    },
    'GET /moments': () => ({ moments: store.state.moments.map(({ id, text, at, sample }) => ({ id, text, at, ...(sample && { sample }) })) }),
    'GET /trace'(_, url) {
      const n = Number(url.searchParams.get('since') ?? 0);
      if (!Number.isInteger(n) || n < 0) throw new Oops(400, '"since" must be a number.', 'bad_input');
      return trace.since(n);
    },
    /* The sky as it stands, for the judges' page: short previews only. */
    'GET /mind': () => ({ ...health(), boot: trace.boot, last: trace.n, gold: store.state.moments.length, notes: store.state.notes.map((n) => ({ id: n.id, day: DAYS[weekday(eveningOf(n.at))], text: preview(n.text), sample: Boolean(n.sample) })) }),
    async 'POST /reset'(req) {
      await readJson(req);
      const mine = store.state.notes.filter((n) => !n.sample).map((n) => n.id);
      store.reset(); plans.clear(); trace.clear();
      pine.forget(mine).catch((e) => log(`pinecone: ${e.message}`));
      trace.add('reset', 'A clear sky', 'Back to the sample history', 'local');
      return { ok: true };
    },
  };

  const server = createServer(async (req, res) => {
    const head = { 'Access-Control-Allow-Origin': '*', 'X-Content-Type-Options': 'nosniff', 'Referrer-Policy': 'no-referrer' };
    const send = (code, body) => { res.writeHead(code, { ...head, 'Content-Type': 'application/json; charset=utf-8', 'Cache-Control': 'no-store', ...(code === 413 && { Connection: 'close' }) }); res.end(JSON.stringify(body)); };
    try {
      if (req.method === 'OPTIONS') { res.writeHead(204, { ...head, 'Access-Control-Allow-Methods': 'GET, POST, OPTIONS', 'Access-Control-Allow-Headers': 'Content-Type', 'Access-Control-Max-Age': '86400' }); return res.end(); }
      limit(req);
      const url = new URL(req.url, 'http://x'), path = url.pathname.replace(/(.)\/$/, '$1');
      if (req.method === 'GET' && path === '/') {
        res.writeHead(200, { ...head, 'Content-Type': 'text/html; charset=utf-8', 'Cache-Control': 'no-cache', 'Content-Security-Policy': "default-src 'none'; script-src 'unsafe-inline'; style-src 'unsafe-inline' https://cdn.jsdelivr.net; font-src https://cdn.jsdelivr.net; img-src data:; connect-src 'self'; frame-ancestors 'self'" });
        return res.end(page);
      }
      store.fresh();
      const plan = req.method === 'GET' && /^\/plan\/([\w-]{1,40})$/.exec(path);
      if (plan) { const p = plans.get(plan[1]); if (!p) throw new Oops(404, 'No plan with that id.', 'not_found'); return send(200, p); }
      const go = Object.hasOwn(routes, `${req.method} ${path}`) && routes[`${req.method} ${path}`];
      if (!go) throw new Oops(404, 'Nothing here.', 'not_found');
      send(200, await go(req, url));
    } catch (e) {
      if (res.headersSent) return res.end();
      if (!(e instanceof Oops)) log(`error on ${req.method} ${req.url.split('?')[0]}: ${e.message}`);
      send(e instanceof Oops ? e.status : 500, { error: e instanceof Oops ? e.message : 'Something went wrong.', code: e.code && e instanceof Oops ? e.code : 'error' });
    }
  });
  server.requestTimeout = 30000;
  server.on('close', () => { con.stop(); clearInterval(sweep); });
  return Object.assign(server, { store, trace, con, pine });
}

if (process.argv[1] === fileURLToPath(import.meta.url)) {
  const port = Number(process.env.PORT) || 8080, server = await makeServer();
  server.listen(port, '0.0.0.0', () => console.log(`Companion is listening on ${port}`));
  for (const s of ['SIGTERM', 'SIGINT']) process.on(s, () => { server.close(() => process.exit(0)); server.closeAllConnections(); });
}
