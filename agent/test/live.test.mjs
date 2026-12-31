import './env.mjs';
import test from 'node:test';
import assert from 'node:assert/strict';
import { start, KEY } from './helpers.mjs';
import { riya } from './riya.mjs';
import { liveKey } from '../src/live.mjs';

const look = (t, path, key = liveKey(KEY)) => fetch(t.base + path, { headers: { 'x-live-key': key } });

test('the live page is private: only its own key opens it, and that key opens nothing else', async () => {
  const t = await start();
  assert.equal((await look(t, '/live/mind', 'wrong')).status, 401); assert.equal((await look(t, '/live/trace', KEY)).status, 401);
  assert.equal((await fetch(t.base + '/v1/memory?sessionId=x', { headers: { 'x-companion-key': liveKey(KEY) } })).status, 401);
  const page = await fetch(t.base + '/live'); assert.equal(page.status, 200); assert.doesNotMatch(await page.text(), new RegExp(liveKey(KEY)));
  t.stop();
});

test('it shows the real work: steps, the four signals lining up, options, and good evenings', async () => {
  const t = await start(), p = riya(), sessionId = await t.join(p);
  await t.events('/v1/understand', { sessionId }); const plan = (await t.events('/v1/plan', { sessionId })).find(e => e.type === 'plan').plan;
  const { events } = await (await look(t, '/live/trace?since=0')).json(), found = events.find(e => e.kind === 'pattern').data.chart;
  assert.equal(found.day, 'Sunday'); assert.equal(found.days.length, 42); assert.equal(found.days.filter(d => d === 2).length, 4);
  assert.deepEqual(found.rows.map(r => [r.key, r.count, r.of]), [['texts', 4, 4], ['sleep', 4, 4], ['notes', 2, 4], ['plans', 4, 4]]);
  assert.ok(events.filter(e => e.kind === 'step').length > 6); assert.ok(events.some(e => e.kind === 'plan'));
  for (let i = 0; i < 2; i++) assert.equal((await t.json('POST', '/v1/checkin', { sessionId, planId: plan.id, feeling: 'better' })).goodEvenings, 1);   // one evening counts once
  assert.equal((await (await look(t, '/live/mind')).json()).gold, 1);
  t.stop();
});

test('dangerous words never appear on it', async () => {
  const t = await start(), sessionId = await t.join(riya());
  await t.events(`/v1/talk?sessionId=${sessionId}`, { text: 'I want to kill myself' });
  const body = await (await look(t, '/live/trace?since=0')).text();
  assert.doesNotMatch(body, /kill/); assert.match(body, /real people/);
  t.stop();
});

test('forgetting everything clears it', async () => {
  const t = await start(), sessionId = await t.join(riya());
  await t.events('/v1/understand', { sessionId }); await t.call('DELETE', `/v1/session/${sessionId}`);
  assert.deepEqual((await (await look(t, '/live/mind')).json()).notes, []);
  assert.doesNotMatch(await (await look(t, '/live/trace?since=0')).text(), /Sam/);
  t.stop();
});
