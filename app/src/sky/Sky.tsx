import React, { useMemo, useState } from 'react';
import { PixelRatio, StyleSheet, useWindowDimensions, View } from 'react-native';
import { Canvas, Circle, Fill, Group, LinearGradient, Path, Oval, Points, RadialGradient, rect, Shader, Skia, SkPath, vec } from '@shopify/react-native-skia';
import { SharedValue, useDerivedValue, useFrameCallback, useReducedMotion, useSharedValue } from 'react-native-reanimated';
import { BODY, CHEEKS, EYES, SMILE } from './friend';
import { scheduleOnRN } from 'react-native-worklets';
import { GOLD, GOLD_LINES, GROUND, STARS, world } from '../world';
import { moonAt, paletteAt, ss, sunAt } from './palette';
import { skyEffect } from './shader';

type Clock = SharedValue<number>;
/** Small seeded random so the world is the same on every launch. */
const rng = (seed: number) => () => { seed = (seed * 16807) % 2147483647; return seed / 2147483647; };
const nightAt = (h: number) => { 'worklet'; return ss(18.5, 20.6, h); };

/** Backing resolution of the painted layer. Sky steps down by itself if frames run long. */
const SCALE = [2, 2.7, 3.6];

/** The living world. `lite` starts on the cheapest path. `time` freezes the clock, for screenshots only. */
export function Sky({ time, lite = false }: { time?: number; lite?: boolean }) {
  const { width: W, height: H } = useWindowDimensions();
  const calm = useReducedMotion();
  const [level, setLevel] = useState(lite ? 2 : 0);
  const t = useSharedValue(time ?? 20), slow = useSharedValue(0), owed = useSharedValue(0);
  // the finale keeps its own unhurried time, however fast `gold` arrives
  const joy = useSharedValue(0);
  useFrameCallback((f) => {
    'worklet';
    if (time !== undefined) { t.value = time; joy.value = ss(11.5, 12, world.gold.value); return; }
    const ms = f.timeSincePreviousFrame ?? 16;
    // frames over budget add up, good ones pay it back; about a second of trouble drops one level
    if (f.timeSinceFirstFrame > 2500 && ms < 250) {
      slow.value = Math.max(0, slow.value + (ms > 22 ? 1 : -0.35));
      if (slow.value > 40 && level < 2) { slow.value = -1e9; scheduleOnRN(setLevel, level + 1); return; }
    }
    // the cheapest path, and Reduce Motion, repaint at half rate
    owed.value += Math.min(ms, 50);
    if (owed.value < (level === 2 || calm ? 30 : 7)) return;
    const dt = owed.value / 1000;
    owed.value = 0;
    const goal = world.gold.value > 11.5 ? 1 : 0;
    if (joy.value !== goal) joy.value = goal ? Math.min(1, joy.value + dt / 5) : Math.max(0, joy.value - dt / 0.8);
    t.value = (t.value + dt * (calm ? 0.06 : 1)) % 3600;
  });
  // Clouds and light are soft, so paint them on a smaller surface and let the compositor scale it up.
  const q = PixelRatio.get() >= 3 ? SCALE[level] : SCALE[level] * 0.75;
  const w = Math.ceil(W / q), h = Math.ceil(H / q);

  const uniforms = useDerivedValue(() => {
    const hr = world.hour.value, T = t.value, c = paletteAt(hr);
    // one slow lantern glow about every 7 seconds, never a flash
    const cyc = T / 7.3, n = Math.floor(cyc), u = (cyc - n) * 7.3;
    const flash = calm ? 0 : ss(0, 0.7, u) * (1 - ss(0.8, 2.6, u)) * world.storm.value * (1 - 0.7 * world.part.value);
    return {
      res: [w, h], t: T, pal0: c.slice(0, 3), pal1: c.slice(3, 6), pal2: c.slice(6, 9), pal3: c.slice(9, 12), pal4: c.slice(12, 15), pal5: c.slice(15, 18), pal6: c.slice(18, 21), pal7: c.slice(21, 24),
      sun: sunAt(hr), moon: moonAt(hr), night: nightAt(hr),
      storm: world.storm.value, part: world.part.value, voice: world.voice.value, lift: world.lift.value,
      link: world.link.value, aurora: world.aurora.value, flash, flashX: 0.2 + 0.65 * ((n * 0.618) % 1),
      tilt: [world.tiltX.value, world.tiltY.value], ground: world.ground.value, joy: joy.value,
    };
  });

  const above = useDerivedValue(() => rect(0, 0, W, world.ground.value * H - 1));

  return (
    <View style={[StyleSheet.absoluteFill, { overflow: 'hidden', backgroundColor: '#14304f' }]} pointerEvents="none">
      <View style={{ position: 'absolute', left: 0, top: 0, width: w, height: h, transformOrigin: 'top left', transform: [{ scale: q }] }}>
        <Canvas style={{ width: w, height: h }} opaque>
          {skyEffect && <Fill><Shader source={skyEffect} uniforms={uniforms} /></Fill>}
        </Canvas>
      </View>
      <Canvas style={{ position: 'absolute', left: 0, top: 0, width: W, height: H }}>
        <Group clip={above}>
          <SmallStars W={W} H={H} t={t} />
          <Pelicans W={W} H={H} t={t} />
        </Group>
        <GoldFriend W={W} H={H} t={t} joy={joy} calm={calm} />
        <Constellation W={W} H={H} />
        {STARS.map((s, i) => <Radiant key={i} i={i} x={s[0] * W} y={s[1] * H} s={W / 393} t={t} />)}
        <Grass W={W} H={H} t={t} />
      </Canvas>
    </View>
  );
}

