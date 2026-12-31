// The judges' page with pretend services: node test/demo.js, then open http://localhost:8080. Nothing here is real.
import { mkdtempSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { join } from 'node:path';
import { mock } from './mock.js';
const m = await mock({ slow: 1, ...(process.argv.includes('--alone') && { providers: [] }) });
process.env.SPRITES_GATEWAY = m.gateway; process.env.OPEN_METEO_BASE = m.base;
const { makeServer } = await import('../server.js');
const s = await makeServer({ dataDir: mkdtempSync(join(tmpdir(), 'companion-')) });
s.listen(Number(process.env.PORT) || 8080, () => console.log('PRETEND services, for looking at the page only'));
