// The one service on this Sprite: HTTP in, JSON or a stream of events out.
import { createServer } from 'node:http';
import { createHash, randomBytes, timingSafeEqual } from 'node:crypto';
import { existsSync, readFileSync, writeFileSync } from 'node:fs';
import { hostname } from 'node:os';
import { join } from 'node:path';
import { createApp } from './app.mjs';
import { DATA_DIR, SOURCES, emptySignals, newId } from './store.mjs';
import { sessionNow } from './companion.mjs';
import { moments } from './tools.mjs';
import { rememberSignals, rememberChoice, rememberCheckin, rememberReply, forget } from './learn.mjs';
import { liveKey } from './live.mjs';
import { keepsake } from './keepsake.mjs';
import { soundsDangerous, SAFETY_TEXT } from './safety.mjs';
import { skyStatus, getSky } from './partners/sky.mjs';
import { clock, iso, local, toHours, hhmm, validZone, weekdayName, weekdayOf } from './time.mjs';

const JSON_LIMIT = 1_000_000, AUDIO_LIMIT = 8_000_000;
class Problem extends Error { constructor(status, message) { super(message); this.status = status; } }
const need = (ok, message, status = 400) => { if (!ok) throw new Problem(status, message); };
const text = (v, max, name, required = true) => { need(v == null ? !required : typeof v === 'string' && v.length <= max && (!required || v.trim()), `${name} is missing or too long`); return v ?? ''; };

/** Made once, on the Sprite, readable only by it. */
export function appKey(dir = DATA_DIR) {
  const file = join(dir, 'app-key');
  if (!existsSync(file)) writeFileSync(file, randomBytes(32).toString('base64url'), { mode: 0o600, flag: 'wx' });
  return readFileSync(file, 'utf8').trim();
}
const digest = s => createHash('sha256').update(String(s)).digest();
export const sameKey = (a, b) => timingSafeEqual(digest(a), digest(b));

function limiter(max, perMs) {
  const seen = new Map();
  return key => {
    const now = Date.now(), slot = seen.get(key);
    if (seen.size > 5000) seen.clear();
    if (!slot || now - slot.from > perMs) { seen.set(key, { from: now, n: 1 }); return true; }
    return ++slot.n <= max;
  };
}

const TIMED = { messages: ['at'], journal: ['at'], notes: ['at'], calendar: ['start', 'end'] }, LIMITS = { messages: 4000, sleep: 800, calendar: 2000 };
/** Keeps only known fields of known shapes, so nothing odd reaches the tools or the model. */
export function cleanSignals(input) {
  need(input && typeof input === 'object', 'signals are missing');
  const out = emptySignals();
  for (const key of SOURCES) {
    const list = input[key] ?? [];
    need(Array.isArray(list) && list.length <= (LIMITS[key] ?? 500), `${key} is not a list or is too long`);
    out[key] = list.map(row => {
      need(row && typeof row === 'object' && !Array.isArray(row), `${key} has a bad row`);
      const clean = {};
      for (const [k, v] of Object.entries(row).slice(0, 12)) {
        need(['string', 'number', 'boolean'].includes(typeof v) || v === null || (k === 'songs' && Array.isArray(v) && v.length <= 300 && v.every(s => typeof s === 'string' && s.length <= 200)), `${key}.${k} has a bad value`);
        need(typeof v !== 'string' || v.length <= 4000, `${key}.${k} is too long`);
        clean[k] = v;
      }
      for (const k of TIMED[key] ?? []) need(!Number.isNaN(Date.parse(clean[k])), `${key}.${k} is not a date`);
      for (const k of { messages: ['id', 'chat', 'text'], journal: ['id', 'text'], notes: ['id', 'text'], calendar: ['id', 'title'], playlists: ['id', 'name'], places: ['id', 'name'], people: ['id', 'name', 'relation'], helps: ['id', 'title', 'detail', 'kind'] }[key] ?? []) need(typeof clean[k] === 'string', `${key}.${k} is missing`);
      if (key === 'sleep') need(/^\d{4}-\d\d-\d\d$/.test(clean.day) && clean.hours >= 0 && clean.hours <= 24, 'sleep needs day and hours');
      if (key === 'places') need(['driveMinutes', 'walkMinutes'].every(k => clean[k] >= 0), 'places need travel times');
      if (key === 'playlists') clean.songs ??= [];
      return clean;
    });
  }
  return out;
}