function SmallStars({ W, H, t }: { W: number; H: number; t: Clock }) {
  const groups = useMemo(() => {
    const r = rng(77);
    return Array.from({ length: 6 }, (_, g) => {
      const p = Skia.PathBuilder.Make();
      for (let i = 0; i < 22; i++) p.addCircle(r() * W, Math.pow(r(), 1.25) * H * 0.64, (g < 4 ? 0.35 : 0.65) + r() * 0.45);
      return p.build();
    });
  }, [W, H]);
  const move = useDerivedValue(() => [{ translateX: world.tiltX.value * 0.12 }, { translateY: world.tiltY.value * 0.12 }]);
  return <Group transform={move}>{groups.map((p, i) => <Twinkle key={i} p={p} i={i} t={t} />)}</Group>;
}
function Twinkle({ p, i, t }: { p: SkPath; i: number; t: Clock }) {
  const o = useDerivedValue(() =>
    nightAt(world.hour.value) * (1 - ss(0, 0.6, world.storm.value)) * (0.62 + 0.36 * Math.sin(t.value * (0.7 + i * 0.23) + i * 2.1)));
  return <Path path={p} color={i % 3 === 0 ? '#ffe9cf' : i % 3 === 1 ? '#ffffff' : '#cfe6ff'} opacity={o} />;
}

/** A lens flare: four needle-thin rays. */
const flare = (R: number, r: number) => {
  const p = Skia.PathBuilder.Make();
  for (let k = 0; k < 8; k++) {
    const a = (k * Math.PI) / 4 - Math.PI / 2, d = k % 2 ? r : R;
    if (k) p.lineTo(Math.cos(a) * d, Math.sin(a) * d); else p.moveTo(Math.cos(a) * d, Math.sin(a) * d);
  }
  p.close();
  return p.build();
};
const BIG = flare(36, 2.6), TURNED = flare(17, 1.8), SMALL = flare(15, 1.7);
const FADE = ['rgba(255,255,255,1)', 'rgba(226,241,255,0.75)', 'rgba(190,222,255,0)'], GOLDFADE = ['#fffdf2', 'rgba(255,222,140,0.8)', 'rgba(255,196,96,0)'];

