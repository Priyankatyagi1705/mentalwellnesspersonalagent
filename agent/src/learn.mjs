// What Companion keeps, in words the person can read, and what it means to forget one of them.
import { weekdayName, clock } from './time.mjs';
import { mentions } from './tools.mjs';

const SOURCE_NAMES = { messages: 'Messages', sleep: 'Sleep', journal: 'Journal', calendar: 'Calendar', notes: 'Notes', playlists: 'Music', places: 'Places' };
const UNITS = { messages: ['message', 'messages'], sleep: ['night', 'nights'], journal: ['entry', 'entries'], calendar: ['event', 'events'], notes: ['note', 'notes'], playlists: ['playlist', 'playlists'], places: ['place', 'places'] };
const EVIDENCE_NAME = { playlists: 'music', places: 'location' };
const memory = (id, kind, title, detail) => ({ id, title, detail, kind });

export function rememberSignals(store, s) {
  for (const [key, name] of Object.entries(SOURCE_NAMES)) {
    const list = s.signals[key];
    if (!list.length) continue;
    const chats = key === 'messages' ? ` from ${new Set(list.map(m => m.chat)).size === 1 ? 'one chat you imported' : 'chats you imported'}` : '';
    store.remember(s.id, memory(`source:${key}`, 'source', name, `${list.length} ${UNITS[key][list.length === 1 ? 0 : 1]}${chats}`));
  }
  for (const p of s.signals.people.filter(p => p.trusted)) store.remember(s.id, memory(`person:${p.id}`, 'person', p.name, `${p.relation}. Someone you trust`));
  for (const h of s.signals.helps) store.remember(s.id, memory(`helps:${h.id}`, 'helps', h.title, h.detail || 'You said this helps'));
}
export const rememberPattern = (store, id, i, confirmed) => store.remember(id, memory('pattern', 'pattern', i.headline, `${weekdayName(i.weekday)}s, ${clock(i.startHour)} to ${clock(i.endHour)}. ${confirmed ? 'You said this is right' : 'You helped correct this'}`));

/** Picks and skips, kept as preferences for the next plan. */
export function rememberChoice(store, s, plan, picked, space) {
  const name = i => i.title.replace(/^Ask (\S+) to /i, '$1: ').toLowerCase(), list = xs => xs.map(name).join(', ');
  const chosen = plan.items.filter(i => picked.includes(i.id)), skipped = plan.items.filter(i => !picked.includes(i.id));
  const title = space ? 'You asked for space' : chosen.length ? `You picked ${list(chosen)}` : 'You made your own plan';
  const detail = space ? 'No more messages that night. Quiet is a good choice too' : skipped.length ? `Skipped ${list(skipped)}` : 'All of it sounded good';
  store.remember(s.id, memory('preference:choice', 'preference', title, detail));
}

export function rememberCheckin(store, s, plan, feeling, note) {
  const choice = s.choices.findLast(c => c.planId === plan.id), did = plan.items.filter(i => choice?.picked.includes(i.id));
  const what = did.map(i => i.title).join(', '), day = weekdayName(new Date(`${plan.day}T00:00Z`).getUTCDay() + 1), learned = [];
  const keep = m => { store.remember(s.id, m); learned.push(m); };
  if (feeling === 'better') {
    if (did.length) for (const i of did) keep(memory(`helps:plan-${i.kind}`, 'helps', i.title, `Part of a better ${day}`));
    else keep(memory('preference:space', 'preference', choice?.space ? 'Space can help' : 'Your own way works', `You felt better on ${day}`));
  } else if (feeling === 'same') {
    keep(memory('preference:next', 'preference', 'Try something different next time', what ? `${what} left things about the same` : `${day} felt about the same`));
  } else {
    keep(memory('preference:harder', 'preference', 'On harder nights, people come first', 'It was a hard one, and that is not on you. Next time we start with someone you trust'));
  }
  if (note) keep(memory('preference:note', 'preference', 'In your words', note));
  return learned;
}
export function rememberReply(store, s, person, said) {
  store.remember(s.id, memory(`preference:asked-${person.id}`, 'preference', `Asking ${person.name} went ${said === 'confirmed' ? 'well' : 'okay'}`, said === 'confirmed' ? 'They said yes when you asked' : 'They could not make it that time'));
}

/** Changes the session so nothing built on the forgotten memory is left. Returns the vector ids to delete too. */
export function forget(store, s, id) {
  const [kind, ref] = [id.slice(0, id.indexOf(':')), id.slice(id.indexOf(':') + 1)];
  const dropInsight = () => { s.insight = null; store.forgetMemory(s.id, 'pattern'); };
  let vectors = [];
  if (id === 'pattern') { dropInsight(); store.deletePlans(s.id); }
  else if (kind === 'source' && s.signals[ref]) {
    if (['messages', 'journal', 'notes'].includes(ref)) vectors = s.signals[ref].map(x => `${ref}:${x.id}`);
    s.signals[ref] = [];
    if (s.insight?.evidence.some(e => e.source === (EVIDENCE_NAME[ref] ?? ref))) dropInsight();
    store.deletePlans(s.id);
  } else if (kind === 'person') {
    const person = s.signals.people.find(p => p.id === ref);
    s.signals.people = s.signals.people.filter(p => p.id !== ref);
    if (person) for (const h of s.signals.helps.filter(h => mentions(`${h.title} ${h.detail}`, person.name))) store.forgetMemory(s.id, `helps:${h.id}`);
    if (person) s.signals.helps = s.signals.helps.filter(h => !mentions(`${h.title} ${h.detail}`, person.name));
    delete s.asks[ref];
    store.forgetMemory(s.id, `preference:asked-${ref}`);
    store.deletePlans(s.id);
  } else if (kind === 'helps') { s.signals.helps = s.signals.helps.filter(h => h.id !== ref); store.deletePlans(s.id); }
  else if (kind === 'moment') { s.signals.notes = s.signals.notes.filter(n => n.id !== ref); vectors = [`notes:${ref}`]; if (s.insight?.evidence.some(e => e.source === 'notes')) dropInsight(); }
  else if (id === 'preference:choice') s.choices = [];
  store.saveSession(s);
  return { found: store.forgetMemory(s.id, id), vectors };
}
export const rememberMoment = (store, s, note) => store.remember(s.id, memory(`moment:${note.id}`, 'preference', 'A moment you shared', note.text.slice(0, 160)));
