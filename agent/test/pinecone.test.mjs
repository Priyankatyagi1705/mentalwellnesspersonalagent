import './env.mjs';
import test from 'node:test';
import assert from 'node:assert/strict';
import { createRecall } from '../src/partners/pinecone.mjs';

/** A stand-in that refuses what the real one refuses. */
function pretend() {
  const docs = new Map(), calls = []; let index = null, proven = false;
  const fail = (status, body = '') => { throw Object.assign(new Error(`pinecone answered ${status}`), { status, body }); };
  return { calls, docs, refresh: async () => {}, base: () => 'http://gateway', proven: () => proven, async call(_, path, init) {
    const body = init.body && JSON.parse(init.body), ok = out => { proven = true; return { json: async () => out }; };
    calls.push(`${init.method} ${path}`);
    assert.equal(init.headers['x-pinecone-api-version'], '2026-10');
    if (path === '/indexes' && !body) return ok({ indexes: index ? [index] : [] });
    if (path === '/indexes') {
      if (Object.values(body.schema.fields).some(f => f.type === 'string' && !f.embed && !f.full_text_search && !f.sparse_embed)) fail(400, 'metadata-only field');
      index = { name: body.name, status: { ready: true } }; return ok(index);
    }
    if (!index) fail(404);
    if (path === `/indexes/${index.name}`) return ok(index);
    if (path.endsWith('/upsert')) { for (const d of body.documents) docs.set(d._id, d); return ok({}); }
    if (path.endsWith('/search')) return ok({ matches: [...docs.values()].slice(0, body.top_k).map(d => ({ _id: d._id, _score: 0.8 })) });
    if (path.endsWith('/delete')) { if (body.delete_all) docs.clear(); else for (const id of body.ids) docs.delete(id); return ok({}); }
    fail(404);
  } };
}
const moments = [{ id: 'm1', kind: 'journal', day: '2026-12-27', text: 'So quiet here.' }];

test('Pinecone: makes its index, saves, finds and forgets', async () => {
  const g = pretend(), r = createRecall(g);
  assert.equal(await r.save('s', moments), true); assert.equal(r.status(), 'live');
  const { by, found } = await r.search('s', moments, 'a quiet flat'); assert.equal(by, 'pinecone'); assert.equal(found[0].score, 0.8);
  await r.forget('s', ['m1']); assert.equal(g.docs.size, 0);
});
test('forgetting works even when nothing was ever stored in Pinecone', async () => { await createRecall(pretend()).forget('s'); });
