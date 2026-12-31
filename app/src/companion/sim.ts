export type Mood = 'idle' | 'hello' | 'listen' | 'think' | 'ready' | 'walk' | 'happy' | 'sleep' | 'calm';
export interface Pose {
  x: number; y: number; r: number; sx: number; sy: number; hover: number;
  bend: number; tall: number; wob: number; puff: number;
  glow: number; ember: number; halo: number; ring: number;
  fx: number; fy: number; px: number; py: number; lid: number; smile: number; wide: number; mouth: number; grin: number;
  ox: number; oy: number; oz: number; os: number; rad: number; trail: number; flow: number;
  armL: number; armR: number; wave: number;
}
export interface Sim {
  t: number; s: Record<string, number[]>; mood: Mood; pets: number; petT: number; jy: number; vy: number; hopAt: number; hops: number;
  gx: number; gy: number; gazeAt: number; sx: number; sy: number; sacAt: number; blinkAt: number; blink: number; twice: number;
  tilt: number; tiltAt: number; breath: number; orbit: number; flow: number; step: number; lvl: number; puffAt: number;
}
export const newSim = (mood: Mood): Sim => {
  'worklet';
  return { t: 0, s: {}, mood, pets: 0, petT: 0, jy: 0, vy: 0, hopAt: 0.1, hops: mood === 'hello' ? 2 : 0, gx: 0, gy: 0, gazeAt: 1, sx: 0, sy: 0, sacAt: 0.6, blinkAt: 1.3, blink: 0, twice: 0,
    tilt: 1, tiltAt: 3, breath: 0, orbit: 5.2, flow: 0, step: 0, lvl: 0, puffAt: 2 };
};

