// Puts the parts together. Shared by the web server and the daily automation.
import { openStore } from './store.mjs';
import { createGateway } from './partners/gateway.mjs';
import { createModel } from './partners/openrouter.mjs';
import { createVoice } from './partners/deepgram.mjs';
import { createRecall } from './partners/pinecone.mjs';
import { createKeepsakes } from './partners/box.mjs';
import { createIdentity } from './partners/workos.mjs';
import { createLive } from './live.mjs';
import { soundsDangerous } from './safety.mjs';
import { createCompanion } from './companion.mjs';

export function createApp(override = {}) {
  const store = override.store ?? openStore();
  const live = createLive({ store }), gateway = live.watch(override.gateway ?? createGateway({ store }));
  const app = {
    store, live,
    model: createModel(gateway, store), voice: createVoice(gateway), recall: createRecall(gateway),
    keepsakes: createKeepsakes(gateway), identity: createIdentity(), ...override, gateway,
  };
  live.attach({ ...app, soundsDangerous });
  return { ...app, companion: createCompanion(app) };
}
