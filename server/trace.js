// What Companion did, for the judges' page. Holds a short preview at most, never a full note, never a key.
const MAX = 400;
export class Trace {
  constructor() { this.events = []; this.n = 0; this.boot = Date.now().toString(36); }
  add(kind, title, detail, via, ms = 0, data = {}) {
    const e = { n: ++this.n, t: new Date().toISOString(), kind, title, detail: String(detail ?? '').slice(0, 160), via, ms: Math.round(ms), data };
    this.events.push(e);
    if (this.events.length > MAX) this.events.shift();
    return e;
  }
  since(n) { return { events: this.events.filter((e) => e.n > n), last: this.n, boot: this.boot }; }
  clear() { this.events = []; }
}
export const preview = (t, n = 42) => (t.length <= n ? t : t.slice(0, n).replace(/\s+\S*$/, '') + '…');
