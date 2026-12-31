import assert from 'node:assert/strict';
import { mkdtempSync, readFileSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { join } from 'node:path';
import { after, before, beforeEach, describe, test } from 'node:test';
import { mock } from './mock.js';
process.env.STEP_MS = '20';
const m = await mock();
process.env.OPEN_METEO_BASE = m.base;
const { makeServer } = await import('../server.js');
const { Connectors, readList } = await import('../connectors.js');
const { findPattern, needsSupport, pink, sunset } = await import('../brain.js');
const { checkPhrases, calendarPath, freeFrom, sniff } = await import('../services.js');
const { Store, seed } = await import('../store.js');
const T = await import('../time.js');

const NOW = new Date('2026-12-31T20:00:00Z'); // a Thursday
const WAV = Buffer.concat([Buffer.from('RIFF\0\0\0\0WAVEfmt '), Buffer.alloc(400)]);
const SAY = 'I’m fine. I just keep reading his old texts again.';
const logs = [];
async function up(bases, limits) {
  const dir = mkdtempSync(join(tmpdir(), 'companion-'));
  process.env.SPRITES_GATEWAY = bases;
  const s = await makeServer({ dataDir: dir, now: () => NOW, log: (l) => logs.push(l), limits: { write: 1e4, ...limits } });
  s.pine.wait = 5;
  await new Promise((r) => s.listen(0, '127.0.0.1', r));
  const B = `http://127.0.0.1:${s.address().port}`;
  const get = async (p) => { const r = await fetch(B + p); return { status: r.status, headers: r.headers, body: await r.json() }; };
  const post = async (p, body, type = 'application/json') => { const r = await fetch(B + p, { method: 'POST', headers: { 'Content-Type': type }, body: type === 'application/json' && typeof body !== 'string' ? JSON.stringify(body) : body }); return { status: r.status, body: await r.json() }; };
  const plan = async () => { const { body: { id } } = await post('/plan', {}); for (;;) { const p = (await get('/plan/' + id)).body; if (p.done) return p; await new Promise((r) => setTimeout(r, 10)); } };
  return { s, B, dir, get, post, plan, close: () => { s.closeAllConnections(); return new Promise((r) => s.close(r)); } };
}
after(() => m.close());

describe('on its own, no connectors', () => {
  let a; before(async () => { a = await up('http://127.0.0.1:9/none'); }); after(() => a.close());
  beforeEach(() => a.post('/reset', {}));

  test('POST /copy says so when Box is not connected', async () => { assert.equal((await a.post('/copy', {})).body.code, 'no_box'); });
  test('GET /health is honest', async () => {
    const { body, headers } = await a.get('/health');
    assert.deepEqual(body, { ok: true, sprite: null, connectors: { deepgram: false, pinecone: false, claude: false, box: false, google: false } });
    assert.equal(headers.get('access-control-allow-origin'), '*');
  });
  test('GET /pattern counts the stored nights', async () => {
    const { body } = await a.get('/pattern');
    assert.equal(body.nights.length, 42);
    assert.deepEqual([body.day, body.from, body.to, body.via], ['Sunday', '8 PM', '2 AM', 'sample']);
    assert.deepEqual(body.reasons.map((r) => [r.count, r.of]), [[4, 4], [4, 4], [3, 4], [4, 4]]);
    assert.equal(body.nights.filter((n) => n.sunday && n.late && n.free).length, 4);
    assert.equal(body.nights.at(-1).date, '2026-12-27');
    assert.deepEqual(body.reasons.map((r) => r.label), ['Texted Sam past 11 PM', 'Slept under 5 hours', 'Old texts came up', 'Nothing planned']);
    const sun = body.nights.filter((n) => n.sunday);
    assert.deepEqual(sun.map((n) => n.lateTexts), [0, 0, 2, 1, 1, 3]); assert.deepEqual(sun.map((n) => n.evening), ['Dinner with Sam', 'Dinner with Sam', null, null, null, null]);
    assert.ok(sun.slice(2).every((n) => n.asleepHours < 5)); assert.ok(body.nights.filter((n) => !n.sunday).every((n) => n.asleepHours >= 5));
    assert.match(body.quote.text, /old texts/); assert.ok(body.quote.at);
  });
  test('POST /chat takes times only, and the count follows them', async () => {
    const times = ['2026-12-28T07:30:00Z', '2026-12-28T09:00:00Z', '2026-12-21T07:05:00Z', '2026-12-23T20:00:00Z', '2020-01-01T08:00:00Z'];
    assert.deepEqual((await a.post('/chat', { name: 'Alex', times })).body, { ok: true, lateNights: 2, sundays: 2 });
    const { body } = await a.get('/pattern');
    assert.deepEqual(body.reasons[0], { label: 'Texted Alex past 11 PM', detail: 'Messages', count: 2, of: 4 }); assert.equal(body.nights.at(-1).lateTexts, 2);
    await a.post('/chat', { name: 'Alex', times: [] }); assert.equal((await a.get('/pattern')).body.reasons[0].label, 'Slept under 5 hours');
    for (const b of [{ name: 'A' }, { name: '', times: [] }, { name: 'A', times: ['soon'] }, { name: 'A', times: [5] }, { name: 'A', times: [], texts: ['hi'] }, { name: 'A', times: Array(20001).fill(times[0]) }]) assert.equal((await a.post('/chat', b)).status, 400);
    assert.equal((await a.post('/chat', { name: 'A', times: Array(20000).fill('2026-12-28T07:30:00.000Z') })).status, 200);
  });
  test('a note on the Sunday without one moves the count', async () => {
    await a.post('/note?at=2026-12-14T06:30:00Z', { text: SAY });
    assert.equal((await a.get('/pattern')).body.reasons[2].count, 4);
  });
  test('POST /note matches here and says so', async () => {
    const { body } = await a.post('/note', { text: SAY });
    assert.deepEqual(body.via, { stt: 'typed', match: 'local' });
    assert.deepEqual(body.similar.map((s) => s.id).sort(), ['s-sun1', 's-sun3', 's-sun4']);
    assert.ok(body.similar.every((s) => s.score > 0 && s.score <= 1));
    assert.equal((await a.post('/note', { text: 'Bought a new kettle' })).body.similar.length, 0);
  });
  test('spoken note without Deepgram is refused, not made up', async () => {
    const r = await a.post('/note', WAV, 'audio/wav');
    assert.equal(r.status, 503); assert.equal(r.body.code, 'no_voice');
  });
  test('danger: support is shown and nothing is kept', async () => {
    const r = await a.post('/note', { text: 'I don’t want to be alive xyzzy' });
    assert.equal(r.body.support, true); assert.deepEqual(r.body.similar, []);
    assert.equal((await a.post('/moment', { text: 'I want to die xyzzy' })).body.support, true);
    assert.ok(!readFileSync(join(a.dir, 'state.json'), 'utf8').includes('xyzzy'));
    assert.ok(!JSON.stringify((await a.get('/trace')).body).includes('xyzzy'));
    assert.ok(!JSON.stringify((await a.get('/mind')).body).includes('xyzzy'));
  });
  test('plan falls back to the labelled sample calendar', async () => {
    const p = await a.plan();
    assert.deepEqual(p.steps.map((s) => s.id), ['calendar', 'sunset', 'music', 'maya', 'food']);
    assert.equal(p.steps[0].via, 'sample');
    assert.equal(p.sunsetAt, '5:03 PM');
    const maya = p.steps.find((s) => s.id === 'maya');
    assert.equal(maya.result, 'Not asked yet. You send it.');
    assert.deepEqual(p.options.find((o) => o.id === 'maya'), { id: 'maya', title: 'Ask Maya to dinner', detail: 'Thai at 7? You press send.' });
    assert.equal((await a.get('/plan/nope')).status, 404);
  });
  test('POST /message never claims to send', async () => {
    const { body } = await a.post('/message', { to: 'Maya', text: 'Are you free for Thai on Sunday at 7?' });
    assert.equal(body.sent, false); assert.equal(body.via, 'sample'); assert.ok(body.reply);
  });
  test('POST /checkin learns from the picks', async () => {
    const { body } = await a.post('/checkin', { answer: 'worse', picked: ['sunset'] });
    assert.deepEqual(body.learned[0], { label: 'Sunset drive', verdict: 'Helped 1 of 2 times. Worth another go.', helped: true });
    assert.equal((await a.plan()).options[0].id, 'maya');
  });
  test('moments are kept, and eleven samples come with it', async () => {
    assert.equal((await a.get('/moments')).body.moments.length, 11);
    const made = (await a.post('/moment', { text: 'Pink sky with Maya' })).body;
    const all = (await a.get('/moments')).body.moments;
    assert.equal(all.length, 12); assert.equal(all.at(-1).id, made.id); assert.equal(all[0].sample, true);
  });
  test('feedback, trace and reset', async () => {
    assert.deepEqual((await a.post('/pattern/feedback', { right: true })).body, { ok: true });
    const t = (await a.get('/trace?since=0')).body, n = t.last;
    assert.ok(t.events.every((e) => 'n t kind title detail via ms'.split(' ').every((k) => k in e)));
    assert.equal((await a.get('/trace?since=' + n)).body.events.length, 0);
    await a.post('/moment', { text: 'x' });
    assert.deepEqual((await a.post('/reset', {})).body, { ok: true });
    assert.equal((await a.get('/moments')).body.moments.length, 11);
    assert.ok((await a.get('/trace?since=' + n)).body.last > n);
  });
  test('bad input is turned away', async () => {
    const bad = [['/note', {}], ['/note', { text: 5 }], ['/note', { text: ' ' }], ['/note', { text: 'a'.repeat(1001) }], ['/note', '{nope'], ['/note', '[]'], ['/note?at=yesterday', { text: 'x' }], ['/note?at=1999-01-01T00:00:00Z', { text: 'x' }],
      ['/pattern/feedback', { right: 'yes' }], ['/message', { to: 'Maya' }], ['/checkin', { answer: 'fine', picked: [] }], ['/checkin', { answer: 'same', picked: 'sunset' }], ['/moment', {}]];
    for (const [p, b] of bad) assert.equal((await a.post(p, b)).status, 400, p + JSON.stringify(b).slice(0, 40));
    assert.equal((await a.post('/note', 'hi', 'text/plain')).status, 415);
    assert.equal((await a.post('/note', Buffer.from('not audio at all'), 'audio/mp4')).status, 415);
    assert.equal((await a.post('/note', Buffer.alloc(5 * 1024 * 1024 + 1), 'audio/wav')).status, 413);
    assert.equal((await a.post('/note', { text: 'a'.repeat(20000) })).status, 413);
    assert.equal((await a.get('/trace?since=x')).status, 400);
    assert.equal((await a.get('/toString')).status, 404);
    assert.equal((await fetch(a.B + '/note', { method: 'OPTIONS' })).status, 204);
  });
  test('GET / is the page', async () => {
    const r = await fetch(a.B + '/'), t = await r.text();
    assert.match(r.headers.get('content-type'), /html/); assert.match(t, /Inside Companion/);
  });
});

describe('through the pretend gateway', () => {
  let a;
  before(async () => { a = await up(m.gateway); await a.s.pine.job; }); after(() => a.close());
  beforeEach(async () => { m.fail = {}; m.phrases = null; m.events = null; await a.post('/reset', {}); await new Promise((r) => setTimeout(r, 30)); m.calls.length = 0; });

  test('found all four, made the index in the Starter region', async () => {
    assert.deepEqual((await a.get('/health')).body.connectors, { deepgram: true, pinecone: true, claude: true, box: true, google: true });
    assert.equal((await a.get('/health')).body.sprite, null); // a pretend gateway is not a Sprite
    assert.equal(m.vectors.size, 8); assert.equal(m.index.dimension, 1024);
    assert.ok(logs.some((l) => l.includes('deepgram (deepgram)') && l.includes('slack')));
  });

  test('POST /copy puts what was learned in Box, and no private words', async () => {
    const said = 'Purple giraffe secret'; await a.post('/note', { text: said });
    await a.post('/checkin', { answer: 'better', picked: ['sunset'] });
    const r = await a.post('/copy', {});
    assert.equal(r.status, 200); assert.equal(r.body.via, 'box'); assert.equal(r.body.id, '777');
    assert.match(m.boxed, /name="attributes"[\s\S]*name="file"/); assert.match(m.boxed, /helped \d+ of \d+ times/); assert.ok(!m.boxed.includes(said));
    m.fail.box = 500; assert.equal((await a.post('/copy', {})).status, 502); delete m.fail.box;
  });
  test('voice goes to Deepgram, then Pinecone', async () => {
    const { body } = await a.post('/note', WAV, 'audio/wav');
    assert.deepEqual(body.via, { stt: 'deepgram', match: 'pinecone' });
    assert.equal(body.text, m.transcript); assert.equal(body.similar.length, 3); assert.ok(body.similar[0].score >= body.similar[2].score);
    assert.deepEqual(m.calls.map((c) => c.path), ['/v1/listen', '/embed', '/indexes/companion-notes/query', '/indexes/companion-notes/vectors/upsert']);
    assert.equal(m.calls[0].query, '?model=nova-3&smart_format=true'); assert.equal(m.calls[0].bytes, WAV.length);
    assert.ok(m.calls.every((c) => !c.headers.authorization && !c.headers['api-key']));
    assert.ok(!JSON.stringify(m.calls[3].json).includes('texts')); // ids only in the index
    const t = (await a.get('/trace')).body.events.find((e) => e.kind === 'stt');
    assert.equal(t.data.path, '/v1/gateway/deepgram/…/v1/listen');
  });
  test('a dangerous spoken note never reaches Pinecone', async () => {
    m.transcript = 'I want to kill myself'; const r = await a.post('/note', WAV, 'audio/webm'); m.transcript = SAY;
    assert.equal(r.body.support, true); assert.deepEqual(m.calls.map((c) => c.to), ['deepgram']);
  });
  test('Deepgram and Pinecone failures are honest', async () => {
    m.fail = { deepgram: 500 }; assert.equal((await a.post('/note', WAV, 'audio/wav')).status, 502);
    m.fail = { pinecone: 500 }; const r = await a.post('/note', { text: SAY });
    assert.equal(r.body.via.match, 'local'); assert.equal(r.body.similar.length, 3);
    m.fail = {}; m.transcript = ''; assert.equal((await a.post('/note', WAV, 'audio/wav')).status, 422); m.transcript = SAY;
  });
  test('plan uses the calendar, the sky and Claude', async () => {
    m.events = (d) => [{ start: { dateTime: d + 'T16:30:00-08:00' }, end: { dateTime: d + 'T18:00:00-08:00' }, summary: 'SECRET dentist' }];
    const p = await a.plan();
    assert.equal(p.steps[0].result, 'Free from 6 PM'); assert.equal(p.steps[0].via, 'calendar');
    assert.equal(p.steps[1].result, '5:03 PM, good chance of pink'); assert.equal(p.steps[1].via, 'open-meteo');
    assert.equal(p.options[0].detail, '5:03 PM, songs on, windows down'); assert.equal(p.options[1].detail, 'Thai at 7? You press send.');
    const c = m.calls.find((x) => x.to === 'anthropic'); assert.equal(c.json.model, 'claude-haiku-5-5'); assert.ok(!('temperature' in c.json));
    assert.ok(!JSON.stringify((await a.get('/trace')).body).includes('SECRET'));
  });
  test('odd words from Claude, and failures, fall back', async () => {
    m.phrases = '{"sunset":"9:99 PM drive","space":"ok","own":"ok"}'; assert.equal((await a.plan()).options[0].detail, '5:03 PM, with your slow songs');
    m.fail = { anthropic: 529, google_workspace: 403, meteo: 1 }; const p = await a.plan();
    assert.equal(p.steps[0].via, 'sample'); assert.equal(p.steps[1].via, 'local'); assert.equal(p.steps[1].result, '5:03 PM'); assert.equal(p.options.length, 4);
  });
  test('the quote is the note closest to the others, by Pinecone', async () => {
    const q = (await a.get('/pattern')).body.quote; assert.match(q.text, /texts/);
    assert.equal(m.calls.filter((c) => c.json?.id).length, 3); m.calls.length = 0;
    assert.deepEqual((await a.get('/pattern')).body.quote, q); assert.equal(m.calls.length, 0); // remembered
    m.fail = { pinecone: 500 }; await a.post('/note?at=2026-12-14T06:30:00Z', { text: SAY }); assert.ok((await a.get('/pattern')).body.quote.text);
  });
  test('reset removes Ria’s own notes from the index', async () => {
    await a.post('/note', { text: SAY }); assert.equal(m.vectors.size, 9);
    await a.post('/reset', {}); await new Promise((r) => setTimeout(r, 60)); assert.equal(m.vectors.size, 8);
  });
});

test('limits: too many writes, and a daily cap on paid calls', async () => {
  const a = await up(m.gateway, { write: 3, daily: 1 }); await a.s.pine.job;
  assert.equal((await a.post('/note', WAV, 'audio/wav')).status, 200);
  assert.equal((await a.post('/note', WAV, 'audio/wav')).status, 429);
  await a.post('/moment', { text: 'x' }); assert.equal((await a.post('/moment', { text: 'x' })).body.code, 'slow_down');
  await a.close();
});
test('connector list: many shapes in, restricted out, other hosts refused', async () => {
  const B = 'http://sprite.internal/v1/gateway', c = { id: 'conn_1', provider: 'deepgram' };
  for (const x of [[c], { connections: [c] }, { data: [c] }, { connectors: [c] }, { connections: { deepgram: { id: 'conn_1' } } }, { connections: [{ provider: 'deepgram', connections: [{ id: 'conn_1' }] }] }]) assert.equal(readList(x, B).deepgram?.url, `${B}/deepgram/conn_1`);
  assert.deepEqual(readList({ restricted: [c], available: [c] }, B), {});
  assert.deepEqual(readList([{ ...c, gateway_base_url: 'https://evil.example/x' }], B), {});
  assert.equal(readList([{ provider: 'custom_api', name: 'Pinecone', id: 'c9' }], B).pinecone.provider, 'custom_api');
  for (const junk of [null, 3, 'x', {}, { connections: null }, [null, 4]]) assert.deepEqual(readList(junk, B), {});
  const con = new Connectors({ bases: [m.gateway], log() {} });
  await con.refresh(); assert.ok(con.has('deepgram')); m.fail.list = 1; await con.refresh(); assert.ok(con.has('deepgram')); await con.refresh(); await con.refresh(); assert.ok(!con.has('deepgram')); m.fail = {};
});
test('the calendar path is read, never guessed', () => {
  const con = (snippet) => ({ has: () => true, found: { google: { url: 'http://g/google/c1', snippet } } });
  assert.equal(calendarPath(con('curl http://g/google/c1/calendar/mcp/v1 -d')), '/calendar/mcp/v1');
  assert.equal(calendarPath(con('curl http://g/google/c1/calendar/v3/users/me')), '/calendar/v3/freeBusy');
  assert.equal(calendarPath(con('curl http://g/google/c1/gmail/mcp/v1')), null);
});
test('sunset, sky, free time, phrases, audio', () => {
  const near = (d, h) => assert.ok(Math.abs(T.localHour(sunset(d)) - h) < 0.04, d + ' ' + T.localHour(sunset(d)));
  near('2027-01-03', 17 + 3 / 60); near('2026-06-21', 20 + 35 / 60);
  assert.match(pink({ low: 10, mid: 40, high: 0 }), /pink/); assert.match(pink({ low: 90, mid: 40, high: 40 }), /grey/); assert.match(pink({ low: 0, mid: 0, high: 0 }), /Clear/);
  const d = '2027-01-03', b = (x, y) => [T.at(d, x), T.at(d, y)];
  assert.equal(freeFrom(d, []), 16); assert.equal(freeFrom(d, [b(16, 18)]), 18); assert.equal(freeFrom(d, [b(19, 20)]), 16); assert.equal(freeFrom(d, [b(16, 24)]), null);
  assert.throws(() => checkPhrases('{"sunset":"5:03 PM","space":"one two three four five six seven eight","own":"x"}', { time: '5:03 PM' }));
  assert.equal(sniff(WAV), 'audio/wav'); assert.equal(sniff(Buffer.from('\0\0\0\x1cftypM4A ')), 'audio/mp4'); assert.equal(sniff(Buffer.from('caff\0\x01\0\0desc')), 'audio/x-caf'); assert.equal(sniff(Buffer.from([0x1a, 0x45, 0xdf, 0xa3, 1, 1])), 'audio/webm');
});
test('safety words', () => {
  for (const t of ['I want to die', 'thinking about suicide', 'I don’t want to be here anymore', 'He hits me', 'I’m not safe at home', 'cutting myself again']) assert.ok(needsSupport(t), t);
  for (const t of ['That joke killed me', 'I’m dying for noodles', 'Cut my hair myself', SAY]) assert.ok(!needsSupport(t), t);
});
test('sample weeks follow the calendar, own notes stay', () => {
  const file = join(mkdtempSync(join(tmpdir(), 'companion-')), 's.json'); let now = NOW; const s = new Store(file, () => now);
  s.state.notes.push({ id: 'mine', at: NOW.toISOString(), text: 'hello' }); s.save(); now = new Date('2027-01-05T20:00:00Z');
  const b = new Store(file, () => now); assert.equal(b.state.anchor, '2027-01-03'); assert.ok(b.state.notes.some((n) => n.id === 'mine')); assert.equal(b.state.notes.length, 9);
  for (const day of ['2026-07-05T06:59:00Z', '2026-11-02T20:00:00Z', '2027-03-15T20:00:00Z']) { const x = seed(new Date(day)), p = findPattern(x).pattern; assert.deepEqual([p.day, p.from, p.to, ...p.reasons.map((r) => r.count)], ['Sunday', '8 PM', '2 AM', 4, 4, 3, 4], day); }
});