function Radiant({ i, x, y, s, t }: { i: number; x: number; y: number; s: number; t: Clock }) {
  const lit = useDerivedValue(() => {
    const a = Math.min(1, Math.max(0, world.stars.value - i));
    return i === 3 ? Math.max(a, ss(0.9, 1, world.lift.value)) : a;
  });
  // a bloom as it arrives, and another when the line completes
  const bloom = useDerivedValue(() => {
    const arrive = Math.sin(Math.PI * lit.value);
    const k = Math.min(1, Math.max(0, (world.link.value - 0.9) / 0.1));
    return arrive + 0.45 * k;
  });
  const tf = useDerivedValue(() => {
    const k = s * lit.value * (1 + 0.06 * Math.sin(t.value * 1.3 + i * 1.9) + 0.45 * bloom.value);
    return [{ translateX: x }, { translateY: y }, { scale: Math.max(k, 0.001) }];
  });
  const glow = useDerivedValue(() => Math.min(1, lit.value * (0.72 + 0.1 * Math.sin(t.value * 1.7 + i) + 0.3 * bloom.value)));
  return (
    <Group transform={tf} opacity={lit}>
      <Circle c={vec(0, 0)} r={46} opacity={glow}>
        <RadialGradient c={vec(0, 0)} r={46} colors={['rgba(255,244,214,0.85)', 'rgba(190,226,255,0.32)', 'rgba(150,200,255,0.09)', 'rgba(150,200,255,0)']} positions={[0, 0.18, 0.48, 1]} />
      </Circle>
      <Path path={BIG}><RadialGradient c={vec(0, 0)} r={33} colors={FADE} positions={[0, 0.3, 1]} /></Path>
      <Path path={TURNED} transform={[{ rotate: Math.PI / 4 }]} opacity={0.7}><RadialGradient c={vec(0, 0)} r={15} colors={FADE} positions={[0, 0.3, 1]} /></Path>
      <Circle c={vec(0, 0)} r={7}><RadialGradient c={vec(0, 0)} r={7} colors={['#ffffff', '#ffffff', 'rgba(255,250,235,0)']} positions={[0, 0.42, 1]} /></Circle>
    </Group>
  );
}

function Constellation({ W, H }: { W: number; H: number }) {
  const path = useMemo(() => {
    const p = Skia.PathBuilder.Make();
    STARS.forEach(([x, y], i) => (i ? p.lineTo(x * W, y * H) : p.moveTo(x * W, y * H)));
    return p.build();
  }, [W, H]);
  const o = useDerivedValue(() => ss(0, 0.03, world.link.value) * (0.7 + 0.3 * ss(0.92, 1, world.link.value)));
  return <Path path={path} style="stroke" strokeWidth={1.4} strokeCap="round" strokeJoin="round" color="#f2faff" start={0} end={world.link} opacity={o} />;
}

const DUST = (() => { const r = rng(909); return Array.from({ length: 54 }, () => [r(), r(), r(), r()]); })();

