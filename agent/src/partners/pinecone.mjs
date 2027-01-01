// Finds past moments that feel like this one. Pinecone embeds the text itself (integrated embedding, Documents API),
// one namespace per session. Without the connector, a small word-overlap search on the Sprite does the same job.
import { json } from './gateway.mjs';

const INDEX = 'companion-moments', VERSION = { 'x-pinecone-api-version': '2026-10' };
const STOP = new Set('a an and are as at be been but by for from had has have he her him his i if in is it its just me my not of on or our she so that the their them then there they this to up was we were what when with you your'.split(' '));

const words = text => (text.toLowerCase().match(/[a-z']{3,}/g) ?? []).filter(w => !STOP.has(w)).map(w => w.replace(/(ing|ed|s)$/, ''));
function overlap(query, text) {
  const a = new Set(words(query)), b = new Set(words(text));
  return [...a].filter(w => b.has(w)).length / Math.sqrt((a.size || 1) * (b.size || 1));
}
export const similarLocally = (moments, query, k) => moments.map(m => ({ ...m, score: overlap(query, m.text) })).filter(m => m.score > 0).sort((a, b) => b.score - a.score).slice(0, k);

export function createRecall(gateway) {
  let ready = null;
  const request = (path, body, extra) => {
    const init = body ? json(body) : { method: 'GET' };
    return gateway.call('pinecone', path, { ...init, ...extra, headers: { ...init.headers, ...VERSION } });
  };
  async function ensureIndex() {
    const list = await (await request('/indexes')).json();
    let index = list.indexes?.find(i => i.name === INDEX);
    // Only the field being searched is declared. Pinecone refuses plain labels here and indexes them by itself on upsert.
    if (!index) await request('/indexes', { name: INDEX, schema: { fields: { text: { type: 'string', embed: {} } } } });
    for (let i = 0; i < 20 && !index?.status?.ready; i++) {
      await new Promise(r => setTimeout(r, 1500));
      index = await (await request(`/indexes/${INDEX}`)).json();
    }
    if (!index?.status?.ready) throw new Error('index not ready');
  }
  const space = session => `/indexes/${INDEX}/namespaces/${session}`;
  return {
    /** moments: [{ id, kind, day, text }] */
    async save(session, moments) {
      await gateway.refresh();
      if (!gateway.base('pinecone') || !moments.length) return false;
      ready ??= ensureIndex().catch(e => { ready = null; console.error('pinecone index:', e.status ?? '', (e.body ?? e.message).slice(0, 300)); throw e; });   // Pinecone's own words, never the person's
      await ready;
      for (let i = 0; i < moments.length; i += 96)
        await request(`${space(session)}/documents/upsert`, { documents: moments.slice(i, i + 96).map(m => ({ _id: m.id, text: m.text, kind: m.kind, day: m.day })) });
      return true;
    },
    async search(session, moments, query, k = 3) {
      if (gateway.base('pinecone') && gateway.proven('pinecone')) try {
        const res = await request(`${space(session)}/documents/search`, { top_k: k, score_by: [{ type: 'embed', fields: ['text'], query }], include_fields: ['kind'] });
        const body = await res.json(), hits = body.matches ?? [];
        // Only moments we still hold are returned: a vector never brings back something that was forgotten.
        const found = hits.map(h => { const m = moments.find(m => m.id === (h._id ?? h.id)); return m && { ...m, score: h._score ?? h.score }; }).filter(Boolean);
        if (found.length) return { by: 'pinecone', found };
      } catch { /* fall through to the local search */ }
      return { by: 'local', found: similarLocally(moments, query, k) };
    },
    async forget(session, ids) {
      await gateway.refresh();
      if (!gateway.base('pinecone')) return;
      try { await request(`${space(session)}/documents/delete`, ids ? { ids } : { delete_all: true }, { expectFailure: true }); }
      catch (e) { if (e.status !== 404) throw e; }   // nothing was ever stored there, so there is nothing left to forget
    },
    status: () => gateway.base('pinecone') && gateway.proven('pinecone') ? 'live' : 'local',
  };
}
