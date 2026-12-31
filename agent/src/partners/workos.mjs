// Sign in with WorkOS AuthKit. The app sends the access token; we check its signature, issuer, app and expiry.
import { createPublicKey, verify } from 'node:crypto';

export function createIdentity({ clientId = process.env.WORKOS_CLIENT_ID, fetch: get = fetch } = {}) {
  let keys = [], loadedAt = 0, worked = false;
  const issuer = `https://api.workos.com/user_management/${clientId}`;
  const part = s => JSON.parse(Buffer.from(s, 'base64url'));
  async function key(kid) {
    if (!keys.some(k => k.kid === kid) && Date.now() - loadedAt > 30_000) {
      loadedAt = Date.now();
      const res = await get(`https://api.workos.com/sso/jwks/${clientId}`, { signal: AbortSignal.timeout(5000) });
      if (res.ok) keys = (await res.json()).keys ?? [];
    }
    return keys.find(k => k.kid === kid);
  }
  return {
    enabled: !!clientId,
    /** The WorkOS user id, or null when the token is not valid for this app. */
    async user(token) {
      if (!clientId || !token) return null;
      try {
        const [h, p, s] = token.split('.'), head = part(h), claims = part(p), jwk = await key(head.kid);
        if (head.alg !== 'RS256' || jwk?.kty !== 'RSA') return null;
        if (!verify('RSA-SHA256', Buffer.from(`${h}.${p}`), createPublicKey({ key: jwk, format: 'jwk' }), Buffer.from(s, 'base64url'))) return null;
        if (claims.iss !== issuer || (claims.client_id && claims.client_id !== clientId) || !(claims.exp * 1000 > Date.now()) || !claims.sub) return null;
        worked = true;
        return claims.sub;
      } catch { return null; }
    },
    status: () => clientId && worked ? 'live' : 'off',
  };
}
