// Everything about a person lives in one SQLite file on the Sprite. secure_delete overwrites what is forgotten.
import { DatabaseSync } from 'node:sqlite';
import { mkdirSync, chmodSync } from 'node:fs';
import { randomUUID } from 'node:crypto';
import { join } from 'node:path';
import { homedir } from 'node:os';

export const DATA_DIR = process.env.COMPANION_DATA ?? join(homedir(), 'companion-data');
export const newId = () => randomUUID();
export const SOURCES = ['messages', 'sleep', 'journal', 'calendar', 'notes', 'playlists', 'places', 'people', 'helps'];
export const emptySignals = () => Object.fromEntries(SOURCES.map(s => [s, []]));

export function openStore(dir = DATA_DIR) {
  mkdirSync(dir, { recursive: true, mode: 0o700 });
  const file = join(dir, 'companion.db');
  const db = new DatabaseSync(file);
  chmodSync(file, 0o600);
  db.exec(`PRAGMA busy_timeout=5000; PRAGMA secure_delete=ON; PRAGMA foreign_keys=ON;
    CREATE TABLE IF NOT EXISTS sessions (id TEXT PRIMARY KEY, body TEXT NOT NULL);
    CREATE TABLE IF NOT EXISTS plans (id TEXT PRIMARY KEY, session TEXT NOT NULL REFERENCES sessions(id) ON DELETE CASCADE, body TEXT NOT NULL, prepared_by TEXT NOT NULL, prepared_at INTEGER NOT NULL);
    CREATE TABLE IF NOT EXISTS memories (id TEXT NOT NULL, session TEXT NOT NULL REFERENCES sessions(id) ON DELETE CASCADE, body TEXT NOT NULL, made INTEGER NOT NULL, PRIMARY KEY (session, id));
    CREATE TABLE IF NOT EXISTS trace (n INTEGER PRIMARY KEY AUTOINCREMENT, body TEXT NOT NULL);
    CREATE TABLE IF NOT EXISTS partner_state (name TEXT PRIMARY KEY, body TEXT NOT NULL);`);
  const q = sql => db.prepare(sql), parse = row => row && JSON.parse(row.body);

  return {
    close: () => db.close(),
    /** session: { id, name, topic, timezone, lat, lon, clockOffset, userId, signals, insight, asks, choices } */
    session: id => parse(q('SELECT body FROM sessions WHERE id=?').get(id)),
    saveSession: s => q('INSERT INTO sessions VALUES (?,?) ON CONFLICT(id) DO UPDATE SET body=excluded.body').run(s.id, JSON.stringify(s)),
    /** For slow work: reload, change, write, so a request that finished meanwhile is not overwritten. False if it was deleted. */
    updateSession(id, change) { const s = this.session(id); if (!s) return false; change(s); this.saveSession(s); return s; },
    sessionIds: () => q('SELECT id FROM sessions').all().map(r => r.id),
    deleteSession: id => q('DELETE FROM sessions WHERE id=?').run(id).changes > 0,

    savePlan: (session, plan, by) => q('INSERT INTO plans VALUES (?,?,?,?,?) ON CONFLICT(id) DO UPDATE SET body=excluded.body').run(plan.id, session, JSON.stringify(plan), by, Date.now()),
    plan: (session, id) => parse(q('SELECT body FROM plans WHERE session=? AND id=?').get(session, id)),
    latestPlan(session) {
      const row = q('SELECT * FROM plans WHERE session=? ORDER BY prepared_at DESC, rowid DESC LIMIT 1').get(session);
      return row && { plan: parse(row), preparedBy: row.prepared_by, preparedAt: row.prepared_at };
    },
    deletePlans: session => q('DELETE FROM plans WHERE session=?').run(session),

    /** The same id replaces the old memory, so learning twice does not pile up. */
    remember: (session, m) => q('INSERT INTO memories VALUES (?,?,?,?) ON CONFLICT(session,id) DO UPDATE SET body=excluded.body, made=excluded.made').run(m.id, session, JSON.stringify(m), Date.now()),
    memories: session => q('SELECT body FROM memories WHERE session=? ORDER BY made DESC').all(session).map(parse),
    forgetMemory: (session, id) => q('DELETE FROM memories WHERE session=? AND id=?').run(session, id).changes > 0,

    /** The last 50 things the agent did, for showing it at work: tool, partner, live or local, milliseconds, and why a submission was refused. Never the person's words or names. */
    trace({ tool, partner = 'sprite', status = 'local', ms, ok = true, model, why }) {
      q('INSERT INTO trace (body) VALUES (?)').run(JSON.stringify({ at: new Date().toISOString().replace(/\.\d+/, ''), tool, partner, status, ms, ok, ...(model ? { model } : {}), ...(why ? { why } : {}) }));
      q('DELETE FROM trace WHERE n <= (SELECT MAX(n) FROM trace) - 50').run();
    },
    traces: () => q('SELECT body FROM trace ORDER BY n DESC').all().map(parse),

    partnerState: name => parse(q('SELECT body FROM partner_state WHERE name=?').get(name)) ?? {},
    savePartnerState: (name, body) => q('INSERT INTO partner_state VALUES (?,?) ON CONFLICT(name) DO UPDATE SET body=excluded.body').run(name, JSON.stringify(body)),
  };
}
