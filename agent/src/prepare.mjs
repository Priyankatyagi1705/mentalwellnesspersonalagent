// Run every day by a Sprites automation, which wakes the Sprite for it: node agent/src/prepare.mjs
// Prepares options up to three days ahead, so there is time to ask someone.
import { createApp } from './app.mjs';
import { sessionNow } from './companion.mjs';
import { nextWindow } from './time.mjs';

export const AHEAD = 3;

export async function prepareAll(app) {
  let prepared = 0, skipped = 0;
  for (const id of app.store.sessionIds()) {
    const s = app.store.session(id);
    if (!s?.insight) { skipped++; continue; }
    const next = nextWindow(s.insight, sessionNow(s), s.timezone);
    if (next.ahead > AHEAD || s.quietDay === next.day || app.store.latestPlan(id)?.plan.day === next.day) { skipped++; continue; }
    if (await app.companion.plan(id, () => {}, { by: 'automation' })) prepared++; else skipped++;
  }
  return { prepared, skipped };
}

if (import.meta.main) {
  const app = createApp();
  const { prepared, skipped } = await prepareAll(app);
  console.log(`prepared ${prepared}, skipped ${skipped}`);
  app.store.close();
}