/** Twelve good evenings. The last star finishes the smile, and it was Companion all along. */
function GoldFriend({ W, H, t, joy, calm }: { W: number; H: number; t: Clock; joy: Clock; calm: boolean }) {
  const lines = useMemo(() => {
    const p = Skia.PathBuilder.Make();
    GOLD_LINES.forEach(([a, b]) => {
      p.moveTo(GOLD[a][0] * W, GOLD[a][1] * H);
      p.lineTo(GOLD[b][0] * W, GOLD[b][1] * H);
    });
    return p.build();
  }, [W, H]);
  const fit = useMemo(() => [{ scaleX: W / 393 }, { scaleY: H / 852 }], [W, H]);
  // 1: star to star. 2: the outline flows through them. 3: he fills with light and wags.
  const join = useDerivedValue(() => ss(0, 0.42, joy.value));
  const lineO = useDerivedValue(() => ss(0, 0.03, joy.value) * (1 - 0.72 * ss(0.55, 0.85, joy.value)) * 0.85);
  const lineSoft = useDerivedValue(() => lineO.value * 0.2);
  const draw = useDerivedValue(() => ss(0.34, 0.74, joy.value));
  const o = useDerivedValue(() => ss(0.34, 0.4, joy.value));
  const o1 = useDerivedValue(() => o.value * (0.92 + 0.08 * Math.sin(t.value * 1.6)));
  const o2 = useDerivedValue(() => o.value * (0.24 + 0.05 * Math.sin(t.value * 1.6)));
  const o3 = useDerivedValue(() => o.value * (0.09 + 0.03 * Math.sin(t.value * 1.6)));
  const fill = useDerivedValue(() => ss(0.62, 0.95, joy.value) * (0.9 + 0.1 * Math.sin(t.value * 1.2)));
  const face = useDerivedValue(() => ss(0.68, 0.86, joy.value) * 0.9);
  // once awake he sways like a small flame, with a hop of delight first
  const dance = useDerivedValue(() => {
    const j = ss(0.8, 1, joy.value), hop = calm ? 0 : Math.sin(Math.PI * ss(0.74, 0.92, joy.value));
    const T = calm ? 0 : t.value;
    return [{ translateY: -16 * hop - 3 * j * Math.sin(T * 1.5) }, { skewX: 0.045 * j * Math.sin(T * 1.1) }, { scaleX: 1 - 0.03 * hop }, { scaleY: 1 + 0.05 * hop + 0.012 * j * Math.sin(T * 1.5 + 1) }];
  });
  // now and then, a slow happy blink
  const eye = useDerivedValue(() => {
    const u = t.value % 4.7;
    return [{ scaleY: calm ? 1 : 1 - 0.88 * ss(0, 0.09, u) * (1 - ss(0.12, 0.26, u)) }];
  });
  const a = useDerivedValue(() => ((t.value * 0.13) % 1.3) - 0.1);
  const gs = useDerivedValue(() => Math.min(1, Math.max(0, a.value - 0.06)));
  const ge = useDerivedValue(() => Math.min(1, Math.max(0.0001, a.value + 0.02)));
  const glint = useDerivedValue(() => ss(0.85, 1, joy.value) * (a.value < 1.02 ? 1 : 0));
  const dust = (from: number, to: number, j: number, T: number) => {
    'worklet';
    const burst = 1 - Math.pow(1 - ss(0.55, 1, j), 2), out = [];
    for (let i = from; i < to; i++) {
      const d = DUST[i], life = (T * (0.03 + 0.03 * d[2]) + d[3]) % 1, an = d[0] * 6.283;
      const rad = (0.1 + 0.42 * Math.sqrt(d[1])) * burst;
      out.push({ x: (0.5 + Math.cos(an) * rad + 0.012 * Math.sin(T * 0.8 + i)) * W, y: 0.43 * H + Math.sin(an) * rad * W * 1.1 - (life - 0.5) * 60 });
    }
    return out;
  };
  const dA = useDerivedValue(() => dust(0, 18, joy.value, t.value)), dB = useDerivedValue(() => dust(18, 36, joy.value, t.value)), dC = useDerivedValue(() => dust(36, 54, joy.value, t.value));
  const seen = useDerivedValue(() => ss(0.55, 0.65, joy.value));
  const wA = useDerivedValue(() => seen.value * (0.55 + 0.4 * Math.sin(t.value * 1.9)));
  const wB = useDerivedValue(() => seen.value * (0.55 + 0.4 * Math.sin(t.value * 2.3 + 2)));
  const wC = useDerivedValue(() => seen.value * (0.5 + 0.35 * Math.sin(t.value * 1.4 + 4)));
  const ink = { style: 'stroke', strokeCap: 'round', strokeJoin: 'round' } as const;
  return (
    <Group>
      <Points points={dA} mode="points" style="stroke" strokeCap="round" strokeWidth={2.4} color="#ffdf96" opacity={wA} />
      <Points points={dB} mode="points" style="stroke" strokeCap="round" strokeWidth={1.7} color="#fff1cc" opacity={wB} />
      <Points points={dC} mode="points" style="stroke" strokeCap="round" strokeWidth={3.2} color="#ffc267" opacity={wC} />
      <Group origin={vec(W / 2, H * 0.58)} transform={dance}>
        <Path path={lines} {...ink} strokeWidth={6} color="#ffb84e" end={join} opacity={lineSoft} />
        <Path path={lines} {...ink} strokeWidth={1.2} color="#ffe9b8" end={join} opacity={lineO} />
        <Group transform={fit}>
          <Path path={BODY} opacity={fill}><RadialGradient c={vec(196, 396)} r={172} colors={['rgba(255,234,172,1)', 'rgba(255,186,88,0.80)', 'rgba(255,132,62,0.46)']} positions={[0, 0.5, 1]} /></Path>
          <Path path={BODY} {...ink} strokeWidth={15} color="#ffb04a" end={draw} opacity={o3} />
          <Path path={BODY} {...ink} strokeWidth={6} color="#ffca70" end={draw} opacity={o2} />
          <Path path={BODY} {...ink} strokeWidth={2} color="#fff0c8" end={draw} opacity={o1} />
          <Path path={BODY} {...ink} strokeWidth={3.4} color="#fffdf2" start={gs} end={ge} opacity={glint} />
          <Group opacity={face}>
            {CHEEKS.map(([x, y], i) => <Circle key={i} c={vec(x, y)} r={24}><RadialGradient c={vec(x, y)} r={24} colors={['rgba(255,122,92,0.55)', 'rgba(255,122,92,0)']} /></Circle>)}
            {EYES.map(([x, y], i) => (
              <Group key={i} origin={vec(x, y)} transform={eye}>
                <Oval x={x - 9} y={y - 13} width={18} height={26} color="#3a2036" />
                <Circle c={vec(x + 3, y - 5)} r={3.6} color="#fffaf0" />
              </Group>
            ))}
          </Group>
          <Path path={SMILE} {...ink} strokeWidth={13} color="#ffca70" end={draw} opacity={o2} />
          <Path path={SMILE} {...ink} strokeWidth={4.4} color="#fffaf0" end={draw} opacity={o1} />
        </Group>
        {GOLD.map((g, i) => <GoldStar key={i} i={i} x={g[0] * W} y={g[1] * H} s={W / 393} t={t} joy={joy} />)}
      </Group>
    </Group>
  );
}
function GoldStar({ i, x, y, s, t, joy }: { i: number; x: number; y: number; s: number; t: Clock; joy: Clock }) {
  const lit = useDerivedValue(() => Math.min(1, Math.max(0, world.gold.value - i)));
  const tf = useDerivedValue(() => {
    const l = lit.value, j = joy.value;
    // each star jumps as the line reaches it
    const hit = Math.max(0, 1 - Math.abs(ss(0, 0.42, j) * 12 - i) * 0.6) * (j > 0 && j < 0.45 ? 1 : 0);
    const k = s * (ss(0, 0.6, l) * (1 + 0.9 * Math.sin(Math.PI * l) + 0.5 * hit) + l * (0.05 + 0.1 * j) * Math.sin(t.value * 2.1 + i * 1.7));
    return [{ translateX: x }, { translateY: y }, { scale: Math.max(k, 0.001) }];
  });
  const ringR = useDerivedValue(() => 4 + 24 * lit.value);
  const ringO = useDerivedValue(() => (lit.value > 0 ? (1 - lit.value) * 0.8 : 0));
  const o = useDerivedValue(() => lit.value * (i > 6 ? 1 - ss(0.66, 0.84, joy.value) : 1));
  return (
    <Group transform={tf} opacity={o}>
      <Circle c={vec(0, 0)} r={26}>
        <RadialGradient c={vec(0, 0)} r={26} colors={['rgba(255,214,120,0.75)', 'rgba(255,184,84,0.24)', 'rgba(255,170,70,0)']} positions={[0, 0.28, 1]} />
      </Circle>
      <Path path={SMALL}><RadialGradient c={vec(0, 0)} r={14} colors={GOLDFADE} positions={[0, 0.3, 1]} /></Path>
      <Circle c={vec(0, 0)} r={5}><RadialGradient c={vec(0, 0)} r={5} colors={['#fffdf4', '#fff3cf', 'rgba(255,214,120,0)']} positions={[0, 0.45, 1]} /></Circle>
      <Circle c={vec(0, 0)} r={ringR} style="stroke" strokeWidth={1} color="#ffe2a0" opacity={ringO} />
    </Group>
  );
}

