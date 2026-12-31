// Checked in plain code before any model sees the words. It would rather show help once too often.
// The model has a second chance to notice through the flag_danger tool.
import { plain } from './patterns.mjs';

const DANGER = [
  /\b(kill|killing|hurt|hurting|harm|harming|cut|cutting|burn|burning) myself\b/,
  /\b(end|ending|take|taking) my (own )?life\b/,
  /\b(want|wanna|wanted|wish|going|ready|rather) (to |i could |i was |i were )?(die|dead|be dead)\b/,
  /\bsuicid(e|al)\b/, /\bself[- ]harm/, /\boverdos(e|ing)\b/,
  /\b(don'?t|do not) (want to|wanna) (live|be alive|exist|wake up|be here any ?more)\b/,
  /\b(no|any) (reason|point) (to|in) (live|living|being alive|going on)\b/,
  /\bbetter off (without me|dead|if i (was|were) (gone|dead))\b/,
  /\b(can'?t|cannot) (go on|keep going) (living|any ?more|like this)\b/,
  /\b(he|she|they|my \w+) (hit|hits|beat|beats|choked|threatened to (kill|hurt)|is going to (hurt|kill)) me\b/,
  /\b(not|don'?t feel) safe (at home|with (him|her|them|myself))\b/,
];
export const SAFETY_TEXT = "I'm really glad you said that. This matters more than any plan. You can call or text 988 right now, any hour, and talk to a real person. If you are in immediate danger, call 911. Would you reach out to someone you trust too?";

export const soundsDangerous = text => { const t = plain(text).toLowerCase(); return DANGER.some(r => r.test(t)); };

/** Every word the person wrote themselves. */
export const ownWords = sig => [
  ...sig.messages.filter(m => m.fromMe).map(m => m.text), ...sig.journal.map(e => e.text), ...sig.notes.map(e => e.text),
  ...sig.helps.map(h => `${h.title}. ${h.detail}`),
];
export const signalsSoundDangerous = sig => ownWords(sig).some(soundsDangerous);
