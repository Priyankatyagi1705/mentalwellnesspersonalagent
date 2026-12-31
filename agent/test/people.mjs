// Shared by the two invented people: dates always relative to the coming Sunday.
import { addDays, at, iso, local } from '../src/time.mjs';

export const TZ = 'America/Los_Angeles';
export function comingSunday(from = new Date(), tz = TZ) {
  const l = local(from, tz);
  return addDays(l.day, (8 - l.weekday) % 7 || 7);
}
let n = 0;
export const id = p => `${p}${++n}`;
export const stamp = (day, time) => iso(at(day, time, TZ), TZ);
export const message = (chat, day, time, text, fromMe = true) => ({ id: id('m'), at: stamp(day, time), chat, fromMe, text });
export const entry = (day, time, text) => ({ id: id('j'), at: stamp(day, time), text });
export const event = (day, from, to, title) => ({ id: id('c'), start: stamp(day, from), end: stamp(day, to), title });
