// See the live page with the invented Riya and PRETEND connectors: node test/watch.mjs, then open the link it prints.
import './helpers.mjs';
import { start, KEY, noModel } from './helpers.mjs';
import { riya } from './riya.mjs';
import { liveKey } from '../src/live.mjs';
import { similarLocally } from '../src/partners/pinecone.mjs';
const nap = ms => new Promise(r => setTimeout(r, ms)), docs = new Map(), on = ['deepgram', 'pinecone', 'box', 'openrouter'];
const gateway = { refresh: async () => {}, base: p => on.includes(p) ? `pretend/${p}` : null, proven: p => on.includes(p), async call(p, path, init) {
  const body = typeof init?.body === 'string' ? JSON.parse(init.body) : null; await nap(p === 'openrouter' ? 900 : 260);
  if (path.endsWith('upsert')) for (const d of body.documents) docs.set(d._id, d);
  const hits = path.endsWith('search') ? similarLocally([...docs.values()], body.score_by[0].query, 3).map(d => ({ _id: d._id, _score: d.score })) : [];
  return { ok: true, json: async () => ({ indexes: [{ name: 'companion-moments', status: { ready: true } }], matches: hits, entries: [{ id: '1' }] }), arrayBuffer: async () => new ArrayBuffer(8) };
} };
const t = await start({ gateway, model: noModel });
console.log(`PRETEND services\n${t.base}/live#${liveKey(KEY)}`);
await nap(6000);
const sessionId = await t.join(riya());
await t.events('/v1/understand', { sessionId }); await nap(16000);
const plan = (await t.events('/v1/plan', { sessionId })).find(e => e.type === 'plan').plan; await nap(5000);
await t.events(`/v1/talk?sessionId=${sessionId}`, { text: 'Sunday again and the apartment is so quiet. I miss cooking dinner.' }); await nap(9000);
await t.json('POST', '/v1/checkin', { sessionId, planId: plan.id, feeling: 'better' }); await t.json('POST', '/v1/keepsake', { sessionId, planId: plan.id });
