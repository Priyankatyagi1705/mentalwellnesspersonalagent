// Runs an invented person against the deployed Sprite: node test/e2e.mjs [riya|dev] [--record]
// Deletes the session at the end. Uses the URL and key deploy.sh saved.
import { readFileSync, writeFileSync } from 'node:fs';
const { baseURL, key } = JSON.parse(readFileSync(new URL('../../ios/Companion/App/Secrets.local.json', import.meta.url)));
const who = process.argv[2] === 'dev' ? 'dev' : 'riya', record = process.argv.includes('--record');
const person = (await import(`./${who}.mjs`))[who]();
const began = Date.now() - 2000, headers = { 'x-companion-key': key, 'content-type': 'application/json' };
const call = async (method, path, body) => (await fetch(baseURL + path, { method, headers, body: body && JSON.stringify(body) })).json();

async function stream(name, path, body) {
  const started = Date.now(), res = await fetch(baseURL + path, { method: 'POST', headers, body: JSON.stringify(body) }), events = [];
  let text = '', rest = '';
  for await (const part of res.body.pipeThrough(new TextDecoderStream())) {
    text += part; rest += part;
    const lines = rest.split('\n'); rest = lines.pop();
    for (const line of lines) { const e = JSON.parse(line); events.push(e); console.log(`  ${((Date.now() - started) / 1000).toFixed(1).padStart(5)}s ${e.type} ${e.step ? `[${e.step.source}] ${e.step.title} - ${e.step.detail}` : e.type === 'done' ? '' : JSON.stringify(e[e.type] ?? e.text ?? e.message)}`); }
  }
  console.log(`${name}: ${((Date.now() - started) / 1000).toFixed(1)}s\n`);
  const byModel = !text.includes('built-in rules'); console.log(`${name}: written by ${byModel ? 'the model' : 'the built-in rules'}`);
  if (record && byModel) writeFileSync(new URL(`./recorded/${name}.ndjson`, import.meta.url), text);
  return events;
}
const { sessionId } = await call('POST', '/v1/session', person.session);
try {
  console.log(await call('POST', '/v1/signals', { sessionId, signals: person.signals }));
  const insight = (await stream('understand', '/v1/understand', { sessionId })).find(e => e.insight)?.insight;
  if (process.argv.includes('--all')) await stream('feedback', '/v1/insight/feedback', { sessionId, insightId: insight.id, verdict: 'right' });
  const plan = (await stream('plan', '/v1/plan', { sessionId })).find(e => e.plan)?.plan;
  const times = p => p?.items.map(i => `${i.at.slice(11, 16)} ${i.title}`).join(' | ') ?? 'unchanged';
  const walk = plan?.items.find(i => i.kind === 'walk'), say = process.env.SAY ?? (walk ? `Can we start the walk at ${walk.at.slice(11, 16) === '16:00' ? '3:30' : '4'}?` : 'Can we start the first one a little later?');
  const moved = (await stream('talk', `/v1/talk?sessionId=${sessionId}&context=plan`, { text: say })).find(e => e.plan)?.plan;
  console.log(`ASKED: ${say}\nBEFORE: ${times(plan)}\nAFTER:  ${times(moved)}`);
  if (process.argv.includes('--all')) {
    await stream('listen', `/v1/talk?sessionId=${sessionId}&context=home`, { text: 'Today was hard because I walked past our old place.' });
    const latest = await call('GET', `/v1/plan/latest?sessionId=${sessionId}`), now = latest.plan;
    if (now.message) console.log(await call('POST', '/v1/plan/message', { sessionId, planId: now.id, approved: true, text: now.message.text }));
    console.log(await call('POST', '/v1/plan/choose', { sessionId, planId: now.id, picked: [now.items[0].id], space: false }));
    console.log(JSON.stringify(await call('POST', '/v1/checkin', { sessionId, planId: now.id, feeling: 'better' })));
    console.log((await call('POST', '/v1/keepsake', { sessionId, planId: now.id })).markdown);
    console.log((await call('GET', `/v1/memory?sessionId=${sessionId}`)).memories.map(m => `${m.id} | ${m.title} | ${m.detail}`).join('\n'));
    console.log('forget messages', await call('DELETE', `/v1/memory/source%3Amessages?sessionId=${sessionId}`), 'plan after:', (await call('GET', `/v1/plan/latest?sessionId=${sessionId}`)).plan);
  }
} finally { console.log('delete', await call('DELETE', `/v1/session/${sessionId}`), 'then', await call('GET', `/v1/memory?sessionId=${sessionId}`)); }
const refused = (await call('GET', '/v1/trace')).events?.filter(e => e.why && Date.parse(e.at) >= began) ?? [];
console.log(`REFUSED AND SENT BACK: ${refused.length}`, refused.map(e => `${e.tool}: ${e.why}`));
console.log((await call('GET', '/healthz')));
