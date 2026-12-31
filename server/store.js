// State lives in one JSON file. The history in it is made up, and marked so.
import { mkdirSync, readFileSync, renameSync, writeFileSync } from 'node:fs';
import { dirname } from 'node:path';
import { addDays, at, lastSunday, weekday } from './time.js';

const jitter = (i, spread) => (((i * 7919 + 13) % 101) / 100 - 0.5) * spread; // same history every time

export function seed(now = new Date()) {
  const end = lastSunday(now), start = addDays(end, -41), nights = [], sundays = [];
  // The last four Sundays are the hard ones. The two before them had plans.
  const hard = [null, null, [25.8, 3.9], [26.1, 3.6], [25.6, 4.2], [26.23, 3.4]];
  const plans = { 3: 'Yoga', 5: 'Lunch with Priya', 10: 'Yoga', 11: 'Team drinks', 17: 'Yoga', 19: 'Film with Maya', 24: 'Yoga', 26: 'Maya’s birthday', 31: 'Yoga', 32: 'Team dinner', 38: 'Yoga', 39: 'Gallery night' };
  for (let i = 0; i < 42; i++) {
    const date = addDays(start, i), sun = weekday(date) === 0, h = sun ? hard[sundays.push(date) - 1] : null;
    nights.push({ date, asleep: h ? h[0] : 23.4 + jitter(i, 1), slept: h ? h[1] : i === 24 ? 5.3 : Math.round((7 + jitter(i * 3 + 1, 1.2)) * 10) / 10, evening: sun && !h ? 'Dinner with Sam' : plans[i] ?? null, sample: true });
  }
  const n = (id, date, hour, text) => ({ id, at: at(date, hour).toISOString(), text, sample: true });
  const [s1, s2, s3, s4] = sundays.slice(2);
  const notes = [
    n('s-sun1', s1, 22.7, 'Scrolling through our old texts again. I should really sleep.'),
    n('s-sun3', s3, 20.4, 'Sundays were our thing. Now I just sit there and read his old texts.'),
    n('s-sun4', s4, 23.2, 'Kept reading the old texts from last summer.'),
    n('s-tue', addDays(s1, 2), 18.5, 'Yoga was good. My shoulders finally let go.'),
    n('s-wed', addDays(s1, 3), 19.1, 'The demo went well and Priya brought cake.'),
    n('s-fri', addDays(s2, 5), 21.0, 'Made my grandmother’s dal. Too much salt, still great.'),
    n('s-thu', addDays(s2, 4), 8.6, 'Rain on the way in. Forgot my umbrella.'),
    n('s-sat', addDays(s3, 6), 11.3, 'Found the best coffee near Dolores Park.'),
  ];
  // Only when Ria wrote to Sam. The words never reach the agent.
  const chat = { name: 'Sam', sample: true, times: [[s1, 23.87], [s1, 24.7], [s2, 24.33], [s3, 23.4], [s4, 23.2], [s4, 24.1], [s4, 25.2], [addDays(start, 24), 23.3], [addDays(start, 8), 23.1],
    [addDays(start, 2), 12.5], [addDays(start, 6), 18.2], [addDays(start, 13), 17.5], [addDays(s2, 2), 13.1]].map(([d, h]) => at(d, h).toISOString()) };
  const m = (id, date, text) => ({ id, at: at(date, 20.5).toISOString(), text, sample: true });
  // Eleven, so the first good evening Ria keeps is the twelfth and finishes the face in the sky.
  const moments = [
    [2, 'Maya laughed so hard she cried'], [5, 'Pink sky all the way home'], [9, 'Found a new bakery'], [12, 'Sang in the car with the windows down'],
    [16, 'Best Thai noodles yet'], [19, 'Fairy lights finally up'], [23, 'Danced while the kettle boiled'], [26, 'Maya cried at her birthday song'],
    [30, 'Mum called with good news'], [33, 'Hot chocolate on the steps'], [37, 'Finished the book in one go'],
  ].map(([d, text], i) => m(`m${i + 1}`, addDays(start, d), text));
  return {
    version: 2, about: 'Sample data for a made-up person, Ria. Not a real history.', anchor: end,
    nights, notes, chat, moments, feedback: [],
    saved: { sample: true, music: { label: 'Your slow songs', minutes: 40 }, food: { label: 'Thai food', minutes: 10 } },
    // tried / helped counts from earlier sample weeks; weights decide which idea goes first
    tries: { sunset: { tried: 1, helped: 1 }, maya: { tried: 2, helped: 1 }, home: { tried: 2, helped: 0 } },
    weights: { sunset: 1.1, maya: 1, space: 0.5, own: 0.5 },
  };
}

export class Store {
  constructor(file, now = () => new Date()) {
    this.file = file; this.now = now;
    try { this.state = JSON.parse(readFileSync(file, 'utf8')); if (this.state.version !== 2 || !Array.isArray(this.state.notes)) throw new Error('old'); }
    catch { this.reset(); }
    this.fresh();
  }
  /** Keep the sample weeks ending last Sunday, however long the server has been up. Ria's own additions stay. */
  fresh() {
    if (this.state.anchor === lastSunday(this.now())) return;
    const s = seed(this.now()), old = this.state, own = (a) => a.filter((x) => !x.sample);
    this.state = { ...old, anchor: s.anchor, nights: s.nights, chat: old.chat.sample ? s.chat : old.chat, notes: [...s.notes, ...own(old.notes)], moments: [...s.moments, ...own(old.moments)] };
    this.save();
  }
  reset() { this.state = seed(this.now()); this.save(); }
  save() {
    mkdirSync(dirname(this.file), { recursive: true });
    const tmp = this.file + '.tmp';
    writeFileSync(tmp, JSON.stringify(this.state, null, 1), { mode: 0o600 });
    renameSync(tmp, this.file);
  }
}
