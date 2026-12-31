// A stand-in for the Sprites gateway, its providers and Open-Meteo. Used by the tests and by demo.js. Not real services.
import { createServer } from 'node:http';
import { tokens } from '../brain.js';
const wait = (ms) => new Promise((r) => setTimeout(r, ms));
function vector(text) { // words hashed into 1024 numbers, so alike notes really do score higher
  const v = new Array(1024).fill(0.004);
  for (const w of new Set(tokens(text))) { let h = 7; for (const c of w) h = (h * 31 + c.charCodeAt(0)) % 1024; v[h] += 1; }
  return v;
}
const cos = (a, b) => { let d = 0, x = 0, y = 0; for (let i = 0; i < a.length; i++) { d += a[i] * b[i]; x += a[i] ** 2; y += b[i] ** 2; } return d / Math.sqrt(x * y); };

export async function mock({ slow = 0, providers = ['deepgram', 'pinecone', 'anthropic', 'box', 'google_workspace'] } = {}) {
  const m = { calls: [], fail: {}, providers, transcript: 'I’m fine. I just keep reading his old texts again.', phrases: null, index: null, vectors: new Map(), shape: 'connections', clouds: { low: 12, mid: 44, high: 61 } };
  const server = createServer(async (req, res) => {
    const bits = []; for await (const b of req) bits.push(b);
    const raw = Buffer.concat(bits), url = new URL(req.url, 'http://x'), send = (code, body) => { res.writeHead(code, { 'Content-Type': 'application/json' }); res.end(JSON.stringify(body)); };
    if (url.pathname === '/v1/forecast') {
      m.calls.push({ to: 'open-meteo', path: req.url }); await wait(slow && 190);
      if (m.fail.meteo) return send(500, {});
      const d = url.searchParams.get('start_date'), all = (x) => Array(24).fill(x);
      return send(200, { hourly: { time: Array.from({ length: 24 }, (_, i) => `${d}T${String(i).padStart(2, '0')}:00`), cloud_cover_low: all(m.clouds.low), cloud_cover_mid: all(m.clouds.mid), cloud_cover_high: all(m.clouds.high) } });
    }
    if (url.pathname === '/v1/gateway/list') {
      if (m.fail.list) return send(500, {});
      const c = m.providers.map((p) => ({ id: 'conn_' + p.slice(0, 4), provider: p, gateway_base_url: `${m.gateway}/${p}/conn_${p.slice(0, 4)}`, usage_snippet: p.startsWith('google') ? `curl ${m.gateway}/${p}/conn_goog/calendar/mcp/v1 -d '{}'` : '' }));
      return send(200, m.shape === 'array' ? c : { [m.shape]: c, restricted: [{ provider: 'slack' }], available: [{ provider: 'github' }] });
    }
    const [, provider, path] = /^\/v1\/gateway\/([^/]+)\/[^/]+(\/.*)$/.exec(url.pathname) ?? [];
    let json = null; try { json = JSON.parse(raw); } catch { /* audio */ }
    m.calls.push({ to: provider, path, query: url.search, method: req.method, headers: req.headers, json, bytes: raw.length });
    if (m.fail[provider]) return send(m.fail[provider], { error: 'mock failure' });
    if (provider === 'deepgram') { await wait(slow && 640); return send(200, { metadata: { duration: 4.2 }, results: { channels: [{ alternatives: [{ transcript: m.transcript }] }] } }); }
    if (provider === 'box') return path === '/2.0/files/content' ? (m.boxed = raw.toString(), send(201, { entries: [{ id: '777' }] })) : send(404, {});
    if (provider === 'anthropic') {
      await wait(slow && 820);
      return send(200, { content: [{ type: 'thinking', thinking: '' }, { type: 'text', text: m.phrases ?? JSON.stringify({ sunset: `${/\d+:\d\d PM/.exec(json.messages[0].content)[0]}, songs on, windows down`, space: 'The night is all yours', own: 'Surprise me with your idea' }) }] });
    }
    if (provider === 'google_workspace') {
      await wait(slow && 310);
      const d = json.params.arguments.startTime.slice(0, 10);
      res.writeHead(200, { 'Content-Type': 'text/event-stream' });
      return res.end(`event: message\ndata: ${JSON.stringify({ jsonrpc: '2.0', id: 1, result: { content: [{ type: 'text', text: JSON.stringify({ events: m.events?.(d) ?? [] }) }] } })}\n\n`);
    }
    if (provider === 'pinecone') {
      await wait(slow && (path === '/embed' ? 210 : 90));
      if (path === '/embed') return send(200, { model: json.model, data: json.inputs.map((i) => ({ values: vector(i.text) })) });
      if (path === '/indexes' && req.method === 'POST') { m.index = { name: json.name, dimension: json.dimension, polls: 0 }; return send(201, { ...m.index, status: { ready: false } }); }
      if (!m.index) return send(404, { error: { code: 'NOT_FOUND' } });
      if (/^\/indexes\/[^/]+$/.test(path)) return send(200, { ...m.index, status: { ready: ++m.index.polls > 1 } });
      if (path.endsWith('/vectors/upsert')) { for (const v of json.vectors) m.vectors.set(v.id, v.values); return send(200, { upsertedCount: json.vectors.length }); }
      if (path.endsWith('/vectors/delete')) { for (const id of json.ids) m.vectors.delete(id); return send(200, {}); }
      if (path.endsWith('/query')) return send(200, { matches: [...m.vectors].map(([id, v]) => ({ id, score: cos(v, json.vector ?? m.vectors.get(json.id)) })).sort((a, b) => b.score - a.score).slice(0, json.topK) });
    }
    send(404, {});
  });
  await new Promise((r) => server.listen(0, '127.0.0.1', r));
  m.base = `http://127.0.0.1:${server.address().port}`; m.gateway = m.base + '/v1/gateway';
  m.close = () => { server.closeAllConnections(); return new Promise((r) => server.close(r)); };
  return m;
}
