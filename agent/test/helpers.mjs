import './env.mjs';   // first: steps need no reading pause in tests
import { createServer } from 'node:http';
import { mkdtempSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { join } from 'node:path';
import { createApp } from '../src/app.mjs';
import { openStore } from '../src/store.mjs';
import { createHandler } from '../src/server.mjs';


export const KEY = 'test-key';
export const noModel = { think: async () => { throw new Error('off'); }, status: () => 'off', name: () => 'local rules' };
const offline = { refresh: async () => {}, base: () => null, proven: () => false, call: async () => { throw new Error('offline'); } };
const sky = async ({ day }) => ({ sunset: `${day}T17:02:00-08:00`, pinkChance: 0.6, summary: 'Good chance of color. Sun sets at 5:02 PM.', live: true });

/** A model that plays back a script: each entry is a list of [tool, args], or a function of the conversation. */
export function scripted(...turns) {
  const seen = [];
  return { seen, quick: () => true, status: () => 'live', name: () => 'scripted', think: async ({ messages }) => {
    seen.push(structuredClone(messages));
    const next = turns.shift(); if (!next) throw new Error('script over');
    const calls = typeof next === 'function' ? next(messages) : next;
    return { content: null, tool_calls: calls.map(([name, args], i) => ({ id: `c${seen.length}-${i}`, type: 'function', function: { name, arguments: JSON.stringify(args ?? {}) } })) };
  } };
}

export async function start(override = {}, options = {}) {
  const store = openStore(mkdtempSync(join(tmpdir(), 'companion-'))), app = createApp({ store, gateway: offline, model: noModel, getSky: sky, ...override });
  const server = createServer(createHandler(app, { key: KEY, perMinute: 1000, ...options }));
  await new Promise(r => server.listen(0, '127.0.0.1', r));
  const base = `http://127.0.0.1:${server.address().port}`;
  const call = (method, path, body, headers = {}) => fetch(base + path, { method, headers: { 'x-companion-key': KEY, 'content-type': 'application/json', ...headers }, body: body && JSON.stringify(body) });
  const json = async (...a) => (await call(...a)).json();
  const events = async (path, body) => (await (await call('POST', path, body)).text()).trim().split('\n').map(l => JSON.parse(l));
  const join_ = async person => {
    const { sessionId } = await json('POST', '/v1/session', person.session);
    await json('POST', '/v1/signals', { sessionId, signals: person.signals });
    return sessionId;
  };
  return { app, store, base, call, json, events, join: join_, stop: () => { server.close(); store.close(); } };
}
export const find = (events, type) => events.find(e => e.type === type);
