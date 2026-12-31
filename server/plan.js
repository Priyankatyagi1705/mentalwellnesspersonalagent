// A plan is five real jobs, run one after another. The app polls for how far they have got.
import { randomUUID } from 'node:crypto';
import { pink, sunset } from './brain.js';
import { busyTimes, calendarPath, clouds, freeFrom, phrase } from './services.js';
import { clock, localHour, nextSunday } from './time.js';

const MIN = Number(process.env.STEP_MS ?? 700); // long enough to read each step
const NAMES = { sunset: 'Sunset drive', maya: 'Ask Maya to dinner', space: 'Just give me space', own: 'Make my own plan' };
export { NAMES };

export function makePlans({ store, con, trace, now }) {
  const plans = new Map();
  function create() {
    const { saved } = store.state, date = nextSunday(now()), sun = sunset(date), time = clock(localHour(sun));
    const plan = {
      id: randomUUID().slice(0, 12), sunsetAt: time, options: [], done: false,
      steps: [['calendar', 'Your evening'], ['sunset', 'Sunset'], ['music', saved.music.label], ['maya', 'Maya'], ['food', saved.food.label]].map(([id, label]) => ({ id, label, result: '', status: 'waiting', via: 'sample' })),
    };
    plans.set(plan.id, plan);
    if (plans.size > 50) plans.delete(plans.keys().next().value);
    void run(plan, date, sun, time);
    return plan;
  }

  async function run(plan, date, sun, time) {
    const jobs = {
      async calendar() {
        const path = calendarPath(con);
        if (path) try {
          const free = freeFrom(date, await busyTimes(con, path, date));
          return { result: free === null ? 'Busy this Sunday' : `Free from ${clock(free, true)}`, via: 'calendar', title: 'Looked at your evening', data: { path: con.path('google', path) } };
        } catch (e) { return { result: 'Free from 4 PM', via: 'sample', title: 'Your evening', detail: `Free from 4 PM (sample). ${e.message}` }; }
        return { result: 'Free from 4 PM', via: 'sample', title: 'Your evening', detail: con.has('google') ? 'Free from 4 PM (sample). Google gave no calendar path' : 'Free from 4 PM' };
      },
      async sunset() {
        try {
          const c = await clouds(date, sun), p = pink(c);
          return { result: `${time}, ${p[0].toLowerCase()}${p.slice(1)}`, via: 'open-meteo', title: 'Checked the sky', detail: `${time}. ${p}. Cloud low ${c.low}%, middle ${c.mid}%, high ${c.high}%` };
        } catch { return { result: time, via: 'local', title: 'Worked out sunset', detail: `${time}. No cloud forecast right now` }; }
      },
      async music() { return { result: `${store.state.saved.music.minutes} minutes, ready`, via: 'sample', title: 'Found your slow songs' }; },
      async maya() { return { result: 'Not asked yet. You send it.', via: 'local', title: 'Left Maya to you' }; },
      async food() { return { result: `Your favourite, ${store.state.saved.food.minutes} minutes away`, via: 'sample', title: 'Remembered Thai food' }; },
    };
    for (const step of plan.steps) {
      step.status = 'working';
      const t = performance.now();
      try {
        const r = await jobs[step.id](), ms = performance.now() - t;
        trace.add('step', r.title, r.detail ?? r.result, r.via, ms, { step: step.id, ...r.data });
        await new Promise((s) => setTimeout(s, Math.max(0, MIN - ms)));
        Object.assign(step, { result: r.result, via: r.via, status: 'done' });
      } catch { step.status = 'skipped'; }
    }
    const { saved, weights } = store.state;
    const detail = { sunset: `${time}, with ${saved.music.label.toLowerCase()}`, maya: 'Thai at 7? You press send.', space: 'I’ll stay quiet tonight', own: 'Your idea goes here' };
    if (con.has('claude')) {
      const t = performance.now(), path = con.path('claude', '/v1/messages');
      try { Object.assign(detail, await phrase(con, { time, music: saved.music.label })); trace.add('phrase', 'Found kinder words', detail.sunset, 'claude', performance.now() - t, { path }); }
      catch (e) { trace.add('phrase', 'Used the usual words', `Claude’s words were not used: ${e.message}`.slice(0, 90), 'local', performance.now() - t); }
    }
    const first = ['sunset', 'maya'].sort((a, b) => weights[b] - weights[a]);
    plan.options = [...first, 'space', 'own'].map((id) => ({ id, title: NAMES[id], detail: detail[id] }));
    trace.add('plan', 'The plan is ready', plan.options.slice(0, 2).map((o) => o.title).join(' or '), 'local');
    plan.done = true;
  }
  return { create, get: (id) => plans.get(id), clear: () => plans.clear() };
}
