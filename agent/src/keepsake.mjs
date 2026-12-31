// "Your copy": the week in plain words, for the person to keep or show someone.
import { clockAt, weekdayName, weekdayOf } from './time.mjs';

export function keepsake({ s, plan, memories, today }) {
  const day = weekdayName(weekdayOf(plan.day)), choice = s.choices.findLast(c => c.planId === plan.id), i = s.insight;
  const title = `Your week, ${today}`, picked = plan.items.filter(x => choice?.picked.includes(x.id));
  const section = (name, lines) => lines.length ? [`## ${name}`, '', ...lines, ''] : [];
  const markdown = [`# ${title}`, '',
    ...section('What we noticed', i ? [`**${i.headline}**`, '', ...i.evidence.map(e => `- ${e.fact}${e.quote ? `: "${e.quote}"` : ''}`), '', `A guess at why (${i.confidence} confidence): ${i.why}`] : []),
    ...section(`Ideas for ${day}`, plan.items.map(x => `- ${clockAt(x.at, s.timezone)}: ${x.title}`)),
    ...section('What you chose', choice?.space ? ['- Some space'] : picked.map(x => `- ${x.title}`)),
    ...section('What helps', memories.filter(m => ['helps', 'preference'].includes(m.kind) && !m.id.startsWith('moment:')).map(m => `- ${m.title}. ${m.detail}`)),
    'Companion looks for patterns in what you share. It is not a diagnosis. In a crisis, call or text 988.', ''].join('\n');
  return { title, markdown, file: `companion-${today}-${plan.id.slice(0, 8)}.md` };
}
