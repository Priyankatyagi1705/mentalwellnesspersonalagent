import { Platform } from 'react-native';
import * as DocumentPicker from 'expo-document-picker';
import { unzipSync, strFromU8 } from 'fflate';

export interface Line { at: Date; who: string; text: string }
/** One shared chat, read on the phone. `sent` holds only what the user wrote. */
export interface Chat { name: string; sent: { at: Date; text: string }[]; sample: boolean }

const HEAD = /^\[?(\d{1,4})[./-](\d{1,2})[./-](\d{2,4}),? (\d{1,2}):(\d{2})(?::\d{2})? ?([AaPp]\.?[Mm]\.?)?\]?(?: -)? ([^:]{1,60}): (.*)$/;
/** Reads a WhatsApp "Export chat" text file, from iPhone or Android, in day-first or month-first order. */
export function parseChat(raw: string): Line[] {
  const rows = raw.replace(/[\u200e\u200f\u202a-\u202e\ufeff]/g, '').replace(/[\u202f\u00a0]/g, ' ').split(/\r?\n/);
  const heads = rows.map((r) => HEAD.exec(r));
  const dayFirst = heads.some((h) => h && h[1].length < 4 && +h[1] > 12);
  const out: Line[] = [];
  rows.forEach((r, i) => {
    const h = heads[i];
    if (!h) { if (/^\[?\d{1,4}[./-]\d{1,2}[./-]\d{2,4},? \d{1,2}:\d{2}/.test(r)) return; if (out.length && r.trim()) out[out.length - 1].text += '\n' + r; return; }
    const iso = h[1].length === 4;
    const y = iso ? +h[1] : +h[3] < 100 ? 2000 + +h[3] : +h[3], m = iso ? +h[2] : dayFirst ? +h[2] : +h[1], d = iso ? +h[3] : dayFirst ? +h[1] : +h[2];
    let hr = +h[4];
    if (h[6]) hr = (hr % 12) + (/p/i.test(h[6]) ? 12 : 0);
    const at = new Date(y, m - 1, d, hr, +h[5]);
    if (!isNaN(+at) && m <= 12) out.push({ at, who: h[7].trim(), text: h[8] });
  });
  return out;
}
export const people = (l: Line[]) => [...new Set(l.map((x) => x.who))].slice(0, 12);

async function bytes(uri: string): Promise<Uint8Array> {
  if (Platform.OS === 'web') return new Uint8Array(await (await fetch(uri)).arrayBuffer());
  const { File } = await import('expo-file-system');
  return new File(uri).bytes();
}
/** Opens the file picker. null when cancelled; an empty list when the file isn't a chat. */
export async function pickChat(): Promise<Line[] | null> {
  const r = await DocumentPicker.getDocumentAsync({ type: ['text/plain', 'application/zip', 'public.zip-archive'], copyToCacheDirectory: true });
  const f = r.canceled ? null : r.assets?.[0];
  if (!f) return null;
  if ((f.size ?? 0) > 60e6) return [];
  let b = await bytes(f.uri);
  if (b[0] === 0x50 && b[1] === 0x4b) {
    const z = unzipSync(b, { filter: (x) => x.name.endsWith('.txt') });
    const t = Object.values(z)[0];
    if (!t) return [];
    b = t;
  }
  return parseChat(strFromU8(b));
}

/** Night a late message belongs to: before 5 AM counts as the evening before. */
export const nightOf = (d: Date) => { const n = new Date(d); if (n.getHours() < 5) n.setDate(n.getDate() - 1); return n; };
export const isLate = (d: Date) => d.getHours() >= 23 || d.getHours() < 5;

const sundays = () => { const d = new Date(); d.setHours(0, 0, 0, 0); d.setDate(d.getDate() - (d.getDay() || 7)); return [3, 2, 1, 0].map((w) => { const x = new Date(d); x.setDate(d.getDate() - 7 * w); return x; }); };
const at = (d: Date, h: number, m: number) => { const x = new Date(d); x.setHours(h, m); return x; };
export const SAMPLE_CHAT: Chat = (() => {
  const [a, b, c, d] = sundays();
  return { name: 'Sam', sample: true, sent: [
    { at: at(a, 23, 52), text: 'are you awake' }, { at: at(b, 24, 20), text: 'I made the pasta. it was bad lol' },
    { at: at(c, 23, 41), text: 'I don’t get how you’re fine' }, { at: at(d, 25, 4), text: 'I miss Sundays' },
  ] };
})();
