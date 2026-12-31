// The real sky from Open-Meteo: sunset time, and the clouds at that hour. No key needed.
import { iso, at, clockAt } from '../time.mjs';

let worked = false;
export const skyStatus = () => worked ? 'live' : 'local';

/**
 * Color comes from high and mid clouds catching low light; low cloud blocks it, a bare sky stays pale.
 * It is a rule of thumb, not a forecast product, so it never claims certainty.
 */
export function pinkChance({ low, mid, high }) {
  const canvas = Math.max(bump(high), 0.8 * bump(mid));
  return +Math.min(0.9, (0.15 + 0.75 * canvas) * (1 - 0.85 * low / 100)).toFixed(2);
}
const bump = c => c <= 45 ? c / 45 : Math.max(0.2, 1 - (c - 45) / 70);

export async function getSky({ lat, lon, day, tz, fetch: get = fetch }) {
  try {
    const url = `https://api.open-meteo.com/v1/forecast?latitude=${lat.toFixed(2)}&longitude=${lon.toFixed(2)}&daily=sunset&hourly=cloud_cover_low,cloud_cover_mid,cloud_cover_high&timezone=${encodeURIComponent(tz)}&start_date=${day}&end_date=${day}`;
    const res = await get(url, { signal: AbortSignal.timeout(4000) });
    if (!res.ok) throw new Error('no forecast');
    const body = await res.json(), sunsetLocal = body.daily.sunset[0];
    const sunset = at(day, sunsetLocal.slice(11, 16), tz), hour = +sunsetLocal.slice(11, 13);
    const [low, mid, high] = ['low', 'mid', 'high'].map(l => body.hourly[`cloud_cover_${l}`][hour]);
    if ([low, mid, high].some(c => c == null)) throw new Error('no clouds');
    worked = true;
    const chance = pinkChance({ low, mid, high });
    const look = chance >= 0.55 ? 'Good chance of color' : chance >= 0.3 ? 'Some chance of color' : low > 60 ? 'Probably gray, still nice out' : 'Likely a clear, quiet sunset';
    return { sunset: iso(sunset, tz), pinkChance: chance, summary: `${look}. Sun sets at ${clockAt(sunset, tz)}.`, live: true, clouds: { low, mid, high } };
  } catch {
    const sunset = usualSunset(lat, lon, day);
    return { sunset: iso(sunset, tz), pinkChance: 0, summary: `Sun sets around ${clockAt(sunset, tz)}. No forecast yet.`, live: false };
  }
}

/** Sunset worked out from the date and place alone (the standard sunrise equation). */
export function usualSunset(lat, lon, day) {
  const rad = Math.PI / 180, n = Math.round(Date.parse(`${day}T12:00Z`) / 86_400_000 - 10957.5);
  const noon = n - lon / 360, M = (357.5291 + 0.98560028 * noon) % 360;
  const C = 1.9148 * Math.sin(M * rad) + 0.02 * Math.sin(2 * M * rad), L = (M + C + 282.9372) % 360;
  const transit = noon + 0.0053 * Math.sin(M * rad) - 0.0069 * Math.sin(2 * L * rad);
  const dec = Math.asin(Math.sin(L * rad) * Math.sin(23.44 * rad));
  const cos = (Math.sin(-0.833 * rad) - Math.sin(lat * rad) * Math.sin(dec)) / (Math.cos(lat * rad) * Math.cos(dec));
  const w = Math.acos(Math.max(-1, Math.min(1, cos))) / rad;
  return new Date((transit + w / 360 + 10957.5) * 86_400_000);
}
