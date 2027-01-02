// What Companion does, one function per thing the app can ask for. HTTP lives in server.mjs.
import { loop, runTool, pacer } from './agent.mjs';
import { READING, PLANNING, SUBMIT_INSIGHT, SUBMIT_PLAN, toAvoid, safeSongs } from './tools.mjs';
import { compareWeekdays } from './patterns.mjs';
import { insightByRules, planByRules, readTalk, readCorrection } from './rules.mjs';
import { ownWords, signalsSoundDangerous, soundsDangerous, SAFETY_TEXT } from './safety.mjs';
import { rememberPattern, rememberMoment } from './learn.mjs';
import { claimsAnswer } from './verify.mjs';
import { newId } from './store.mjs';
import { similarLocally } from './partners/pinecone.mjs';
import { nextWindow, weekdayName, weekdayOf, clock, local, iso, hhmm, toHours, lived } from './time.mjs';

export const sessionNow = s => new Date(Date.now() + s.clockOffset);

function context(s, now, { send, recall, trace, extra = [], ...more }) {
  const sig = s.signals, tz = s.timezone;
  return { sig, tz, now, name: s.name, lat: s.lat, lon: s.lon, patterns: compareWeekdays(sig, now, tz), findings: new Map(), shown: new Set(), avoid: toAvoid(sig),
    songs: [], memories: [], asks: s.asks, newId, trace, step: pacer(send), words: () => [...ownWords(sig), ...extra],
    recall: async (all, q) => recall ? recall.search(s.id, all, q) : { found: similarLocally(all, q, 3) }, ...more };
}
const danger = send => { send({ type: 'safety', text: SAFETY_TEXT }); return null; };
const kept = { source: 'memory', title: 'Kept this moment', detail: 'You can remove it any time' };
const pick = (tools, names) => Object.fromEntries(names.map(n => [n, tools[n]]));
const slow = { source: 'thinking', title: 'Finished with my built-in rules', detail: 'Same data, same checks' };

