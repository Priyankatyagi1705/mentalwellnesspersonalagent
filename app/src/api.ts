/** Talks to the Companion agent on its Fly.io Sprite. When it can't be reached, answers come from sample data and `live` is false. */
export type Via = 'deepgram' | 'pinecone' | 'claude' | 'gmail' | 'calendar' | 'open-meteo' | 'local' | 'sample' | 'typed';
export interface Health { ok: boolean; sprite: string | null; connectors: { deepgram: boolean; pinecone: boolean; claude: boolean; google: boolean } }
export interface Similar { id: string; at: string; text: string; score: number }
export interface NoteResult { id: string; text: string; at: string; similar: Similar[]; via: { stt: Via; match: Via }; support: boolean }
export interface Night { date: string; sunday: boolean; asleepAt: string; late: boolean; free: boolean; note: boolean; lateTexts: number; asleepHours: number; evening: string | null }
export interface Pattern { day: string; from: string; to: string; nights: Night[]; reasons: { label: string; detail: string; count: number; of: number }[]; quote: { text: string; at: string } | null; via: Via }
export type StepStatus = 'waiting' | 'working' | 'done' | 'skipped';
export interface Step { id: 'calendar' | 'sunset' | 'music' | 'maya' | 'food'; label: string; result: string; status: StepStatus; via: Via }
export interface Option { id: 'sunset' | 'maya' | 'space' | 'own'; title: string; detail: string }
export interface Plan { id: string; steps: Step[]; options: Option[]; sunsetAt: string; done: boolean }
export interface MessageResult { sent: boolean; via: Via; reply?: string }
export interface Learned { learned: { label: string; verdict: string; helped: boolean }[]; next: string }
export interface Moment { id: string; text: string; at: string }
export type Answer = 'better' | 'same' | 'worse';

const BASE = (process.env.EXPO_PUBLIC_AGENT_URL ?? '').replace(/\/$/, '');
const wait = (ms: number) => new Promise((r) => setTimeout(r, ms));

async function call<T>(path: string, init?: RequestInit, ms = 12000): Promise<T | null> {
  if (!BASE) return null;
  const stop = new AbortController();
  const t = setTimeout(() => stop.abort(), ms);
  try {
    const r = await fetch(BASE + path, { ...init, signal: stop.signal });
    return r.ok ? ((await r.json()) as T) : null;
  } catch { return null; } finally { clearTimeout(t); }
}
const post = (body: unknown): RequestInit => ({ method: 'POST', headers: { 'Content-Type': 'application/json' }, body: JSON.stringify(body) });

export const SAMPLE_NOTE = 'I’m fine. I just keep reading his old texts again.';
const DANGER = /\b(kill(ing)? myself|suicid\w*|end (my life|it all)|want to die|hurt(ing)? myself|self.?harm)\b/i;