/** Brown pelicans riding the wind home, in the loose line you see every evening at Ocean Beach. */
const WINGS = Skia.Path.MakeFromSVGString('M-11 -1.6 C-7.5 -4.6 -3.6 -3.4 -0.6 -0.4 L2.4 -0.9 L0.6 0.4 C3.4 -3.2 7.4 -4.4 11 -1.2 C7 -2.6 4 -1.4 1.2 1.6 C0.4 2.2 -0.6 2.2 -1.2 1.5 C-3.8 -1.6 -7 -2.8 -11 -1.6 Z')!;
function Pelicans({ W, H, t }: { W: number; H: number; t: Clock }) {
  const o = useDerivedValue(() => 0.62 * (1 - ss(18, 19, world.hour.value)) * (1 - ss(0, 0.4, world.storm.value)));
  const tf = useDerivedValue(() => {
    const k = (t.value % 64) / 64;
    return [{ translateX: -W * 0.3 + W * 1.9 * k + world.tiltX.value * 0.3 }, { translateY: H * (0.6 - 0.05 * k) + 5 * Math.sin(t.value * 0.4) }];
  });
  return <Group transform={tf} opacity={o}>{[0, 1, 2, 3, 4].map((i) => <Pelican key={i} i={i} t={t} />)}</Group>;
}
function Pelican({ i, t }: { i: number; t: Clock }) {
  const tf = useDerivedValue(() => {
    const beat = Math.sin(t.value * 4.2 - i * 0.7), glide = ss(-0.2, 0.5, Math.sin(t.value * 0.5 - i * 0.12));
    const k = 0.95 - i * 0.09;
    return [{ translateX: -i * 21 }, { translateY: -i * 6 + (i % 2) * 3 }, { scaleX: k }, { scaleY: k * (1 - glide * (0.6 - 0.75 * beat)) }];
  });
  return <Path path={WINGS} color="#241a35" transform={tf} />;
}

