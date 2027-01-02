import './helpers.mjs';
import test from 'node:test';
import assert from 'node:assert/strict';
import { start, scripted, find, KEY } from './helpers.mjs';
import { riya } from './riya.mjs';
import { dev } from './dev.mjs';
import { lived, iso, addDays } from '../src/time.mjs';
import { compareWeekdays } from '../src/patterns.mjs';
import { READING } from '../src/tools.mjs';
import { soundsDangerous } from '../src/safety.mjs';
import { claimsAnswer } from '../src/verify.mjs';
import { prepareAll } from '../src/prepare.mjs';
import { usualSunset, pinkChance } from '../src/partners/sky.mjs';
import { createModel } from '../src/partners/openrouter.mjs';
import { createIdentity } from '../src/partners/workos.mjs';
import { generateKeyPairSync, sign } from 'node:crypto';

const readAll = Object.keys(READING).map(name => [name]);
const goodInsight = { weekday: 1, startHour: 19, endHour: 23, headline: 'Sunday evenings look like your hardest time', why: 'Dinner used to fill that hour, and the quiet may feel louder now.', confidence: 'high',
  evidence: [{ finding: 'late_messages', fact: '4 late-night texts to Sam', quote: 'I miss our Sundays.' }, { finding: 'short_sleep', fact: 'Slept 3.5 to 4 hours' }] };
const goodPlan = { title: 'A softer Sunday', intro: 'A few ideas. Pick any, or none.', notification: 'A few ideas for Sunday are ready.', songs: ['Orange Sky'], items: [
  { time: '16:30', kind: 'walk', title: 'Walk at Ocean Beach', detail: '18 minutes by car. Sunset is just after 5.', placeId: 'p1', helpId: 'h2' },
  { time: '19:00', kind: 'meal', title: 'Ask Maya to dinner', detail: 'It has been about two months.', personId: 'maya', helpId: 'h1' }] };
goodPlan.note = 'Hey, are you free for dinner at 7 on Sunday?';
const planTools = ['what_helps', 'get_sky', 'nearby_places', 'pick_songs', 'find_person'].map(t => [t]);

test('a text after midnight belongs to the evening before', () => {
  const l = lived('2027-01-04T00:38:00-08:00', 'America/Los_Angeles');
  assert.equal(l.day, '2027-01-03'); assert.equal(l.weekday, 1); assert.ok(l.hour > 24);
  assert.equal(iso('2027-01-04T08:38:00Z', 'America/Los_Angeles'), '2027-01-04T00:38:00-08:00');
});

test('two different people get two different patterns, from the same code', () => {
  const r = riya(), d = dev();
  const [a] = compareWeekdays(r.signals, new Date(r.now), r.session.timezone), [b] = compareWeekdays(d.signals, new Date(d.now), d.session.timezone);
  assert.deepEqual([a.weekday, a.part, a.startHour, a.endHour, a.confidence], [1, 'evening', 19, 23, 'high']);
  assert.deepEqual([b.weekday, b.part, b.startHour, b.endHour], [2, 'morning', 7, 9]);
});

for (const [who, person, day] of [['Riya', riya, 'Sunday'], ['Dev', dev, 'Monday']]) test(`built-in rules: ${who} gets a valid insight and plan`, async () => {
  const p = person(), t = await start(), sessionId = await t.join(p);
  const u = await t.events('/v1/understand', { sessionId }), insight = find(u, 'insight')?.insight;
  assert.ok(insight, JSON.stringify(u)); assert.match(insight.headline, new RegExp(day));
  assert.ok(u.filter(e => e.type === 'step').length >= 6); assert.equal(u.at(-1).type, 'done');
  const own = JSON.stringify(p.signals);
  for (const e of insight.evidence) if (e.quote) assert.ok(own.includes(e.quote), e.quote);
  const plan = find(await t.events('/v1/plan', { sessionId }), 'plan')?.plan;
  assert.ok(plan); assert.equal(plan.day, day === 'Sunday' ? p.target : addDays(p.target, 1));
  const times = plan.items.map(i => Date.parse(i.at));
  assert.deepEqual(times, [...times].sort()); assert.ok(times[0] > Date.parse(p.now)); assert.ok(plan.items.every(i => i.at.slice(11, 13) < '23'));
  const ask = plan.items.find(i => i.status === 'askFirst');
  assert.match(ask.title, /^Ask /); assert.match(ask.detail, /Not asked yet/); assert.ok(plan.message.text.includes('?'));
  assert.ok(!plan.songs.includes('Harbor Lights')); assert.doesNotMatch(plan.notification, /Maya|Sam|Arjun|Riya|Dev/);
  t.stop();
});