function sampleNights(): Night[] {
  const last = new Date(); last.setHours(12, 0, 0, 0); last.setDate(last.getDate() - (last.getDay() || 7));
  return Array.from({ length: 42 }, (_, i) => {
    const d = new Date(last); d.setDate(last.getDate() - (41 - i));
    const sunday = d.getDay() === 0, week = Math.floor(i / 7), hard = sunday && week > 1;
    return {
      date: d.toISOString().slice(0, 10), sunday, asleepAt: hard ? ['1:48 AM', '2:06 AM', '1:36 AM', '2:14 AM'][week - 2] : '11:20 PM', late: hard, free: hard || i % 6 === 2,
      note: hard && week !== 3, lateTexts: hard ? [2, 1, 1, 3][week - 2] : i === 24 ? 1 : 0,
      asleepHours: hard ? [3.9, 3.6, 4.2, 3.4][week - 2] : i === 31 ? 5.1 : 6.6 + ((i * 7) % 10) / 10, evening: sunday && !hard ? 'Dinner with Sam' : null,
    };
  });
}
const samplePattern = (): Pattern => ({
  day: 'Sunday', from: '8 PM', to: '2 AM', nights: sampleNights(), via: 'sample', quote: { text: 'Sundays were our thing. Now I just sit there and read his old texts.', at: '' },
  reasons: [
    { label: 'Texted Sam past 11 PM', detail: 'Messages', count: 4, of: 4 },
    { label: 'Slept under 5 hours', detail: 'Sleep', count: 4, of: 4 },
    { label: 'Old texts came up', detail: 'Voice notes', count: 3, of: 4 },
    { label: 'Nothing planned', detail: 'Calendar', count: 4, of: 4 },
  ],
});
const sampleSteps: Step[] = [
  { id: 'calendar', label: 'Your evening', result: 'Free from 4 PM', status: 'done', via: 'sample' },
  { id: 'sunset', label: 'Sunset', result: '5:03 PM, good chance of pink', status: 'done', via: 'sample' },
  { id: 'music', label: 'Your slow songs', result: '40 minutes, ready', status: 'done', via: 'sample' },
  { id: 'maya', label: 'Maya', result: 'Not asked yet. You send it.', status: 'done', via: 'sample' },
  { id: 'food', label: 'Thai food', result: 'Your favourite, 10 minutes away', status: 'done', via: 'sample' },
];
const sampleOptions: Option[] = [
  { id: 'sunset', title: 'Sunset drive', detail: '5:03 PM, with your slow songs' },
  { id: 'maya', title: 'Ask Maya to dinner', detail: 'Thai at 7? You press send' },
  { id: 'space', title: 'Just give me space', detail: 'I’ll stay quiet tonight' },
  { id: 'own', title: 'Make my own plan', detail: 'Your idea goes here' },
];

export const api = {
  base: BASE,
  health: () => call<Health>('/health', undefined, 4000),
  /** A recording goes to Deepgram through the Sprite. Returns null when the words could not be heard. */
  async voiceNote(uri: string): Promise<NoteResult | null> {
    if (!BASE) return null;
    try {
      const blob = await (await fetch(uri)).blob();
      return await call<NoteResult>('/note', { method: 'POST', headers: { 'Content-Type': blob.type || 'audio/mp4' }, body: blob }, 20000);
    } catch { return null; }
  },
  async textNote(text: string): Promise<NoteResult> {
    const live = await call<NoteResult>('/note', post({ text }));
    return live ?? { id: 'sample', text, at: new Date().toISOString(), similar: [], via: { stt: 'typed', match: 'sample' }, support: DANGER.test(text) };
  },
  pattern: async () => (await call<Pattern>('/pattern')) ?? samplePattern(),
  /** Only the times leave the phone, never the words. */
  chat: (name: string, times: string[]) => call<{ ok: boolean; lateNights: number }>('/chat', post({ name, times: times.slice(-20000) })),
  feedback: (right: boolean) => call('/pattern/feedback', post({ right })),
  async plan(onStep: (p: Plan) => void): Promise<Plan> {
    const made = await call<{ id: string }>('/plan', post({}));
    if (made?.id) {
      for (let i = 0; i < 60; i++) {
        const p = await call<Plan>('/plan/' + encodeURIComponent(made.id));
        if (p) { onStep(p); if (p.done) return p; }
        await wait(400);
      }
    }
    for (let i = 0; i <= sampleSteps.length; i++) {
      const steps = sampleSteps.map((s, j): Step => (j < i ? s : { ...s, status: j === i ? 'working' : 'waiting' }));
      const p: Plan = { id: 'sample', steps, options: sampleOptions, sunsetAt: '5:03 PM', done: i === sampleSteps.length };
      onStep(p);
      if (p.done) return p;
      await wait(900);
    }
    throw new Error('unreachable');
  },
  checkin: async (answer: Answer, picked: string[]): Promise<Learned> =>
    (await call<Learned>('/checkin', post({ answer, picked }))) ?? {
      learned: [
        { label: 'Sunset drive', verdict: answer === 'better' ? 'Helped. Start here.' : 'Try it earlier.', helped: answer === 'better' },
        { label: 'Asking early', verdict: 'Easier than asking at night.', helped: true },
      ], next: 'Plan ready by Thursday',
    },
  moment: (text: string) => call<Moment>('/moment', post({ text })),
  moments: async (): Promise<number> => (await call<{ moments: Moment[] }>('/moments', undefined, 4000))?.moments.length ?? 11,
};
