/**
 * Sprites connectors. Companion holds no API keys: it calls Fly's gateway, which recognises this Sprite and adds the key.
 * Sprites 2:  http://sprite.internal/v1/gateway/<provider>/<connection_id>/<path>
 * Sprites 1:  https://api.sprites.dev/v1/gateway/<provider>/<connection_id>/<path>
 * Docs: https://docs.fly.io/sprites/sprites-2/connectors
 */
const BASES = ['http://sprite.internal/v1/gateway', 'https://api.sprites.dev/v1/gateway'];
const KINDS = {
  deepgram: /deepgram/i,
  pinecone: /pinecone/i,
  claude: /anthropic|\bclaude/i,
  box: /^box$|\bbox\b/i,
  google: /google[_\s-]?(workspace|calendar)|\bgcal\b/i,
};
const list = (x) => (Array.isArray(x) ? x.filter((c) => c && typeof c === 'object') : x && typeof x === 'object' ? Object.entries(x).map(([k, v]) => (v && typeof v === 'object' ? { provider: k, ...v } : null)).filter(Boolean) : []);
const str = (x) => (typeof x === 'string' ? x : '');

/** The list's exact fields are not fully documented, so accept the likely shapes. Restricted and available ones are never used. */
export function readList(body, base) {
  const raw = Array.isArray(body) ? body : body?.connections ?? body?.connected ?? body?.connectors ?? body?.data ?? body?.providers ?? [];
  const found = {};
  const flat = list(raw).flatMap((c) => (Array.isArray(c.connections) ? c.connections.map((x) => ({ provider: c.provider ?? c.name, ...x })) : [c]));
  for (const c of flat) {
    if (['restricted', 'available', 'none'].includes(c.match ?? c.status)) continue;
    const provider = str(c.provider) || str(c.provider_key) || str(c.slug), id = str(c.id) || str(c.connection_id), snippet = str(c.usage_snippet);
    let url = str(c.gateway_base_url) || str(c.base_url);
    if (!url && provider && id) url = `${base}/${encodeURIComponent(provider)}/${encodeURIComponent(id)}`;
    url = url.replace(/\/+$/, '');
    if (!url.startsWith(base + '/')) continue; // only ever talk to the gateway that answered
    const label = [provider, str(c.name), str(c.provider_account_name), url].join(' ');
    const kind = Object.keys(KINDS).find((k) => KINDS[k].test(provider)) ?? Object.keys(KINDS).find((k) => KINDS[k].test(label));
    if (kind && !found[kind]) found[kind] = { kind, provider: provider || kind, url, snippet };
  }
  return found;
}

export class Connectors {
  constructor({ trace, log = console.log, bases, every = 30000, onChange } = {}) {
    const own = process.env.SPRITES_GATEWAY; // for tests and local demos only
    this.bases = bases ?? (own ? [own.replace(/\/+$/, '')] : BASES);
    this.trace = trace; this.log = log; this.every = every; this.onChange = onChange;
    this.found = {}; this.reached = null; this.seen = null;
  }
  async start() { await this.refresh(); this.timer = setInterval(() => void this.refresh(), this.every); this.timer.unref(); }
  stop() { clearInterval(this.timer); }
  has(kind) { return Boolean(this.found[kind]); }
  /** True only when the real in-Sprite gateway answered. */
  get onSprite() { return BASES.includes(this.reached); }

  async refresh() {
    let why = '';
    for (const base of this.bases) {
      try {
        const r = await fetch(base + '/list', { signal: AbortSignal.timeout(4000), redirect: 'error' });
        if (!r.ok) { why = `the gateway answered ${r.status}`; await r.body?.cancel(); continue; }
        const body = await r.json();
        this.found = readList(body, base); this.reached = base;
        const blocked = list(body?.restricted).map((c) => str(c.provider) || str(c.name)).filter(Boolean);
        this.tell(Object.keys(this.found), blocked);
        return;
      } catch (e) { why = e.name === 'TimeoutError' ? 'the gateway did not answer' : 'no gateway here'; }
    }
    // One bad poll should not switch everything off, so keep the last good list until three fail in a row.
    this.misses = (this.misses ?? 0) + 1;
    if (this.misses >= 3 || !this.reached) { this.found = {}; this.reached = null; this.tell([], [], why); }
  }
  tell(names, blocked, why = '') {
    if (!why) this.misses = 0;
    const key = names.join() + '|' + blocked.join() + '|' + why;
    if (key === this.seen) return;
    this.seen = key;
    this.log(`connectors: ${names.length ? names.map((k) => `${k} (${this.found[k].provider})`).join(', ') : 'none found'}${blocked.length ? `; not allowed for this Sprite: ${blocked.join(', ')}` : ''}${why ? `; ${why}` : ''}`);
    this.onChange?.(names);
  }

  /** One call through the gateway. Throws with a short, key-free reason. */
  async call(kind, path, { method = 'POST', headers = {}, body, json, timeout = 6000, retry = 0 } = {}) {
    const c = this.found[kind];
    if (!c) throw new Error(`${kind} is not connected`);
    const init = { method, headers: { ...headers }, redirect: 'error' };
    if (json !== undefined) { init.headers['Content-Type'] = 'application/json'; init.body = JSON.stringify(json); } else if (body) init.body = body;
    for (let i = 0; ; i++) {
      const r = await fetch(c.url + path, { ...init, signal: AbortSignal.timeout(timeout) });
      if (r.ok) return r;
      await r.body?.cancel();
      if (i < retry && (r.status === 429 || r.status >= 500)) { await new Promise((s) => setTimeout(s, 250)); continue; }
      const err = new Error(`${kind} answered ${r.status}`); err.status = r.status; throw err;
    }
  }
  /** The path shown to people: provider and route, with the connection id hidden. */
  path(kind, path) { const c = this.found[kind]; return c ? `/v1/gateway/${c.provider}/…${path.split('?')[0]}` : ''; }
}
