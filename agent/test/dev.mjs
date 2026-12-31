// Dev (invented): Monday mornings before a meeting he dreads. Different day, hour, reason and people, so nothing can be hardcoded.
import { addDays } from '../src/time.mjs';
import { TZ, comingSunday, message, entry, event, stamp } from './people.mjs';

export function dev(from = new Date()) {
  const target = comingSunday(from), monday = weeks => addDays(target, 1 - 7 * weeks);
  const sleep = [];
  for (let i = 35; i >= 4; i--) { const day = addDays(target, -i), beforeMonday = [1, 2, 3, 4].some(w => addDays(monday(w), -1) === day); sleep.push({ day, hours: beforeMonday ? 4.5 : 7.4 }); }
  const calendar = [];
  for (let w = 6; w >= 1; w--) { calendar.push(event(monday(w), '10:00', '11:00', 'Status review')); for (const d of [-1, 1, 2, 3, 4]) calendar.push(event(addDays(monday(w), d), '18:00', '19:00', 'Football')); }
  return {
    target, now: stamp(addDays(target, -3), '10:00'),
    session: { name: 'Dev', topic: 'Work has been a lot', timezone: TZ, lat: 37.77, lon: -122.42, now: stamp(addDays(target, -3), '10:00') },
    signals: {
      messages: [
        message('Arjun', monday(4), '07:10', 'I am dreading that review again'),
        message('Arjun', monday(3), '07:25', "My stomach is in knots, can't face today"),
        message('Arjun', monday(2), '07:05', 'Overwhelmed already and it is 7'),
        message('Arjun', monday(1), '07:40', 'Dreading it. Same as last week.'),
        message('Arjun', addDays(monday(2), 2), '13:00', 'Lunch tomorrow?'),
      ],
      sleep, calendar, notes: [],
      journal: [entry(monday(3), '08:15', 'I sit in the car for ten minutes before I go in.'), entry(monday(1), '08:05', 'By Tuesday I am fine. It is only the start.')],
      playlists: [{ id: 'd1', name: 'Morning run', sharedWith: null, songs: ['First Light', 'Steady Feet'] }],
      places: [{ id: 'cafe', name: 'Corner Cafe', kind: 'cafe', lat: 37.77, lon: -122.42, driveMinutes: 3, walkMinutes: 6 }],
      people: [{ id: 'arjun', name: 'Arjun', relation: 'brother', trusted: true, lastSeen: addDays(target, -10) }],
      helps: [{ id: 'h1', title: 'Talking to Arjun', detail: 'Even five minutes', kind: 'person' }, { id: 'h2', title: 'Coffee outside', detail: 'Before anyone else is up', kind: 'food' }],
    },
  };
}