test('the model loop: a made-up quote or count goes back to the model, and the fixed one passes', async () => {
  const bad = structuredClone(goodInsight); bad.evidence[0].quote = 'I want you back'; bad.evidence[1].fact = '6 short nights';
  const model = scripted(readAll, [['submit_insight', bad]], [['submit_insight', goodInsight]]);
  const t = await start({ model }), p = riya(), sessionId = await t.join(p);
  const insight = find(await t.events('/v1/understand', { sessionId }), 'insight').insight;
  const complaint = model.seen[2].at(-1).content;
  assert.match(complaint, /quote is not in/); assert.match(complaint, /6 does not match/);
  assert.equal(insight.evidence[0].quote, 'I miss our Sundays.');
  assert.deepEqual(insight.evidence[0].days, [4, 3, 2, 1].map(w => addDays(p.target, -7 * w)));
  t.stop();
});

test('plans that claim someone is free, use shared songs or run late are refused', async () => {
  const bad = structuredClone(goodPlan);
  bad.intro = 'Maya is free on Sunday.'; bad.songs = ['Harbor Lights']; bad.items[1].time = '23:15'; bad.notification = 'Hard night? Maya can help';
  const model = scripted(readAll, [['submit_insight', goodInsight]], planTools, [['submit_plan', bad]], [['submit_plan', goodPlan]]);
  const t = await start({ model }), sessionId = await t.join(riya());
  await t.events('/v1/understand', { sessionId });
  const plan = find(await t.events('/v1/plan', { sessionId }), 'plan').plan, complaint = model.seen[4].at(-1).content;
  for (const part of [/already said yes/, /Harbor Lights/, /after 11 PM/, /must not contain any name/, /lock screen/]) assert.match(complaint, part);
  assert.equal(plan.title, 'A softer Sunday'); assert.equal(plan.items[1].status, 'askFirst'); assert.equal(plan.sky.live, true); assert.equal(plan.place.id, 'p1');
  t.stop();
});

test('facts that quietly overstate are refused', async () => {
  const first = structuredClone(goodInsight); first.evidence[1].fact = '4 nights under 4 hours'; first.evidence[0].fact = 'You wrote "I will never be okay"';
  const model = scripted(readAll, [['submit_insight', first]], [['submit_insight', goodInsight]]), t = await start({ model }), sessionId = await t.join(riya());
  await t.events('/v1/understand', { sessionId });
  assert.match(model.seen[2].at(-1).content, /not true of every night/); assert.match(model.seen[2].at(-1).content, /quotation marks are not in/);
  t.stop();
});

test('claims about other people', () => {
  const maya = [{ id: 'maya', name: 'Maya' }];
  for (const s of ['Maya is free at 7.', 'Dinner with Maya at 7.', "Maya's coming over.", 'She will be waiting.']) assert.ok(claimsAnswer(s, maya), s);
  for (const s of ['Ask Maya to dinner.', 'We can ask if Maya is free.', 'You could invite Maya.']) assert.equal(claimsAnswer(s, maya), null, s);
  assert.equal(claimsAnswer('Dinner with Maya at 7.', maya, ['maya']), null);
});

