// Riya (invented): a breakup, and Sundays that used to have a dinner in them.
import { addDays } from '../src/time.mjs';
import { TZ, comingSunday, message, entry, event, stamp } from './people.mjs';

export function riya(from = new Date()) {
  const target = comingSunday(from), sunday = weeks => addDays(target, -7 * weeks);
  const messages = [
    message('Sam', sunday(4), '23:41', 'I made too much pasta again. I keep cooking for two.'),
    message('Sam', addDays(sunday(3), 1), '00:38', 'Are you up? I miss our Sundays.'),
    message('Sam', sunday(2), '23:52', 'I know I said I would stop texting. Sundays are just long.'),
    message('Sam', addDays(sunday(1), 1), '00:14', 'I walked past our place today. I miss you.'),
    message('Sam', addDays(sunday(4), 2), '18:20', 'You left your blue jacket here'),
    message('Sam', addDays(sunday(4), 3), '12:05', 'I can pick it up Friday', false),
    message('Sam', addDays(sunday(2), 4), '09:30', 'Did the landlord email you too?'),
  ];
  const sleep = [], short = { [sunday(4)]: 4, [sunday(3)]: 3.5, [sunday(2)]: 3.8, [sunday(1)]: 3.6 };
  for (let i = 35; i >= 4; i--) { const day = addDays(target, -i); sleep.push({ day, hours: short[day] ?? [7.1, 6.8, 7.3, 7, 6.9, 7.2][i % 6] }); }
  const journal = [
    entry(sunday(3), '21:20', 'Sunday again. The apartment gets so quiet around seven, when we would be cooking.'),
    entry(sunday(1), '21:45', 'I was fine all week. Then Sunday evening comes and I do not know what to do with my hands.'),
  ];
  const calendar = [];
  for (let w = 9; w >= 5; w--) calendar.push(event(sunday(w), '19:00', '21:00', 'Dinner with Sam'));
  for (let w = 5; w >= 1; w--) { calendar.push(event(addDays(sunday(w), 2), '18:30', '19:30', 'Yoga')); calendar.push(event(addDays(sunday(w), 5), '19:00', '22:00', 'Team drinks')); }
  return {
    target, now: stamp(addDays(target, -3), '10:00'),
    session: { name: 'Riya', topic: 'A breakup. Some nights are harder than others.', timezone: TZ, lat: 37.77, lon: -122.42, now: stamp(addDays(target, -3), '10:00') },
    signals: {
      messages, sleep, journal, calendar, notes: [],
      playlists: [
        { id: 'pl1', name: 'Us', sharedWith: 'Sam', songs: ['Harbor Lights', 'Slow Kitchen', 'Two Spoons'] },
        { id: 'pl2', name: 'Golden hour', sharedWith: null, songs: ['Paper Kites', 'Warm Wind', 'Harbor Lights', 'Long Way Home', 'Orange Sky'] },
      ],
      places: [
        { id: 'p1', name: 'Ocean Beach', kind: 'beach', lat: 37.76, lon: -122.51, driveMinutes: 18, walkMinutes: 90 },
        { id: 'p2', name: 'Dolores Park', kind: 'park', lat: 37.76, lon: -122.43, driveMinutes: 8, walkMinutes: 15 },
      ],
      people: [
        { id: 'maya', name: 'Maya', relation: 'friend', trusted: true, lastSeen: addDays(target, -61) },
        { id: 'sam', name: 'Sam', relation: 'ex', trusted: false, lastSeen: sunday(5) },
      ],
      helps: [
        { id: 'h1', title: 'Seeing Maya', detail: 'She makes me laugh', kind: 'person' },
        { id: 'h2', title: 'Ocean Beach', detail: 'Walking by the water', kind: 'place' },
        { id: 'h3', title: 'My own music', detail: 'Golden hour playlist', kind: 'music' },
      ],
    },
  };
}
