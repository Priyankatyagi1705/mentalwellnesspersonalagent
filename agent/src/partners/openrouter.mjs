// The thinking model, through Sprites' managed OpenRouter connector.
// Models are tried in order. With no credit on the connector the first one answers 403 and the free one takes over;
// once credit is added it is used again within a few minutes, without a restart.
import { json } from './gateway.mjs';

export const MODELS = (process.env.COMPANION_MODEL ?? 'anthropic/claude-haiku-5.5,z-ai/glm-5.3:free').split(',').map(s => s.trim()).filter(Boolean);

// Off by default: only providers that do not keep or train on what we send. The switch exists for demos where every
// person and message is invented, because some free providers ask for that in return. Never set it for real people.
const INVENTED_ONLY = process.env.COMPANION_INVENTED_DATA_ONLY === 'yes';

export function createModel(gateway, store, models = MODELS) {
  const restingUntil = new Map();
  const rest = status => status === 402 || status === 403 ? 5 * 60_000 : status === 429 ? 1000 : status >= 400 && status < 500 ? 60_000 : 0;

  async function ask(model, { messages, tools, must, signal }, timeout) {
    const started = Date.now(), log = (...a) => console.log('model', model, ...a, `${Date.now() - started}ms`);   // never the words
    try {
      const res = await gateway.call('openrouter', '/v1/chat/completions', { signal, ...json({
        model, messages, tools, tool_choice: must ? { type: 'function', function: { name: must } } : 'required', temperature: 0.3, max_tokens: 1800, reasoning: { effort: 'low' },
        provider: { data_collection: INVENTED_ONLY ? 'allow' : 'deny' },
      }) }, timeout);
      const body = await res.json(), message = body.choices?.[0]?.message;
      if (!message) throw Object.assign(new Error('empty answer'), { status: body.error?.code ?? 502 });
      store.savePartnerState('model', { asked: model, at: Date.now() });
      log('ok', 'tokens', body.usage?.prompt_tokens, body.usage?.completion_tokens, 'cost', body.usage?.cost);
      return message;
    } catch (e) { log(e.status ?? e.name); throw e; }
  }
  return {
    /** One turn of the loop. Returns the assistant message, or throws when no model can answer. */
    async think({ messages, tools, must, signal, timeout }) {
      await gateway.refresh();
      if (!gateway.base('openrouter')) throw new Error('openrouter is not connected');   // nothing to wait for, so the built-in rules start at once
      const until = Date.now() + timeout;
      let last = new Error('no model can answer');
      // Free models are often busy for a moment, so go round a few times while there is time left.
      for (let round = 0; round < 8 && until - Date.now() > 4000; round++) {
        if (round) await new Promise(r => setTimeout(r, 1500));
        for (const model of models) {
          const left = Math.min(until - Date.now(), 12_000);
          if (left < 1500 || (restingUntil.get(model) ?? 0) > Date.now()) continue;
          try { return await ask(model, { messages, tools, must, signal }, left); }
          catch (e) {
            if (signal?.aborted) throw e;
            last = e;
            restingUntil.set(model, Date.now() + rest(e.status));
          }
        }
      }
      throw last;
    },
    /** Free models take seconds per turn, so the loop hands them a head start instead of a turn per tool. */
    quick: () => { const { asked } = store.partnerState('model'); return !!asked && !asked.endsWith(':free'); },
    status: () => gateway.base('openrouter') && gateway.proven('openrouter') ? 'live' : gateway.base('openrouter') ? 'local' : 'off',
    name: () => gateway.base('openrouter') && gateway.proven('openrouter') ? store.partnerState('model').asked ?? 'local rules' : 'local rules',
  };
}