/** Advance the light by dt seconds. Springs carry every change, so any mood can interrupt any other. */
export function step(z: Sim, mood: Mood, dt: number, level: number, pets: number, still: boolean): Pose {
  'worklet';
  dt = Math.min(dt, 1 / 30);
  const R = (a: number, b: number) => a + Math.random() * (b - a);
  const sp = (key: string, to: number, k: number, c: number) => {
    let a = z.s[key];
    if (!a) { a = [to, 0]; z.s[key] = a; }
    const n = Math.ceil(dt / 0.007), h = dt / n;
    for (let i = 0; i < n; i++) { a[1] += (k * (to - a[0]) - c * a[1]) * h; a[0] += a[1] * h; }
    return a[0];
  };
  const kick = (key: string, v: number) => { const a = z.s[key]; if (a) a[1] += v; };
  const vel = (key: string) => (z.s[key] ? z.s[key][1] : 0);
  z.t += dt;
  const t = z.t, live = still ? 0 : 1;
  if (mood !== z.mood) {
    z.mood = mood; z.hopAt = 0.18; z.gx = 0; z.gy = 0; z.gazeAt = R(0.8, 1.6); z.tiltAt = R(2.5, 4.5);
    z.hops = mood === 'hello' ? 2 : mood === 'happy' || mood === 'ready' ? 1 : 0;
    if (live) { kick('sq', -2.6); kick('tall', 90); if (z.blink <= 0) z.blink = 1; }
  }
  if (pets !== z.pets) { z.pets = pets; z.petT = 1.5; if (live) { kick('sq', -5.4); kick('bend', R(-1, 1) > 0 ? 330 : -330); kick('tall', -160); kick('ring', 5); } }
  z.petT = Math.max(0, z.petT - dt);
  const pet = z.petT > 0 ? 1 : 0, is = (m: Mood) => (mood === m ? 1 : 0);
  const asleep = is('sleep'), calm = is('calm'), walk = is('walk'), happy = is('happy'), ready = is('ready'), hello = is('hello'), listen = is('listen'), think = is('think');
  const joy = pet || happy ? 1 : 0;
  z.lvl += (Math.max(0, Math.min(1, level)) - z.lvl) * Math.min(1, dt * (level > z.lvl ? 24 : 9));
  const voice = z.lvl * (listen ? 1 : 0.45);

  // attention
  z.gazeAt -= dt; z.sacAt -= dt;
  if (z.gazeAt < 0) {
    const home = Math.random() < 0.45; z.gazeAt = home ? R(1.6, 4) : R(0.7, 2);
    z.gx = home ? 0 : R(-1, 1); z.gy = home ? 0 : R(-0.8, 0.5);
    if (Math.abs(z.gx) > 0.6 && Math.random() < 0.5 && z.blink <= 0) z.blink = 1;
  }
  if (z.sacAt < 0) { z.sacAt = R(0.25, 1.2); z.sx = R(-0.15, 0.15); z.sy = R(-0.12, 0.12); }
  const focus = asleep ? 0 : listen ? 0.2 : think ? 0.45 : walk || calm || ready || hello || happy ? 0.35 : 1;
  const gx = z.gx * focus * live + (think ? 0.7 : walk ? 1 : 0), gy = z.gy * focus * live + (think ? -1.25 : calm ? 0.15 : 0);

  // little jumps on top of the hover
  if (live) {
    z.hopAt -= dt;
    if ((ready || happy) && z.hops <= 0 && z.hopAt < 0) z.hops = ready && Math.random() < 0.5 ? 2 : 1;
    if (z.hops > 0 && z.jy >= 0 && z.hopAt < 0 && !asleep && !calm && !walk) {
      z.hops--; z.vy = -(hello ? 135 : ready ? R(95, 145) : 90); z.jy = -0.01; kick('sq', 2.4);
      z.hopAt = z.hops > 0 ? 0.4 : ready ? R(0.6, 1.5) : R(1.5, 3.2);
    }
    if (z.jy < 0) { z.vy += 620 * dt; z.jy += z.vy * dt; if (z.jy >= 0) { kick('sq', -z.vy * 0.034); kick('tall', z.vy * 1.1); z.jy = 0; z.vy = 0; } }
  } else z.jy = 0;

  z.breath += dt * 6.283 * sp('br', asleep ? 0.17 : calm ? 0.18 : ready || happy ? 0.62 : walk ? 0.5 : 0.29, 6, 5) * live;
  const breath = Math.sin(z.breath) * live + 0.2 * Math.sin(z.breath * 2 - 0.6) * live;
  z.step += dt * 6.283 * 1.15 * walk * live;
  const drift = (Math.sin(t * 0.61) + 0.6 * Math.sin(t * 1.03 + 1.2)) * live;
  const hover = sp('hover', asleep ? 3 : calm ? 15 : walk ? 21 : ready ? 20 : 18, 45, 9.5) + breath * (asleep ? 0.7 : 2.4) - z.jy + Math.abs(Math.sin(z.step)) * 7 * walk;
  const x = sp('x', drift * (asleep ? 0 : 1.4) + (walk ? 5 * Math.sin(z.step * 0.5) * live + 6 : 0), 40, 10);

  z.tiltAt -= dt;
  if (z.tiltAt < 0) { z.tiltAt = R(2.2, 5); z.tilt = -z.tilt; }
  const r = sp('r', (listen ? z.tilt * 7 : think ? -6 : walk ? 9 + 2.5 * Math.sin(z.step * 2) * live : hello ? 5 + 3 * Math.sin(t * 5.2) * live : joy ? 6 * Math.sin(t * 9) * live : ready ? 4 * Math.sin(t * 6.1) * live : asleep ? -3 : z.gx * 2) + drift * (asleep ? 0.2 : 1), 80, 11);
  const sq = sp('sq', asleep ? -0.1 : 0, 230, 13);
  const S = Math.max(-0.26, Math.min(0.2, sq + Math.min(0.07, Math.abs(z.vy) * 0.0005) + voice * 0.035));

  // the flame tip is the loosest part: it trails everything and flickers a little
  const flick = (Math.sin(t * 2.3) * 2.2 + Math.sin(t * 3.7 + 1) * 1.4 + Math.sin(t * 6.1 + 2) * 0.6) * live;
  const bend = sp('bend', (walk ? -84 : asleep ? 12 : think ? -9 : listen ? -5 - z.tilt * 4 : calm ? 3 : 0) + flick * (asleep ? 0.3 : 1) - vel('r') * 0.28 - vel('x') * 0.35, 62, 7.5);
  const tall = sp('tall', (asleep ? -21 : calm ? -3 : ready ? 7 : listen ? 5 : think ? 4 : walk ? -9 : 0) + voice * 17 + flick * 0.4 - z.vy * 0.07, 80, 7);
  const wob = sp('wob', flick * 0.3 + vel('sq') * 0.5, 120, 9), puff = sp('puff', breath * 1.2 + (asleep ? 5 : 0) + voice * 2, 90, 11);

  // light
  const glow = sp('glow', (asleep ? 0.3 : calm ? 0.72 : ready || joy ? 1.1 : hello ? 1 : listen ? 0.82 : 0.9) + voice * 0.55 + (breath * 0.05 + flick * 0.008), asleep ? 14 : 60, asleep ? 7 : 11);
  const ember = sp('ember', asleep, 14, 7.5), halo = sp('halo', 1 + voice * 0.28 + breath * 0.025 + joy * 0.08, 90, 10), ring = sp('ring', voice, 60, 7);

  // face
  const fx = sp('fx', gx * 6.5, 62, 12), fy = sp('fy', gy * 5 + (asleep ? 5 : 0), 62, 12);
  const px = sp('px', gx * 2.4 + z.sx * live * 2.4 * (1 - asleep), 1300, 66), py = sp('py', gy * 2.2 + z.sy * live * 2 * (1 - asleep), 1300, 66);
  z.blinkAt -= dt;
  if (z.blinkAt < 0) { z.blinkAt = calm ? R(2.4, 6) : R(1.5, 5.6); z.blink = 1; z.twice = Math.random() < 0.18 ? 1 : 0; }
  let bl = 0;
  if (z.blink > 0) {
    z.blink -= dt / (calm ? 0.34 : 0.19); const p = 1 - Math.max(0, z.blink); bl = p < 0.38 ? p / 0.38 : 1 - (p - 0.38) / 0.62;
    if (z.blink <= 0 && z.twice) { z.twice = 0; z.blinkAt = 0.07; }
  }
  if (still) bl = 0;
  const lid = Math.max(0, Math.min(1, Math.max(sp('lid', asleep ? 1 : calm ? 0.3 : 0, asleep || calm ? 26 : 90, asleep || calm ? 10 : 18), bl)));
  const smile = sp('smile', joy, 260, 28), wide = sp('wide', ready || listen || hello ? 1.1 : think ? 1.05 : 1, 120, 12);
  const mouth = sp('mouth', joy ? 1 : hello ? 0.85 : ready ? 0.75 : listen ? voice * 0.3 : 0, 190, 17) * (1 + joy * 0.12 * Math.sin(t * 17) * live);
  const grin = sp('grin', think ? 0.62 : asleep ? 0.72 : walk ? 1.12 : 1, 90, 13);

  // the companion spark
  z.orbit += dt * sp('ospd', joy ? 7.5 : ready ? 5.6 : hello ? 3.4 : walk ? 2.6 : think ? 2.1 : listen ? 1.2 : calm ? 0.65 : asleep ? 0.25 : 1.05, 9, 6) * live;
  const rad = sp('rad', asleep ? 74 : joy ? 92 : listen ? 84 : 88, 40, 8), wv = Math.sin(z.orbit);
  const ox = Math.cos(z.orbit) * rad, oy = wv * rad * 0.42 - Math.cos(z.orbit) * rad * 0.3;
  z.flow += dt * (0.55 + 0.1 * Math.sin(t)) * live;
  const wave = sp('wave', Math.sin(t * 9 + 0.5 * Math.sin(t * 2.1)) * (0.65 + 0.35 * Math.sin(t * 1.9)) * hello * live, 420, 24);
  const armL = sp('armL', joy ? 0.8 : ready ? 0.45 + 0.4 * Math.sin(t * 8) * live : walk ? 0.12 + 0.22 * Math.sin(z.step) * live : asleep ? -0.22 : listen ? 0.12 : 0, 110, 9);
  const armR = sp('armR', hello ? 0.95 : joy ? 0.8 : ready ? 0.45 - 0.4 * Math.sin(t * 8) * live : think ? 0.5 : walk ? 0.12 - 0.22 * Math.sin(z.step) * live : asleep ? -0.22 : listen ? 0.12 : 0, 110, 9) + wave * 0.3;
  return {
    x, y: -hover, r, sx: 1 - S * 0.7, sy: 1 + S, hover, bend: bend > 18 ? 18 + 14 * Math.tanh((bend - 18) / 14) : bend < -80 ? -80 + 12 * Math.tanh((bend + 80) / 12) : bend, tall: Math.max(-34, Math.min(30, tall)), wob, puff, glow: Math.max(0.1, glow), ember, halo, ring: Math.max(0, ring),
    fx, fy, px, py, lid, smile, wide, mouth: Math.max(0, mouth), grin, ox, oy, oz: wv, rad: rad / 80, os: (0.82 + 0.24 * wv) * (1 - 0.3 * asleep), trail: sp('trail', walk, 20, 8), flow: z.flow, armL, armR, wave,
  };
}
