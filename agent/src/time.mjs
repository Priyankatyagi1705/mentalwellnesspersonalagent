// Dates as the person lives them: everything is worked out in their own time zone.
export const WEEKDAYS = ['Sunday', 'Monday', 'Tuesday', 'Wednesday', 'Thursday', 'Friday', 'Saturday'];
export const weekdayName = n => WEEKDAYS[n - 1];
const MIN = 60_000, DAY = 86_400_000;

const formats = new Map();
function format(tz) {
  if (!formats.has(tz)) formats.set(tz, new Intl.DateTimeFormat('en-US', {
    timeZone: tz, hourCycle: 'h23', year: 'numeric', month: '2-digit', day: '2-digit', hour: '2-digit', minute: '2-digit', second: '2-digit',
  }));
  return formats.get(tz);
}
export function validZone(tz) { try { format(tz); return true; } catch { return false; } }

/** Local calendar parts of an instant. weekday: 1 = Sunday. */
export function local(date, tz) {
  const p = Object.fromEntries(format(tz).formatToParts(new Date(date)).map(x => [x.type, x.value]));
  const day = `${p.year}-${p.month}-${p.day}`;
  return { day, hour: +p.hour, minute: +p.minute, second: +p.second, weekday: weekdayOf(day) };
}
export const weekdayOf = day => new Date(`${day}T00:00Z`).getUTCDay() + 1;
export const addDays = (day, n) => new Date(Date.parse(`${day}T00:00Z`) + n * DAY).toISOString().slice(0, 10);
export const daysBetween = (a, b) => Math.round((Date.parse(`${b}T00:00Z`) - Date.parse(`${a}T00:00Z`)) / DAY);

/** A text at 12:40 AM on Monday belongs to Sunday night: day = Sunday, hour = 24.67. */
export function lived(date, tz) {
  const l = local(date, tz), hour = l.hour + l.minute / 60;
  if (l.hour >= 5) return { day: l.day, hour, weekday: l.weekday };
  const day = addDays(l.day, -1);
  return { day, hour: hour + 24, weekday: weekdayOf(day) };
}

/** Local day + "HH:MM" -> instant. */
export function at(day, time, tz) {
  const want = Date.parse(`${day}T${time}:00Z`);
  let guess = want;
  for (let i = 0; i < 2; i++) guess = want - offset(guess, tz);
  return new Date(guess);
}
function offset(ms, tz) {
  const l = local(ms, tz), pad = n => String(n).padStart(2, '0');
  return Date.parse(`${l.day}T${pad(l.hour)}:${pad(l.minute)}:${pad(l.second)}Z`) - Math.floor(ms / 1000) * 1000;
}
/** ISO-8601 with the person's offset, no fractions: 2027-01-03T19:00:00-08:00 */
export function iso(date, tz) {
  const ms = +new Date(date), off = offset(ms, tz), a = Math.abs(off) / MIN, pad = n => String(n).padStart(2, '0');
  return new Date(ms + off).toISOString().slice(0, 19) + (off < 0 ? '-' : '+') + pad(Math.floor(a / 60)) + ':' + pad(a % 60);
}
export function clock(hour) {
  const m = Math.round((hour % 1) * 60), h = Math.floor(hour) % 24;
  return `${h % 12 || 12}${m ? ':' + String(m).padStart(2, '0') : ''} ${h < 12 ? 'AM' : 'PM'}`;
}
export const clockAt = (date, tz) => { const l = local(date, tz); return clock(l.hour + l.minute / 60); };
export const hhmm = (date, tz) => { const l = local(date, tz); return `${String(l.hour).padStart(2, '0')}:${String(l.minute).padStart(2, '0')}`; };
export const toHours = time => { const [h, m] = time.split(':').map(Number); return h + m / 60; };

/** The next day this hard window comes round, today included while there is still time before it ends. */
export function nextWindow(insight, now, tz) {
  const l = local(now, tz);
  let ahead = (insight.weekday - l.weekday + 7) % 7;
  if (ahead === 0 && l.hour >= insight.endHour - 1) ahead = 7;
  return { day: addDays(l.day, ahead), ahead };
}

/** "3.5 to 4", or just "4.5" when they are all the same. */
export const span = xs => { const low = Math.min(...xs), high = Math.max(...xs); return low === high ? `${low}` : `${low} to ${high}`; };