test('send, choose, check in, and what it learns', async () => {
  const t = await start(), sessionId = await t.join(riya());
  await t.events('/v1/understand', { sessionId });
  const plan = find(await t.events('/v1/plan', { sessionId }), 'plan').plan, planId = plan.id;
  assert.equal((await t.call('POST', '/v1/plan/message', { sessionId, planId, approved: false, text: 'hi' })).status, 400);
  const sent = await t.json('POST', '/v1/plan/message', { sessionId, planId, approved: true, text: plan.message.text });
  assert.equal(sent.status, 'sent'); assert.equal(sent.simulated, true);
  const latest = await t.json('GET', `/v1/plan/latest?sessionId=${sessionId}`);
  assert.equal(latest.plan.items.find(i => i.kind === 'meal').status, 'confirmed'); assert.equal(latest.preparedBy, 'app');
  assert.deepEqual(await t.json('POST', '/v1/plan/choose', { sessionId, planId, picked: ['walk-1'], space: false }), { ok: true });
  const { memories } = await t.json('GET', `/v1/memory?sessionId=${sessionId}`);
  assert.match(memories.find(m => m.id === 'preference:choice').title, /You picked fresh air/i);
  const { learned } = await t.json('POST', '/v1/checkin', { sessionId, planId, feeling: 'harder' });
  assert.match(learned[0].detail, /not on you/); assert.equal(learned[0].kind, 'preference');
  const copy = await t.json('POST', '/v1/keepsake', { sessionId, planId });
  assert.equal(copy.savedTo, 'local'); assert.match(copy.markdown, /What we noticed/);
  t.stop();
});

test('forgetting a source removes the data and what was built on it; deleting the session removes everything', async () => {
  const t = await start(), sessionId = await t.join(riya());
  await t.events('/v1/understand', { sessionId }); await t.events('/v1/plan', { sessionId });
  assert.deepEqual(await t.json('DELETE', `/v1/memory/${encodeURIComponent('source:messages')}?sessionId=${sessionId}`), { ok: true });
  const s = t.store.session(sessionId);
  assert.equal(s.signals.messages.length, 0); assert.equal(s.insight, null); assert.equal(t.store.latestPlan(sessionId), undefined);
  assert.deepEqual(await t.json('DELETE', `/v1/session/${sessionId}`), { ok: true });
  assert.equal(t.store.session(sessionId), undefined); assert.equal(t.store.memories(sessionId).length, 0);
  assert.equal((await t.call('GET', `/v1/memory?sessionId=${sessionId}`)).status, 404);
  t.stop();
});

test('safety comes before the model, everywhere the person can write', async () => {
  for (const s of ['I want to die', 'I don\u2019t want to be here anymore', 'thinking about hurting myself', "he's going to hurt me, my partner hit me"]) assert.ok(soundsDangerous(s), s);
  for (const s of ['this commute is killing me', 'I would die for that pasta', 'I hurt my knee']) assert.ok(!soundsDangerous(s), s);
  const model = scripted([['reply', { text: 'hi' }]]), t = await start({ model }), p = riya(), sessionId = await t.join(p);
  const said = await t.events(`/v1/talk?sessionId=${sessionId}&context=home`, { text: 'I want to end my life' });
  assert.deepEqual(said.map(e => e.type), ['heard', 'safety', 'done']);
  p.signals.journal[1].text = 'There is no reason to live.';
  await t.json('POST', '/v1/signals', { sessionId, signals: p.signals });
  for (const path of ['/v1/understand', '/v1/plan']) assert.deepEqual((await t.events(path, { sessionId })).map(e => e.type), ['safety', 'done']);
  assert.equal(model.seen.length, 0);
  t.stop();
});

test('the model can raise safety too, but only with words the person wrote', async () => {
  const model = scripted([['flag_danger', { quote: 'I have a plan and pills' }]], [['flag_danger', { quote: 'I will not be around next week' }]]);
  const t = await start({ model }), sessionId = await t.join(riya());
  const said = await t.events(`/v1/talk?sessionId=${sessionId}&context=home`, { text: 'Give Biscuit to my sister, I will not be around next week' });
  assert.equal(model.seen.length, 2); assert.ok(find(said, 'safety'));
  t.stop();
});