export function createHandler(app, { key, perMinute = 90 } = {}) {
  const { store, gateway, model, voice, recall, keepsakes, identity, companion, live } = app, viewKey = liveKey(key);
  const calls = limiter(perMinute, 60_000), agentRuns = limiter(20, 60_000), badKeys = limiter(20, 60_000), looks = limiter(1200, 60_000), busy = new Set();
  const pathIsLive = url => url.pathname.startsWith('/live');
  let probedAt = 0;

  /** A connector counts as live only after a real call worked, so newly added ones get one small call. */
  function probe() {
    if (Date.now() - probedAt < 60_000) return;
    probedAt = Date.now();
    if (skyStatus() !== 'live') getSky({ lat: 0, lon: 0, day: new Date().toISOString().slice(0, 10), tz: 'UTC' });
    if (gateway.base('deepgram') && !gateway.proven('deepgram')) voice.say('Hello.', 'probe').catch(() => {});
    if (gateway.base('box') && !gateway.proven('box')) gateway.call('box', '/2.0/users/me').catch(() => {});
    if (gateway.base('pinecone') && !gateway.proven('pinecone')) for (const id of store.sessionIds().slice(-3)) { const s = store.session(id); recall.save(id, moments(s.signals, s.timezone)).catch(() => {}); }
  }

  async function mySession(req, id) {
    const s = typeof id === 'string' ? store.session(id) : null;
    need(s, 'No such session', 404);
    if (s.userId) need(await identity.user(bearer(req)) === s.userId, 'Sign in again', 401);
    return s;
  }
  const bearer = req => /^Bearer (.+)$/.exec(req.headers.authorization ?? '')?.[1];
  const planOf = (s, id) => { const p = typeof id === 'string' && store.plan(s.id, id); need(p, 'No such plan', 404); return p; };

  /** Runs work that sends events, one line each, flushed as they happen. One at a time per person. */
  async function stream(req, res, s, work) {
    need(!busy.has(s.id), 'Still working on the last request', 409);
    need(agentRuns('all'), 'Too many requests, try again in a minute', 429);
    busy.add(s.id);
    const gone = new AbortController();
    res.on('close', () => { if (!res.writableFinished) gone.abort(); });
    res.writeHead(200, { 'content-type': 'application/x-ndjson', 'cache-control': 'no-store', 'x-accel-buffering': 'no' });
    const send = event => { live.saw(s, event); if (!res.destroyed) res.write(JSON.stringify(event) + '\n'); };
    try { await work(send, gone.signal); }
    catch (e) { console.error('stream failed:', e.name); send({ type: 'error', message: 'Something went wrong on my side. Try once more?' }); }
    finally { busy.delete(s.id); send({ type: 'done' }); res.end(); }
  }

  const LIVE = ['GET /live', 'GET /live/mind', 'GET /live/trace'];
  const routes = {
    'GET /live': () => {},
    'GET /live/mind': () => live.mind(),
    'GET /live/trace': ({ url }) => live.since(Number(url.searchParams.get('since')) || 0),
    'GET /healthz': async () => {
      await gateway.refresh(); probe();
      return { ok: true, sprite: hostname(), model: model.name(), connector: gateway.base('openrouter') ? 'openrouter' : 'none',
        partners: { deepgram: voice.status(), pinecone: recall.status(), box: keepsakes.status(), workos: identity.status(), openrouter: model.status(), sky: skyStatus() } };
    },
    'POST /v1/session': async ({ req, body }) => {
      need(validZone(body.timezone), 'timezone is not valid');
      need([body.lat, body.lon].every(n => n == null || Number.isFinite(n)) && Math.abs(body.lat ?? 0) <= 90 && Math.abs(body.lon ?? 0) <= 180, 'location is not valid');
      const now = body.now ? Date.parse(body.now) : Date.now();
      need(!Number.isNaN(now), 'now is not a date');
      const token = bearer(req), userId = identity.enabled && token ? await identity.user(token) : null;
      need(!identity.enabled || !token || userId, 'Sign in again', 401);
      const s = { id: newId(), name: text(body.name, 60, 'name', false), topic: text(body.topic, 300, 'topic', false), timezone: body.timezone, lat: body.lat ?? null, lon: body.lon ?? null,
        clockOffset: now - Date.now(), userId, signals: emptySignals(), insight: null, asks: {}, choices: [] };
      store.saveSession(s);
      return { sessionId: s.id };
    },
    'POST /v1/signals': async ({ s, body }) => {
      const signals = cleanSignals(body.signals);
      const saved = store.updateSession(s.id, x => { x.signals = signals; });
      rememberSignals(store, saved);
      recall.save(s.id, moments(signals, s.timezone)).catch(() => {});
      return { counts: Object.fromEntries(SOURCES.map(k => [k, signals[k].length])) };
    },
    'POST /v1/understand': ({ s, req, res }) => stream(req, res, s, (send, signal) => companion.understand(s.id, send, { signal })),
    'POST /v1/insight/feedback': ({ s, body, req, res }) => {
      need(['right', 'notQuite'].includes(body.verdict), 'verdict must be right or notQuite');
      need(s.insight && s.insight.id === body.insightId, 'That insight is no longer here', 404);
      const said = text(body.text, 2000, 'text', false).trim();
      return stream(req, res, s, (send, signal) => companion.feedback(s.id, { verdict: body.verdict, text: said }, send, signal));
    },
    'POST /v1/plan': ({ s, body, req, res }) => {
      if (body.now) { need(!Number.isNaN(Date.parse(body.now)), 'now is not a date'); store.updateSession(s.id, x => { x.clockOffset = Date.parse(body.now) - Date.now(); }); }
      return stream(req, res, s, (send, signal) => companion.plan(s.id, send, { signal }));
    },
    'GET /v1/plan/latest': ({ s }) => {
      const p = store.latestPlan(s.id);
      return p ? { plan: p.plan, preparedBy: p.preparedBy, preparedAt: iso(p.preparedAt, s.timezone) } : { plan: null };
    },
    'POST /v1/plan/choose': ({ s, body }) => {
      const plan = planOf(s, body.planId), picked = body.picked ?? [], space = body.space === true;
      need(Array.isArray(picked) && picked.every(id => plan.items.some(i => i.id === id)), 'picked must be items of this plan');
      const saved = store.updateSession(s.id, x => { x.choices = [...x.choices.filter(c => c.planId !== plan.id), { planId: plan.id, day: plan.day, picked, space }].slice(-20); if (space) x.quietDay = plan.day; });
      rememberChoice(store, saved, plan, picked, space);
      return { ok: true };
    },
    'POST /v1/plan/message': ({ s, body }) => {
      need(body.approved === true, 'Nothing is sent without a yes');
      const plan = planOf(s, body.planId), note = text(body.text, 500, 'text');
      const person = s.signals.people.find(p => p.trusted && p.name === plan.message?.to);
      need(person, 'This plan has no one to ask');
      const item = plan.items.find(i => i.person === person.id), done = s.asks[person.id];
      if (done?.planId === plan.id) return done.result;   // tapping Send twice sends once
      // There is no real contact in this demo, so the answer is made up here and always labelled that way.
      const time = item ? clock(toHours(hhmm(item.at, s.timezone))).replace(/ [AP]M/, '') : 'then', day = weekdayName(weekdayOf(plan.day));
      const result = { status: 'sent', reply: `Yes! ${time} on ${day} works. So good to hear from you.`, simulated: true };
      if (item) { item.status = 'confirmed'; item.title = item.title.replace(/^Ask (\S+) to (.+)$/i, (_, who, what) => `${/\b(dinner|lunch|brunch|breakfast|coffee|walk|call)\b/i.exec(what)?.[0] ?? what} with ${who}`.replace(/^./, c => c.toUpperCase())); item.detail = item.detail.replace(/ ?Not asked yet\.$/, '').concat(` ${person.name} said yes.`).trim(); }
      plan.message.text = note;
      store.savePlan(s.id, plan, 'app');
      const saved = store.updateSession(s.id, x => { x.asks[person.id] = { status: 'confirmed', time: item && hhmm(item.at, s.timezone), planId: plan.id, result }; });
      rememberReply(store, saved, person, 'confirmed');
      return result;
    },
    'POST /v1/checkin': ({ s, body }) => {
      const plan = planOf(s, body.planId), note = text(body.note, 1000, 'note', false).trim();
      need(['better', 'same', 'harder'].includes(body.feeling), 'feeling must be better, same or harder');
      if (note && soundsDangerous(note)) return { learned: [], safety: SAFETY_TEXT };
      const learned = rememberCheckin(store, s, plan, body.feeling, note);
      if (body.feeling !== 'better') return { learned };
      const { goodEvenings } = store.updateSession(s.id, x => { x.goodDays = [...new Set([...(x.goodDays ?? []), plan.day])]; x.goodEvenings = x.goodDays.length; });
      live.good(s, goodEvenings);
      return { learned, goodEvenings };
    },
    'GET /v1/memory': ({ s }) => ({ memories: store.memories(s.id) }),
    'DELETE /v1/memory/:id': async ({ s, id }) => {
      const { found, vectors } = forget(store, s, id);
      need(found, 'No such memory', 404);
      live.forget();
      if (vectors.length) await recall.forget(s.id, vectors);
      return { ok: true };
    },
    'DELETE /v1/session/:id': async ({ s }) => {
      const boxCopies = (s.keepsakes ?? []).length;
      store.deleteSession(s.id); voice.forget(s.id); live.forget();
      await recall.forget(s.id);
      // The Box connector cannot delete. Those files are the person's own, so say so rather than pretend.
      return { ok: true, ...(boxCopies ? { boxCopies, note: 'Copies you saved are still in your Box. Delete them there.' } : {}) };
    },
    'POST /v1/talk': async ({ s, body, audio, type, url, req, res }) => {
      let said = body?.text;
      const about = { context: (url.searchParams.get('context') ?? 'home').slice(0, 20), itemId: url.searchParams.get('itemId')?.slice(0, 60) };
      if (!audio) text(said, 2000, 'text');
      return stream(req, res, s, async (send, signal) => {
        if (audio) {
          await gateway.refresh();
          if (!gateway.base('deepgram')) return send({ type: 'error', message: "I can't listen yet. You can type it instead." });
          const started = Date.now(), trace = ok => store.trace({ tool: 'listen', partner: 'deepgram', status: ok ? 'live' : 'local', ms: Date.now() - started, ok });
          try { said = await voice.hear(audio, type); trace(true); } catch { trace(false); return send({ type: 'error', message: "I couldn't hear that. Try again, or type it." }); }
          finally { audio = null; }
          if (!said) return send({ type: 'error', message: "I didn't catch any words. Hold to talk, then let go." });
        }
        await companion.talk(s.id, said.slice(0, 2000), about, send, signal);
      });
    },
    'GET /v1/audio/:id': ({ id, res }) => {
      const clip = voice.clip(id);
      need(clip, 'That clip is gone', 404);
      res.writeHead(200, { 'content-type': 'audio/mpeg', 'content-length': clip.length, 'cache-control': 'no-store' }).end(clip);
    },
    'GET /v1/trace': () => ({ events: store.traces() }),
    'POST /v1/keepsake': async ({ s, body }) => {
      const plan = planOf(s, body.planId), note = keepsake({ s, plan, memories: store.memories(s.id), today: local(sessionNow(s), s.timezone).day });
      const started = Date.now(), saved = await keepsakes.save(note.file, note.markdown);
      store.trace({ tool: 'keepsake', partner: 'box', status: saved ? 'live' : 'local', ms: Date.now() - started });
      if (saved) store.updateSession(s.id, x => { x.keepsakes = [...(x.keepsakes ?? []), saved.id]; });
      return { title: note.title, markdown: note.markdown, savedTo: saved ? 'box' : 'local', ...(saved ? { url: saved.url } : {}) };
    },
  };

  /** 'DELETE /v1/memory/helps%3Ax' -> ['DELETE /v1/memory/:id', 'helps:x'] */
  function match(method, path) {
    if (routes[`${method} ${path}`]) return [`${method} ${path}`];
    const cutAt = path.lastIndexOf('/'), name = `${method} ${path.slice(0, cutAt)}/:id`;
    if (!routes[name]) return [];
    try { return [name, decodeURIComponent(path.slice(cutAt + 1))]; } catch { return []; }
  }
  async function read(req, limit) {
    need(!(Number(req.headers['content-length']) > limit), 'Too large', 413);
    const parts = []; let size = 0;
    for await (const part of req) { size += part.length; need(size <= limit, 'Too large', 413); parts.push(part); }
    return Buffer.concat(parts);
  }

  return async (req, res) => {
    const started = Date.now(), url = new URL(req.url, 'http://companion'), [route, id] = match(req.method, url.pathname);
    const from = req.headers['fly-client-ip'] ?? req.socket.remoteAddress;
    try {
      need(pathIsLive(url) ? looks(from) : calls(from), 'Too many requests, try again in a minute', 429);
      need(route, 'Not found', 404);
      const ctx = { req, res, url, id };
      if (LIVE.includes(route)) {
        if (route === 'GET /live') return live.page(res);
        if (!sameKey(req.headers['x-live-key'] ?? '', viewKey)) { need(badKeys(from), 'Too many tries', 429); throw new Problem(401, 'This link is not complete'); }
      }
      if (route !== 'GET /healthz' && !LIVE.includes(route)) {
        if (!sameKey(req.headers['x-companion-key'] ?? '', key)) { need(badKeys(from), 'Too many tries', 429); throw new Problem(401, 'Wrong or missing key'); }
        if (req.method === 'POST') {
          const type = (req.headers['content-type'] ?? '').split(';')[0], isAudio = route === 'POST /v1/talk' && type !== 'application/json';
          const raw = await read(req, isAudio ? AUDIO_LIMIT : JSON_LIMIT);
          if (isAudio) { need(/^audio\/[\w.+-]+$/.test(type) && raw.length, 'Send audio or JSON', 415); Object.assign(ctx, { audio: raw, type }); }
          else { try { ctx.body = JSON.parse(raw); } catch { need(false, 'Body must be JSON'); } need(ctx.body && typeof ctx.body === 'object', 'Body must be a JSON object'); }
        }
        if (!['POST /v1/session', 'GET /v1/audio/:id', 'GET /v1/trace'].includes(route))
          ctx.s = await mySession(req, route === 'DELETE /v1/session/:id' ? id : url.searchParams.get('sessionId') ?? ctx.body?.sessionId);
      }
      const out = await routes[route](ctx);
      if (!res.headersSent) res.writeHead(200, { 'content-type': 'application/json', 'cache-control': 'no-store' }).end(JSON.stringify(out));
    } catch (e) {
      if (!(e instanceof Problem)) console.error('failed:', route, e.name);
      if (!res.headersSent) res.writeHead(e.status && e instanceof Problem ? e.status : 500, { 'content-type': 'application/json' }).end(JSON.stringify({ error: e instanceof Problem ? e.message : 'Something went wrong' }));
      else res.end();
    }
    if (route !== 'GET /live/trace' && route !== 'GET /live/mind') console.log(route ?? 'unknown route', res.statusCode, `${Date.now() - started}ms`);   // never paths, ids or words
  };
}

if (import.meta.main) {
  const app = createApp(), port = Number(process.env.PORT ?? 8080);
  const server = createServer(createHandler(app, { key: appKey() }));
  server.requestTimeout = 60_000;
  server.listen(port, '0.0.0.0', () => console.log(`companion agent on ${port}`));
  app.gateway.refresh();
  process.on('SIGTERM', () => server.close(() => process.exit(0)));
}