export function createCompanion({ store, model, recall, voice, getSky }) {
  const shared = send => ({ send, recall, getSky, trace: store.trace });

  /** Finds the pattern. told: { text, weekday, part } when the person corrected us. */
  async function understand(id, send, { told, signal } = {}) {
    const s = store.session(id), now = sessionNow(s);
    if (signalsSoundDangerous(s.signals) || (told && soundsDangerous(told.text))) return danger(send);
    const ctx = context(s, now, { ...shared(send), told, extra: told ? [told.text] : [] });
    if (told) ctx.findings.set('told', { name: 'told', source: 'memory', told: true, items: [{ day: '', text: told.text }] });
    if (!ctx.patterns.length && !told?.weekday) {
      for (const name of ['find_late_messages', 'sleep_by_night', 'read_journal']) await runTool(READING, name, {}, ctx);
      send({ type: 'error', message: "There isn't enough here to see a pattern yet. A few more days will help." });
      return null;
    }
    await ctx.step({ source: 'thinking', title: 'Reading only what you shared', detail: `${s.signals.messages.length} messages, ${s.signals.sleep.length} nights, ${s.signals.journal.length + s.signals.notes.length} entries` });
    const task = `Find when ${s.name || 'this person'}'s hard moments come back and why. They said this is about: ${JSON.stringify(s.topic)}. Today is ${weekdayName(local(now, s.timezone).weekday)}.${
  told ? `\nThey looked at the last insight (${JSON.stringify(s.insight?.headline)}) and corrected it: ${JSON.stringify(told.text)}. Believe them. Change the insight to fit, cite finding "told" with a quote from that correction, and do not repeat what they said was wrong.` : ''}`;
    const end = await loop({ model, task, finish: 'Call submit_insight, using the top ranked weekday and its hours unless they corrected you.', tools: { ...READING, submit_insight: SUBMIT_INSIGHT }, first: Object.keys(READING), ctx, finished: () => ctx.insight, signal });
    if (end === 'danger') return danger(send);
    if (!ctx.insight && !signal?.aborted) { await ctx.step(slow); await insightByRules(ctx); }
    if (!ctx.insight || !store.updateSession(id, x => { x.insight = ctx.insight; })) { send({ type: 'error', message: "I couldn't put that together. Try once more?" }); return null; }
    if (told) rememberPattern(store, id, ctx.insight, false);
    send({ type: 'insight', insight: ctx.insight });
    return ctx.insight;
  }

  async function feedback(id, { verdict, text }, send, signal) {
    const s = store.session(id);
    if (text && soundsDangerous(text)) return danger(send);
    if (verdict === 'right') {
      rememberPattern(store, id, s.insight, true);
      await pacer(send)({ source: 'memory', title: 'Saved that this is right', detail: 'You can remove it any time' });
      if (text) logMoment(s, text);
      send({ type: 'insight', insight: s.insight });
      return s.insight;
    }
    if (text) return understand(id, send, { told: { text, ...readCorrection(text) }, signal });
    const softer = { ...s.insight, id: newId(), confidence: 'low', why: `You said this isn't quite right, so I'm holding it loosely. It may be something else about ${weekdayName(s.insight.weekday)}s.` };
    store.updateSession(id, x => { x.insight = softer; });
    await pacer(send)({ source: 'thinking', title: 'Holding this more loosely', detail: 'Tell me more whenever you like' });
    send({ type: 'insight', insight: softer });
    return softer;
  }

  function planContext(s, now, send, more = {}) {
    const window = s.insight ?? compareWeekdays(s.signals, now, s.timezone)[0];
    if (!window) return null;
    const { day, ahead } = nextWindow(window, now, s.timezone);
    return Object.assign(context(s, now, { ...shared(send), ...more }), { day, ahead, window, memories: store.memories(s.id), feeling: `${s.topic} ${window.why ?? ''}`.trim() });
  }

  /** Prepares options for the next hard window. */
  async function plan(id, send, { by = 'app', signal } = {}) {
    const s = store.session(id), now = sessionNow(s);
    if (signalsSoundDangerous(s.signals)) return danger(send);
    const ctx = planContext(s, now, send);
    if (!ctx) { send({ type: 'error', message: "I don't know your hard hours yet. Let's look at that first." }); return null; }
    const name = weekdayName(weekdayOf(ctx.day));
    await ctx.step({ source: 'thinking', title: `Looking ahead to ${name}`, detail: ctx.ahead > 1 ? `${ctx.ahead} days away, so there is time` : ctx.ahead ? 'Tomorrow' : 'Today' });
    const tools = Object.keys(PLANNING).filter(t => t !== 'draft_message');
    const task = `Prepare options for ${name} ${ctx.day}, which is ${ctx.ahead} day(s) away. The hard hours are ${ctx.window.startHour}:00 to ${ctx.window.endHour}:00. What we understand: ${JSON.stringify(ctx.window.why ?? '')}
Build 3 options (4 at most) from what helps them first, each good on its own and at a different time, with helpId set. Put travel time in the detail. An outdoor option near sunset is lovely when hours allow. Anything with another person is titled "Ask NAME to ...", and the note names the same time. Do not mention ${ctx.avoid.join(', ') || 'an ex'} or the hard time itself.`;
    const end = await loop({ model, task, finish: 'Call submit_plan, with note set if an option asks someone.', tools: { ...pick(PLANNING, tools), submit_plan: SUBMIT_PLAN }, first: tools, ctx, finished: () => ctx.plan, signal });
    if (end === 'danger') return danger(send);
    if (!ctx.plan && !signal?.aborted) { await ctx.step(slow); ctx.draft = null; await planByRules(ctx); if (!ctx.plan) { ctx.relaxed = true; await planByRules(ctx); } }
    if (!ctx.plan || !store.session(id)) { send({ type: 'error', message: "I couldn't put a plan together just now. Try once more?" }); return null; }
    store.savePlan(id, ctx.plan, by);
    send({ type: 'plan', plan: ctx.plan });
    return ctx.plan;
  }

  function logMoment(s, text) {
    const now = sessionNow(s), note = { id: newId(), at: iso(now, s.timezone), text: text.slice(0, 1000) };
    store.updateSession(s.id, x => { x.signals.notes.push(note); });
    rememberMoment(store, s, note);
    recall?.save(s.id, [{ id: `notes:${note.id}`, kind: 'notes', day: lived(note.at, s.timezone).day, text: note.text }]).catch(() => {});
  }

  /** They said something. The agent decides whether it corrects us, changes the plan, is a moment to keep, or just needs hearing. */
  async function talk(id, text, { context: screen = 'home', itemId }, send, signal) {
    send({ type: 'heard', text });
    if (soundsDangerous(text)) return danger(send);
    if (screen === 'night') return night(id, text, send, signal);
    const s = store.session(id), now = sessionNow(s), latest = store.latestPlan(id), current = latest?.plan;
    const ctx = planContext(s, now, send, { extra: [text], told: { text, ...readCorrection(text) } }) ?? context(s, now, { ...shared(send), extra: [text] });
    ctx.findings.set('told', { name: 'told', source: 'memory', told: true, items: [{ day: '', text }] });
    ctx.relaxed = true;   // they are choosing now, so they may drop what usually helps
    const live = current && current.day >= local(now, s.timezone).day;
    if (live) { ctx.day = current.day; ctx.sky = current.sky; ctx.draft = current.message ?? null; ctx.songs = safeSongs(s.signals).flatMap(p => p.songs); }

    /** Accepts what the agent wants to say, or explains what is wrong with it. */
    const say = said => { const wrong = checkReply(said, s, ctx); if (!wrong) ctx.reply = said; return wrong; };
    const reply = 'What to say back, out loud: at most 2 short sentences, warm and plain, no advice unless they asked.', object = (properties, required) => ({ type: 'object', properties, required });
    const tools = {
      reply: {
        description: 'They are just talking: say something back. Set keep when they told you how something felt, so it is kept as a moment.',
        parameters: object({ text: { type: 'string', description: reply }, keep: { type: 'boolean' } }, ['text']),
        run({ text: said, keep }) {
          const wrong = say(said);
          if (wrong) return { out: { error: wrong } };
          if (!keep) return { out: { ok: true } };
          logMoment(s, text);
          return { out: { ok: true }, step: kept };
        },
      },
    };
    if (live) tools.submit_plan = {
      description: 'They want the plan changed: send the whole new plan with only that changed, and your reply. Checked; fix any errors.',
      parameters: object({ ...SUBMIT_PLAN.parameters.properties, reply: { type: 'string', description: reply } }, [...SUBMIT_PLAN.parameters.required, 'reply']),
      async run({ reply: said, ...plan }) {
        const result = await SUBMIT_PLAN.run(plan, ctx);
        if (ctx.plan && samePlan(ctx.plan, current)) { ctx.plan = null; return { out: { error: 'That plan is the same as the one they have. Change what they asked for. If it is not in the plan, call reply instead and say kindly that it is not there.' } }; }
        if (ctx.plan && say(said)) ctx.reply = 'Done. Have a look, and tell me if it fits.';
        return result;
      },
    };
    if (s.insight) tools.correct_insight = {
      description: 'They say the insight itself is wrong (which day, what time, or why). Looks at everything again with their correction.',
      parameters: object({ reply: { type: 'string', description: reply } }, ['reply']),
      run({ reply: said }) { ctx.correct = true; if (say(said)) ctx.reply = 'Thank you, that helps. I looked again with that in mind.'; return { out: { ok: true } }; },
    };
    const trusted = s.signals.people.filter(p => p.trusted).map(p => ({ id: p.id, name: p.name }));
    const task = `They are on the "${screen}" screen and said: ${JSON.stringify(text)}
${s.insight ? `Insight they were shown: ${JSON.stringify({ headline: s.insight.headline, why: s.insight.why })}` : ''}
${live ? `Current plan for ${current.day} (hard hours ${ctx.window.startHour}-${ctx.window.endHour}): ${JSON.stringify(asSubmission(current, s))}\nTrusted people: ${JSON.stringify(trusted)}\nNote drafted: ${JSON.stringify(current.message ?? null)}${itemId ? `\nThey are looking at: ${JSON.stringify(current.items.find(i => i.id === itemId)?.title ?? '')}` : ''}` : ''}
Decide what they mean and call the one tool that fits. If you change the time of something that asks a person, set note with the new time.`;
    const end = await loop({ model, task, tools, ctx, finished: () => ctx.reply, budget: 14_000, turns: 5, signal });
    if (end === 'danger') return danger(send);
    if (!ctx.reply && !signal?.aborted) await talkByRules(ctx, { s, text, screen, itemId, current: live ? current : null });

    if (ctx.plan && store.session(id)) { store.savePlan(id, ctx.plan, 'app'); send({ type: 'plan', plan: ctx.plan }); }
    if (ctx.correct && !await understand(id, send, { told: ctx.told, signal })) ctx.reply = 'Thank you for telling me. I need a little more to go on.';
    await speak(id, ctx.reply ?? "I'm here.", send);
  }

  async function speak(id, text, send) {
    const started = Date.now(), clip = await voice?.say(text, id);
    if (clip) store.trace({ tool: 'speak', partner: 'deepgram', status: 'live', ms: Date.now() - started });
    send({ type: 'reply', text, ...(clip ? { audioUrl: `/v1/audio/${clip}` } : {}) });
  }

  /** Late at night: hear them, keep the moment, say one kind sentence. No questions, advice or plans. */
  async function night(id, text, send, signal) {
    const s = store.session(id), ctx = context(s, sessionNow(s), { ...shared(send), extra: [text] });
    const reply = {
      description: 'One short, warm sentence that shows you heard them. No advice, no question, no plan, no promise.',
      parameters: { type: 'object', properties: { text: { type: 'string' } }, required: ['text'] },
      run({ text: said }) {
        const wrong = !said || said.length > 110 || (said.match(/[.!](\s|$)/g) ?? []).length > 1 ? 'One short sentence only.'
          : /\?|\b(try|should|could|maybe you|why don'?t|let'?s|tomorrow|plan|breathe|sleep)\b/i.test(said) ? 'No advice, questions or plans. Only show that you heard.' : checkReply(said, s, ctx);
        if (wrong) return { out: { error: wrong } };
        ctx.reply = said;
        return { out: { ok: true } };
      },
    };
    const end = await loop({ model, task: `It is late at night and they said: ${JSON.stringify(text)}\nCall reply once.`, tools: { reply }, ctx, finished: () => ctx.reply, budget: 7000, turns: 2, signal });
    if (end === 'danger') return danger(send);
    logMoment(s, text);
    await speak(id, ctx.reply ?? "I hear you, and I'm glad you said it.", send);
  }

  async function talkByRules(ctx, { s, text, screen, itemId, current }) {
    const meant = readTalk(text, { context: screen, people: s.signals.people, plan: current, itemId });
    if (meant.does === 'correct' && s.insight) { ctx.correct = true; ctx.reply = 'Thank you, that helps. I looked again with that in mind.'; }
    else if (meant.does === 'log') { logMoment(s, text); await ctx.step(kept); ctx.reply = "Thank you for telling me. I'm glad you said it out loud."; }
    else if (meant.does === 'without' || meant.does === 'move') {
      const next = asSubmission(current, s);
      if (meant.does === 'without') { next.items = next.items.filter(i => !meant.names.some(n => `${i.title} ${i.detail}`.includes(n))); ctx.draft = null; }
      else for (const i of next.items) if (i.id === meant.item.id) {
        const from = toHours(i.time), to = meant.to ?? from + meant.by, spoken = h => clock(h).replace(/ [AP]M/, '');
        i.time = `${String(Math.floor(to)).padStart(2, '0')}:${String(Math.round((to % 1) * 60)).padStart(2, '0')}`;
        if (i.personId && ctx.draft) ctx.draft = { ...ctx.draft, text: ctx.draft.text.replace(spoken(from), spoken(to)) };
      }
      if (next.items.length < 2) next.items.push({ time: '20:30', kind: 'rest', title: 'A slow, easy hour', detail: 'Something warm to drink, and nothing you have to do.' });
      next.items.sort((a, b) => a.time.localeCompare(b.time));
      await runTool({ submit_plan: SUBMIT_PLAN }, 'submit_plan', next, ctx);
      ctx.reply = !ctx.plan ? "I couldn't make that fit, so I left the plan as it was." : meant.does === 'without' ? 'Done, just you then. The rest is still there if you want it.' : `Moved it to ${clock(toHours(hhmm(ctx.plan.items.find(i => i.title === meant.item.title).at, s.timezone)))}.`;
    } else ctx.reply = "I hear you. I'm right here.";
  }
  return { understand, feedback, plan, talk };
}

