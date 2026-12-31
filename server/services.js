// Each outside service, one small adapter each. Paths checked against the providers' docs on 31 Dec 2026.
import { at, localHour } from './time.js';

/* Deepgram, POST /v1/listen. https://developers.deepgram.com/reference/speech-to-text/listen-pre-recorded */
export function sniff(b) {
  const a = b.subarray(0, 12).toString('latin1');
  if (a.startsWith('RIFF') && a.slice(8) === 'WAVE') return 'audio/wav';
  if (a.slice(4, 8) === 'ftyp') return 'audio/mp4';
  if (a.startsWith('caff')) return 'audio/x-caf';
  if (b.length > 4 && b.readUInt32BE(0) === 0x1a45dfa3) return 'audio/webm';
  if (a.startsWith('OggS')) return 'audio/ogg';
  return null;
}
export const LISTEN = '/v1/listen?model=nova-3&smart_format=true';
export async function transcribe(con, audio, type) {
  const r = await con.call('deepgram', LISTEN, { headers: { 'Content-Type': type }, body: audio, timeout: 11000 });
  const j = await r.json();
  return { text: String(j?.results?.channels?.[0]?.alternatives?.[0]?.transcript ?? '').trim(), seconds: Number(j?.metadata?.duration) || 0 };
}

/**
 * Pinecone. The Fly connector routes both the control plane and the index: /indexes, /embed,
 * /indexes/<name>/query and /indexes/<name>/vectors/upsert. The Starter plan allows aws us-east-1 only.
 * Note text is sent to be embedded, but only ids are stored in the index.
 */
const PV = { 'X-Pinecone-Api-Version': '2025-10' };
const MODEL = 'llama-text-embed-v2', DIM = 1024, NS = 'ria';
export const PINECONE_MIN = Number(process.env.PINECONE_MIN) || 0.35;
export class Pinecone {
  constructor(con, trace, index = process.env.PINECONE_INDEX || 'companion-notes') { this.con = con; this.trace = trace; this.index = index; this.ready = false; this.job = null; this.wait = 1500; }
  async embed(texts, timeout = 5000) {
    const r = await this.con.call('pinecone', '/embed', { headers: PV, json: { model: MODEL, parameters: { input_type: 'passage', truncate: 'END', dimension: DIM }, inputs: texts.map((text) => ({ text })) }, timeout, retry: 1 });
    const v = (await r.json())?.data?.map((d) => d.values);
    if (v?.length !== texts.length || v.some((x) => x?.length !== DIM)) throw new Error('pinecone sent an unexpected embedding');
    return v;
  }
  async upsert(rows) { await (await this.con.call('pinecone', `/indexes/${this.index}/vectors/upsert`, { headers: PV, json: { namespace: NS, vectors: rows }, retry: 1 })).json(); }
  async query(vector, topK = 20) {
    const r = await this.con.call('pinecone', `/indexes/${this.index}/query`, { headers: PV, json: { namespace: NS, vector, topK, includeMetadata: false, includeValues: false }, retry: 1 });
    return (await r.json())?.matches ?? [];
  }
  /** Scores between notes that are already stored, by id. */
  async among(ids) {
    const all = await Promise.all(ids.map(async (id) => {
      const r = await this.con.call('pinecone', `/indexes/${this.index}/query`, { headers: PV, json: { namespace: NS, id, topK: 50, includeMetadata: false, includeValues: false }, timeout: 3000 });
      return [id, new Map(((await r.json())?.matches ?? []).map((m) => [m.id, m.score]))];
    }));
    return new Map(all);
  }
  async forget(ids) { if (ids.length && this.ready) await this.con.call('pinecone', `/indexes/${this.index}/vectors/delete`, { headers: PV, json: { namespace: NS, ids } }); }
  /** Make the index if it is missing, then add the notes we already have. Runs once, in the background. */
  warm(notes) {
    if (this.ready || this.job) return this.job;
    this.job = this.#warm(notes).then(() => { this.ready = true; }).catch((e) => { this.trace.add('index', 'Pinecone is not ready', e.message, 'local'); }).finally(() => { this.job = null; });
    return this.job;
  }
  async #warm(notes) {
    const t = performance.now(), get = () => this.con.call('pinecone', `/indexes/${this.index}`, { method: 'GET', headers: PV }).then((r) => r.json());
    let info, made = false;
    try { info = await get(); } catch (e) {
      if (e.status !== 404) throw e;
      made = true;
      await (await this.con.call('pinecone', '/indexes', { headers: PV, timeout: 15000, json: { name: this.index, vector_type: 'dense', dimension: DIM, metric: 'cosine', spec: { serverless: { cloud: 'aws', region: 'us-east-1' } }, deletion_protection: 'disabled' } })).json();
      info = await get();
    }
    for (let i = 0; !info?.status?.ready; i++) { if (i > 60) throw new Error('the index took too long to start'); await new Promise((s) => setTimeout(s, this.wait)); info = await get(); }
    if (info.dimension !== DIM) throw new Error(`the index "${this.index}" has the wrong size`);
    const list = notes();
    const v = await this.embed(list.map((n) => n.text), 15000);
    await this.upsert(list.map((n, i) => ({ id: n.id, values: v[i], metadata: { sample: Boolean(n.sample) } })));
    this.trace.add('index', made ? 'Made a place for memories' : 'Memories are ready', `${list.length} notes in Pinecone`, 'pinecone', performance.now() - t, { path: this.con.path('pinecone', `/indexes/${this.index}/vectors/upsert`) });
  }
}

