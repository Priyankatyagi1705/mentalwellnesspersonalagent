// Small time-zone helpers. Everything Ria sees is San Francisco time.
export const TZ = 'America/Los_Angeles';
const fmt = new Intl.DateTimeFormat('en-US', { timeZone: TZ, hourCycle: 'h23', year: 'numeric', month: '2-digit', day: '2-digit', hour: '2-digit', minute: '2-digit', second: '2-digit' });
const parts = (d) => Object.fromEntries(fmt.formatToParts(d).map((p) => [p.type, Number(p.value)]));
export const DAYS = ['Sunday', 'Monday', 'Tuesday', 'Wednesday', 'Thursday', 'Friday', 'Saturday'];

/** Local calendar date of an instant, as YYYY-MM-DD. */
export function localDate(d) {
  const p = parts(d);
  return `${p.year}-${String(p.month).padStart(2, '0')}-${String(p.day).padStart(2, '0')}`;
}
export function localHour(d) { const p = parts(d); return p.hour + p.minute / 60; }
export const weekday = (date) => new Date(date + 'T12:00:00Z').getUTCDay();
export const addDays = (date, n) => new Date(Date.parse(date + 'T12:00:00Z') + n * 864e5).toISOString().slice(0, 10);

/** Local wall time (hour may be over 24) to an instant. */
export function at(date, hour) {
  const want = Date.parse(date + 'T00:00:00Z') + Math.round(hour * 60) * 6e4;
  let t = want;
  for (let i = 0; i < 2; i++) {
    const p = parts(new Date(t));
    t += want - Date.UTC(p.year, p.month - 1, p.day, p.hour, p.minute, p.second);
  }
  return new Date(t);
}
/** 25.8 becomes "1:48 AM"; a whole hour with short=true becomes "8 PM". */
export function clock(hour, short = false) {
  const m = Math.round(hour * 60), h = Math.floor(m / 60) % 24, min = m % 60;
  return `${h % 12 || 12}${short && !min ? '' : ':' + String(min).padStart(2, '0')} ${h < 12 ? 'AM' : 'PM'}`;
}
/** The evening a moment belongs to: anything before 5 AM still counts as the night before. */
export const eveningOf = (iso) => localDate(new Date(Date.parse(iso) - 5 * 36e5));
/** The last Sunday whose night is over. */
export function lastSunday(now = new Date()) {
  const today = localDate(now), w = weekday(today);
  return addDays(today, w === 0 ? -7 : -w);
}
/** This Sunday; on a Sunday, today. */
export function nextSunday(now = new Date()) {
  const today = localDate(now);
  return addDays(today, (7 - weekday(today)) % 7);
}