function checkReply(text, s, ctx) {
  if (!text || text.length > 240) return 'Use 1 or 2 short sentences.';
  if ((text.match(/[.!?](\s|$)/g) ?? []).length > 2) return 'At most 2 sentences.';
  if (/\b(diagnos\w*|depress\w*|disorder|trauma|therapy|symptom\w*)\b/i.test(text)) return 'No clinical words.';
  const confirmed = Object.entries(s.asks).filter(([, a]) => a.status === 'confirmed').map(([id]) => id);
  if (/\b(moved|changed|updated|swapped|took .* out|removed)\b/i.test(text) && !ctx.plan && !ctx.correct) return 'Nothing has changed yet. Submit the change first, or do not say it changed.';
  return claimsAnswer(text, s.signals.people, confirmed);
}
const samePlan = (a, b) => { const key = p => JSON.stringify([p.items.map(i => [i.at, i.kind, i.title, i.placeId, i.person]), p.songs]); return key(a) === key(b); };
/** A saved plan in the shape submit_plan takes, so the model edits rather than starts over. */
function asSubmission(plan, s) {
  const items = plan.items.map(i => {
    const person = i.person ?? undefined;
    return { id: i.id, time: hhmm(i.at, s.timezone), kind: i.kind, title: i.title, detail: i.detail.replace(/ ?Not asked yet\.$/, '') || 'Not asked yet.', ...(i.placeId ? { placeId: i.placeId } : {}), ...(person ? { personId: person } : {}) };
  });
  return { title: plan.title, intro: plan.intro, notification: plan.notification, items, songs: plan.songs };
}