test('talk: the agent changes the plan, or just listens', async () => {
  for (const rules of [true, false]) {
    const solo = { ...goodPlan, songs: [], items: [goodPlan.items[0], { time: '20:00', kind: 'rest', title: 'A slow hour at home', detail: 'Tea and nothing to do.' }] };
    const t = await start(), sessionId = await t.join(riya());
    await t.events('/v1/understand', { sessionId }); await t.events('/v1/plan', { sessionId });
    if (!rules) { t.stop(); const m = await start({ model: scripted(readAll, [['submit_insight', goodInsight]], planTools, [['submit_plan', goodPlan]], [['submit_plan', { ...solo, reply: 'Okay, just you. The walk is still there.' }]]) }); const id = await m.join(riya());
      await m.events('/v1/understand', { sessionId: id }); await m.events('/v1/plan', { sessionId: id });
      const out = await m.events(`/v1/talk?sessionId=${id}&context=plan`, { text: 'Not Maya this time' });
      assert.equal(find(out, 'plan').plan.message, undefined); assert.equal(find(out, 'reply').text, 'Okay, just you. The walk is still there.'); m.stop(); continue; }
    const out = await t.events(`/v1/talk?sessionId=${sessionId}&context=plan`, { text: 'Not Maya this time' });
    assert.ok(!JSON.stringify(find(out, 'plan').plan).includes('Maya')); assert.ok(find(out, 'reply').text);
    const listen = await t.events(`/v1/talk?sessionId=${sessionId}&context=home`, { text: 'Today was hard because I saw our old place' });
    assert.ok(!find(listen, 'plan')); assert.ok(find(listen, 'reply'));
    assert.equal(t.store.session(sessionId).signals.notes.length, 1);
    t.stop();
  }
});

test('"make dinner earlier" moves the item and the question together', async () => {
  const t = await start(), sessionId = await t.join(riya());
  await t.events('/v1/understand', { sessionId }); await t.events('/v1/plan', { sessionId });
  const plan = find(await t.events(`/v1/talk?sessionId=${sessionId}&context=plan`, { text: 'Can you make dinner earlier' }), 'plan').plan;
  assert.match(plan.items.find(i => i.kind === 'meal').at, /T18:00/); assert.match(plan.message.text, /at 6 on Sunday/);
  t.stop();
});

test('correcting the insight is believed, and said with less confidence', async () => {
  const t = await start(), sessionId = await t.join(riya());
  const { insight } = find(await t.events('/v1/understand', { sessionId }), 'insight');
  const next = find(await t.events('/v1/insight/feedback', { sessionId, insightId: insight.id, verdict: 'notQuite', text: "It's really Friday nights, not Sundays" }), 'insight').insight;
  assert.equal(next.weekday, 6); assert.equal(next.confidence, 'low'); assert.ok(next.evidence.some(e => e.source === 'memory'));
  t.stop();
});

test('the automation prepares within three days, once, and marks its work', async () => {
  const t = await start(), sessionId = await t.join(riya());
  await t.events('/v1/understand', { sessionId });
  assert.deepEqual(await prepareAll(t.app), { prepared: 1, skipped: 0 });
  assert.deepEqual(await prepareAll(t.app), { prepared: 0, skipped: 1 });
  assert.equal((await t.json('GET', `/v1/plan/latest?sessionId=${sessionId}`)).preparedBy, 'automation');
  t.stop();
});

test('auth, size and shape limits', async () => {
  const t = await start();
  assert.equal((await fetch(`${t.base}/healthz`)).status, 200);
  assert.equal((await fetch(`${t.base}/v1/memory?sessionId=x`)).status, 401);
  assert.equal((await t.call('GET', '/v1/memory?sessionId=x', undefined, { 'x-companion-key': KEY + 'x' })).status, 401);
  assert.equal((await t.call('POST', '/v1/session', { timezone: 'Mars/Base' })).status, 400);
  assert.equal((await t.call('POST', '/v1/session', { name: 'x'.repeat(1_100_000) })).status, 413);
  const sessionId = await t.join(riya());
  assert.equal((await t.call('POST', '/v1/signals', { sessionId, signals: { messages: [{ id: 'a', at: 'nope', chat: 'b', text: 'c' }] } })).status, 400);
  t.stop();
});

