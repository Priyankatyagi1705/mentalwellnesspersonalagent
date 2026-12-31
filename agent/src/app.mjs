// Puts the parts together. Shared by the web server and the daily automation.
import { openStore } from './store.mjs';
import { createGateway } from './partners/gateway.mjs';
import { createModel } from './partners/openrouter.mjs';
import { createVoice } from './partners/deepgram.mjs';
import { createRecall } from './partners/pinecone.mjs';
import { createKeepsakes } from './partners/box.mjs';
import { createIdentity } from './partners/workos.mjs';
import { createCompanion } from './companion.mjs';

export function createApp(override = {}) {
  const store = override.store ?? openStore();
  const gateway = override.gateway ?? createGateway({ store });
  const app = {
    store, gateway,
    model: createModel(gateway, store), voice: createVoice(gateway), recall: createRecall(gateway),
    keepsakes: createKeepsakes(gateway), identity: createIdentity(), ...override,
  };
  return { ...app, companion: createCompanion(app) };
}