/** Dune grass in clumps. Each clump leans as one, so a gust crosses the beach. */
function Grass({ W, H, t }: { W: number; H: number; t: Clock }) {
  const clumps = useMemo(() => {
    const r = rng(4242), s = W / 393;
    const make = (cx: number, base: number, n: number, spread: number, tall: number) => {
      const p = Skia.PathBuilder.Make();
      for (let i = 0; i < n; i++) {
        const u = r() * 2 - 1, x = cx * W + u * spread * W, len = tall * s * (0.45 + 0.55 * r()) * (1 - 0.35 * u * u);
        const lean = (0.14 + u * 0.3 + (r() - 0.5) * 0.5) * len, wd = (0.55 + r() * 0.65) * s, y = base * H + r() * r() * 20;
        p.moveTo(x, y);
        p.quadTo(x - wd * 1.9 + lean * 0.1, y - len * 0.6, x + lean, y - len);
        p.quadTo(x + wd * 1.9 + lean * 0.2, y - len * 0.5, x, y);
        p.close();
      }
      return { p: p.build(), x: cx * W, y: base * H };
    };
    const g = GROUND;
    return [
      make(0.01, g + 0.006, 46, 0.08, 96), make(0.11, g + 0.012, 44, 0.09, 66), make(0.2, g + 0.012, 26, 0.06, 38),
      make(0.82, g + 0.012, 26, 0.06, 36), make(0.91, g + 0.012, 44, 0.08, 62), make(1.0, g + 0.006, 46, 0.08, 90),
      make(-0.02, 1.015, 34, 0.12, 120), make(1.03, 1.015, 34, 0.12, 110),
    ];
  }, [W, H]);
  const color = useDerivedValue(() => {
    const c = paletteAt(world.hour.value), k = (0.52 + 0.2 * (1 - ss(17, 19, world.hour.value))) * (1 - 0.2 * world.storm.value);
    return Skia.Color(`rgb(${Math.round(c[21] * 255 * k)},${Math.round(c[22] * 255 * k)},${Math.round(c[23] * 255 * k)})`);
  });
  const move = useDerivedValue(() => [{ translateX: -world.tiltX.value * 0.5 }, { translateY: (world.ground.value - GROUND) * H + Math.max(0, GROUND - world.ground.value) * 34 }]);
  return (
    <Group color={color}>
      <Group transform={move}>{clumps.slice(0, 6).map((c, i) => <Clump key={i} {...c} i={i} t={t} />)}</Group>
      {clumps.slice(6).map((c, i) => <Clump key={i} {...c} i={i + 6} t={t} />)}
    </Group>
  );
}
function Clump({ p, x, y, i, t }: { p: SkPath; x: number; y: number; i: number; t: Clock }) {
  const tf = useDerivedValue(() => {
    const T = t.value, gust = 1 + 1.3 * world.storm.value * (1 - 0.6 * world.part.value);
    return [{ skewX: -(0.05 * gust + (0.055 * Math.sin(T * 1.1 - x * 0.012) + 0.03 * Math.sin(T * 2.7 - x * 0.02 + i)) * gust) }];
  });
  return <Path path={p} origin={vec(x, y)} transform={tf} />;
}