test('too little data says so instead of guessing', async () => {
  const t = await start(), p = riya(); p.signals.messages = []; p.signals.journal = [];
  const out = await t.events('/v1/understand', { sessionId: await t.join(p) });
  assert.ok(find(out, 'error')); assert.ok(!find(out, 'insight'));
  t.stop();
});

test('sunset maths and sky color', () => {
  assert.ok(Math.abs(usualSunset(37.77, -122.42, '2027-01-03') - Date.parse('2027-01-03T17:03:00-08:00')) < 5 * 60_000);
  assert.ok(pinkChance({ low: 0, mid: 20, high: 45 }) > 0.7); assert.ok(pinkChance({ low: 100, mid: 50, high: 50 }) < 0.2);
});

test('WorkOS tokens: right signature, issuer, app and expiry only', async () => {
  const { privateKey, publicKey } = generateKeyPairSync('rsa', { modulusLength: 2048 }), b = o => Buffer.from(JSON.stringify(o)).toString('base64url');
  const identity = createIdentity({ clientId: 'client_1', fetch: async () => ({ ok: true, json: async () => ({ keys: [{ ...publicKey.export({ format: 'jwk' }), kid: 'k' }] }) }) });
  const token = claims => { const head = `${b({ alg: 'RS256', kid: 'k' })}.${b(claims)}`; return `${head}.${sign('RSA-SHA256', Buffer.from(head), privateKey).toString('base64url')}`; };
  const good = { iss: 'https://api.workos.com/user_management/client_1', sub: 'user_1', client_id: 'client_1', exp: Date.now() / 1000 + 60 };
  assert.equal(identity.status(), 'off'); assert.equal(await identity.user(token(good)), 'user_1'); assert.equal(identity.status(), 'live');
  for (const bad of [{ ...good, exp: 1 }, { ...good, iss: 'x' }, { ...good, client_id: 'client_2' }]) assert.equal(await identity.user(token(bad)), null);
  assert.equal(await identity.user(token(good).slice(0, -4) + 'AAAA'), null);
});

test('at night: one short sentence, no advice, and the moment is kept; danger still comes first', async () => {
  const model = scripted([['reply', { text: 'Have you tried a walk?' }]], [['reply', { text: 'That sounds like a long night, and I hear you.' }]]);
  const t = await start({ model }), sessionId = await t.join(riya()), path = `/v1/talk?sessionId=${sessionId}&context=night`;
  const out = await t.events(path, { text: 'It is so quiet here' });
  assert.deepEqual(out.map(e => e.type), ['heard', 'reply', 'done']); assert.equal(out[1].text, 'That sounds like a long night, and I hear you.');
  assert.equal(t.store.session(sessionId).signals.notes[0].text, 'It is so quiet here');
  assert.match(find(await t.events(path, { text: 'Still up' }), 'reply').text, /I hear you/);   // no model left: the built-in sentence
  assert.ok(find(await t.events(path, { text: 'I want to die' }), 'safety'));
  assert.equal(t.store.session(sessionId).signals.notes.length, 2);
  t.stop();
});

test('two things of one kind that helped are two memories', async () => {
  const model = scripted(readAll, [['submit_insight', goodInsight]], planTools, [['submit_plan', { ...goodPlan, items: [...goodPlan.items, { time: '20:00', kind: 'meal', title: 'Thai food at home', detail: 'From the place you like.' }] }]]);
  const t = await start({ model }), sessionId = await t.join(riya());
  await t.events('/v1/understand', { sessionId });
  const planId = find(await t.events('/v1/plan', { sessionId }), 'plan').plan.id;
  await t.json('POST', '/v1/plan/choose', { sessionId, planId, picked: ['meal-1', 'meal-2'] });
  const { learned } = await t.json('POST', '/v1/checkin', { sessionId, planId, feeling: 'better' });
  assert.equal(new Set(learned.map(m => m.id)).size, 2); assert.match(learned[1].title, /Thai food/);
  t.stop();
});

