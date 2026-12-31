// The Sprites connector gateway. It knows which Sprite is calling and adds the credential itself,
// so no partner key ever lives in this code or on this disk.
const LIST = process.env.COMPANION_GATEWAY ?? 'http://sprite.internal/v1/gateway/list';
const FRESH_FOR = 60_000;

export function createGateway({ store, fetch: get = fetch, listUrl = LIST } = {}) {
  let connections = [], checkedAt = 0, checking = null;

  /** Re-read at most once a minute, so a connector added later is picked up without a restart. */
  async function refresh(force = false) {
    if (!force && Date.now() - checkedAt < FRESH_FOR) return;
    checking ??= (async () => {
      try {
        const res = await get(listUrl, { signal: AbortSignal.timeout(3000) });
        if (res.ok) connections = (await res.json()).connections ?? [];
      } catch { connections = []; }   // not on a Sprite, or the gateway is down
      checkedAt = Date.now(); checking = null;
    })();
    await checking;
  }

  return {
    refresh,
    base: provider => connections.find(c => c.provider === provider)?.gateway_base_url ?? null,
    /** "live" only while the latest real call to this same connection worked. */
    proven(provider) {
      const s = store.partnerState(provider);
      return !!s.ok && s.base === this.base(provider);
    },
    note: (provider, ok) => store.savePartnerState(provider, { ...store.partnerState(provider), ok, at: Date.now(), base: connections.find(c => c.provider === provider)?.gateway_base_url }),
    async call(provider, path, init = {}, timeout = 15_000) {
      await refresh();
      const base = this.base(provider);
      if (!base) throw Object.assign(new Error(`${provider} is not connected`), { status: 0 });
      try {
        const res = await get(base + path, { ...init, signal: AbortSignal.any([AbortSignal.timeout(timeout), ...(init.signal ? [init.signal] : [])]) });
        if (!res.ok) throw Object.assign(new Error(`${provider} answered ${res.status}`), { status: res.status, body: (await res.text()).slice(0, 2000) });
        this.note(provider, true);
        return res;
      } catch (e) {
        if (!init.expectFailure && !init.signal?.aborted) this.note(provider, false);
        throw e;
      }
    },
  };
}
export const json = body => ({ method: 'POST', headers: { 'content-type': 'application/json' }, body: JSON.stringify(body) });