/* Claude, POST /v1/messages. Haiku 5.5 thinks by default and rejects temperature and prefill. */
export const CLAUDE = 'claude-haiku-5-5';
export async function phrase(con, facts) {
  const r = await con.call('claude', '/v1/messages', {
    headers: { 'anthropic-version': '2023-06-01' }, timeout: 5000,
    json: {
      model: CLAUDE, max_tokens: 200, thinking: { type: 'disabled' },
      system: 'You write tiny, warm labels for an evening-plan app. Reply with one JSON object and nothing else. Every value has at most 7 words. Plain words, no emoji, no dashes. Never mention feelings, health or loneliness.',
      messages: [{ role: 'user', content: `Write {"sunset": "...", "space": "...", "own": "..."}. sunset: a drive to see the sunset; it must include "${facts.time}" and may mention ${facts.music.toLowerCase()}. space: the app stays quiet tonight. own: she makes her own plan.` }],
    },
  });
  const j = await r.json();
  return checkPhrases((j?.content ?? []).filter((b) => b.type === 'text').map((b) => b.text).join(''), facts);
}
export function checkPhrases(text, { time }) {
  const j = JSON.parse(text.replace(/^\s*```(?:json)?|```\s*$/g, ''));
  const keys = ['sunset', 'space', 'own'];
  if (!j || Array.isArray(j) || Object.keys(j).length !== 3) throw new Error('wrong shape');
  for (const k of keys) {
    const v = j[k];
    if (typeof v !== 'string' || !v.trim() || v.length > 60 || v.trim().split(/\s+/).length > 7) throw new Error(`"${k}" is the wrong length`);
    if (/[\u2013\u2014<>{}\n]|\b(sad|lonely|alone|anxi\w*|depress\w*|therap\w*|heal\w*|mood)\b/i.test(v)) throw new Error(`"${k}" uses words we avoid`);
    if (k === 'sunset' ? !v.includes(time) : /\d/.test(v)) throw new Error(`"${k}" has the wrong facts`);
  }
  return Object.fromEntries(keys.map((k) => [k, j[k].trim().replace(/\.$/, '')]));
}

/**
 * Ria's own calendar, busy times only. Fly's Google connector goes through Google's MCP servers, and its docs do not
 * give the calendar path, so we take it from the connector's own usage example, or from GOOGLE_CALENDAR_PATH. We never guess it.
 */