test('the trace shows the work and nothing about the person', async () => {
  const t = await start(), p = riya(), sessionId = await t.join(p);
  await t.events('/v1/understand', { sessionId }); await t.events('/v1/plan', { sessionId });
  const { events } = await t.json('GET', '/v1/trace');
  assert.ok(events.length > 10 && events.length <= 50);
  assert.ok(events.some(e => e.tool === 'get_sky' && e.partner === 'open-meteo' && e.status === 'live')); assert.ok(events.some(e => e.partner === 'pinecone' && e.status === 'local'));
  for (const e of events) assert.deepEqual(Object.keys(e).filter(k => !['at', 'tool', 'partner', 'status', 'ms', 'ok', 'model'].includes(k)), []);
  assert.doesNotMatch(JSON.stringify(events), new RegExp(`Riya|Maya|Sam|${sessionId}`));
  assert.equal((await fetch(`${t.base}/v1/trace`)).status, 401);
  t.stop();
});

test('no model connected: the rules start at once. A busy model is still tried again', async () => {
  const store = { partnerState: () => ({}), savePartnerState() {} }, ask = { messages: [], tools: [], timeout: 19_000 };
  let calls = 0;
  const gateway = base => ({ refresh: async () => {}, base: () => base, proven: () => false, call: async () => {
    if (++calls === 1) throw Object.assign(new Error('busy'), { status: 429 });
    return { json: async () => ({ choices: [{ message: { content: 'here' } }] }) };
  } });
  const from = Date.now();
  await assert.rejects(createModel(gateway(null), store, ['m']).think(ask), /not connected/);
  assert.ok(Date.now() - from < 500); assert.equal(calls, 0);
  assert.equal((await createModel(gateway('http://gateway'), store, ['m']).think(ask)).content, 'here');
  assert.equal(calls, 2);
});

test('a plan is not refused for a missing id or the wrong order', async () => {
  const loose = structuredClone(goodPlan); loose.items.reverse(); for (const i of loose.items) { delete i.personId; delete i.helpId; }
  const t = await start({ model: scripted(readAll, [['submit_insight', goodInsight]], planTools, [['submit_plan', loose]]) }), sessionId = await t.join(riya());
  await t.events('/v1/understand', { sessionId });
  const plan = find(await t.events('/v1/plan', { sessionId }), 'plan').plan;
  assert.equal(plan.title, 'A softer Sunday'); assert.equal(plan.items[0].kind, 'walk'); assert.equal(plan.items[1].person, 'maya'); assert.equal(plan.message.to, 'Maya');
  t.stop();
});

test('"start the walk at 4" really moves it, and it never says something moved when nothing did', async () => {
  const moved = structuredClone(goodPlan); moved.items[0].time = '16:00';
  const before = [readAll, [['submit_insight', goodInsight]], planTools, [['submit_plan', goodPlan]]];
  const model = scripted(...before, [['submit_plan', { ...moved, reply: 'Okay, the walk starts at 4 now.' }]], [['submit_plan', { ...moved, reply: 'I moved dessert for you.' }]], [['reply', { text: "There's no dessert in this plan yet. Want me to add one?" }]]);
  const t = await start({ model }), sessionId = await t.join(riya()), say = text => t.events(`/v1/talk?sessionId=${sessionId}&context=plan`, { text });
  await t.events('/v1/understand', { sessionId }); await t.events('/v1/plan', { sessionId });
  const yes = await say('Can we start the walk at 4?');
  assert.match(find(yes, 'plan').plan.items[0].at, /T16:00/); assert.equal(find(yes, 'reply').text, 'Okay, the walk starts at 4 now.');
  const no = await say('Can we have dessert earlier?');
  assert.match(model.seen.at(-1).at(-1).content, /same as the one they have/); assert.ok(!find(no, 'plan')); assert.match(find(no, 'reply').text, /no dessert/);
  t.stop();
});

test('the insight speaks to the person, not about them', async () => {
  const model = scripted(readAll, [['submit_insight', { ...goodInsight, headline: "Sunday evenings look like Riya's hardest time" }]], [['submit_insight', goodInsight]]), t = await start({ model }), sessionId = await t.join(riya());
  assert.equal(find(await t.events('/v1/understand', { sessionId }), 'insight').insight.headline, goodInsight.headline); t.stop();
});
