import type { Mood } from './companion/Companion';
import type { Chat } from './chat';
import { Pattern, Plan } from './api';
export const STAGES = ['hello', 'sources', 'chat', 'rules', 'helps', 'vent', 'reading', 'pattern', 'sunday', 'plan', 'maya', 'nudge', 'choose', 'walk', 'checkin', 'keep', 'learned', 'night'] as const;
export type Stage = (typeof STAGES)[number];
export interface StageProps {
  next: () => void; go: (s: Stage) => void; help: () => void;
  asked: boolean; setAsked: (b: boolean) => void;
  chat: Chat; setChat: (c: Chat) => void;
  picked: string[]; setPicked: (p: string[]) => void;
  plan: Plan | null; setPlan: (p: Plan) => void; pattern: Pattern | null; setPattern: (p: Pattern) => void;
  answer: 'better' | 'same' | 'worse'; setAnswer: (a: 'better' | 'same' | 'worse') => void;
  gold: number; setGold: (n: number) => void; playful: (m: Mood | null) => void;
}