export function calendarPath(con) {
  if (!con.has('google')) return null;
  if (process.env.GOOGLE_CALENDAR_PATH?.startsWith('/')) return process.env.GOOGLE_CALENDAR_PATH;
  const { url, snippet } = con.found.google;
  for (const m of snippet.matchAll(/https?:\/\/[^\s"'\\]+/g)) {
    if (!m[0].startsWith(url + '/')) continue;
    const p = m[0].slice(url.length);
    if (/calendar/i.test(p) && /mcp/i.test(p)) return p;
    if (p.startsWith('/calendar/v3/')) return '/calendar/v3/freeBusy';
  }
  return null;
}
export async function busyTimes(con, path, date) {
  const zone = 'America/Los_Angeles';
  if (path.endsWith('freeBusy')) {
    const r = await con.call('google', path, { json: { timeMin: at(date, 16).toISOString(), timeMax: at(date, 24).toISOString(), timeZone: zone, items: [{ id: 'primary' }] } });
    const cal = Object.values((await r.json())?.calendars ?? {})[0];
    if (!Array.isArray(cal?.busy) || cal.errors?.length) throw new Error('the calendar sent no busy times');
    return cal.busy.map((b) => [new Date(b.start), new Date(b.end)]);
  }
  const r = await con.call('google', path, {
    headers: { Accept: 'application/json, text/event-stream' },
    json: { jsonrpc: '2.0', id: 1, method: 'tools/call', params: { name: 'list_events', arguments: { startTime: `${date}T16:00:00`, endTime: `${date}T23:59:00`, timeZone: zone, orderBy: 'startTime', pageSize: 25 } } },
  });
  const raw = await r.text(), line = raw.trimStart().startsWith('{') ? raw : raw.split('\n').filter((l) => l.startsWith('data:')).pop()?.slice(5) ?? '';
  const res = JSON.parse(line)?.result;
  if (!res || res.isError) throw new Error('the calendar could not be read');
  const data = res.structuredContent ?? JSON.parse(res.content?.find((c) => c.type === 'text')?.text ?? 'null');
  if (!data || typeof data !== 'object') throw new Error('the calendar could not be read');
  // Only start and end are read. Titles, guests and places are dropped here.
  return (data.events ?? []).filter((e) => e.status !== 'cancelled' && e.start?.dateTime && e.end?.dateTime).map((e) => [new Date(e.start.dateTime), new Date(e.end.dateTime)]);
}
/** The first stretch of at least two free hours between 4 PM and midnight. */
export function freeFrom(date, busy) {
  let free = 16;
  for (const [s, e] of [...busy].sort((a, b) => a[0] - b[0])) {
    const from = (s - at(date, 0)) / 36e5, to = (e - at(date, 0)) / 36e5;
    if (from - free >= 2) break;
    free = Math.max(free, to);
  }
  return free <= 22 ? free : null;
}

/* Open-Meteo needs no key, so it is called directly. https://open-meteo.com/en/docs */
export async function clouds(date, when) {
  const base = process.env.OPEN_METEO_BASE || 'https://api.open-meteo.com';
  const q = new URLSearchParams({ latitude: '37.76', longitude: '-122.51', hourly: 'cloud_cover_low,cloud_cover_mid,cloud_cover_high', timezone: 'America/Los_Angeles', start_date: date, end_date: date });
  const r = await fetch(`${base}/v1/forecast?${q}`, { signal: AbortSignal.timeout(5000) });
  if (!r.ok) throw new Error(`Open-Meteo answered ${r.status}`);
  const h = (await r.json())?.hourly, i = h?.time?.indexOf(`${date}T${String(Math.round(localHour(when))).padStart(2, '0')}:00`) ?? -1;
  const c = { low: h?.cloud_cover_low?.[i], mid: h?.cloud_cover_mid?.[i], high: h?.cloud_cover_high?.[i] };
  if (!Object.values(c).every(Number.isFinite)) throw new Error('no forecast for that hour yet');
  return c;
}

/**
 * Box, upload one small text file. Box serves uploads from its own host, and Fly's docs do not say how the connector routes that,
 * so use the path in the connector's own example first, then Box's two documented paths. A 404 moves on; anything else stops.
 */
export async function saveCopy(con, name, text) {
  const { url, snippet = '' } = con.found.box ?? {};
  const own = [...snippet.matchAll(/https?:\/\/[^\s"'\\]+/g)].map((m) => m[0]).find((u) => u.startsWith(url + '/') && /files\/content$/.test(u))?.slice(url.length);
  for (const path of [...new Set([own, '/api/2.0/files/content', '/2.0/files/content'].filter(Boolean))]) {
    const body = new FormData();
    body.append('attributes', JSON.stringify({ name, parent: { id: '0' } })); // Box wants attributes before the file
    body.append('file', new Blob([text], { type: 'text/plain' }), name);
    try {
      const j = await (await con.call('box', path, { body, timeout: 12000 })).json();
      const id = j?.entries?.[0]?.id;
      if (!id) throw new Error('Box did not confirm the file');
      return { id: String(id), path };
    } catch (e) { if (e.status !== 404) throw e; }
  }
  throw new Error('Box has no upload path here');
}
