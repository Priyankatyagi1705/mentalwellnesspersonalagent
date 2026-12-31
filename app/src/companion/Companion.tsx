import React, { memo, useCallback, useEffect, useId, useMemo, useRef, useState } from 'react';
import { AccessibilityActionEvent, GestureResponderEvent, Platform, View } from 'react-native';
import Animated, { cancelAnimation, Easing, SharedValue, useAnimatedProps, useAnimatedStyle, useFrameCallback, useReducedMotion, useSharedValue, withTiming } from 'react-native-reanimated';
import Svg, { Circle, Defs, Ellipse, G, LinearGradient, Path, RadialGradient, Stop } from 'react-native-svg';
import * as Haptics from 'expo-haptics';
import { lightPath, spark } from './shape';
import { Mood, newSim, Pose, Sim, step } from './sim';

export type { Mood } from './sim';
type T = { x?: number; y?: number; r?: number; sx?: number; sy?: number; o?: number };
type Get = (p: Pose) => T;
type Box = [number, number, number, number];
type Art = { k: number; u: string };
const INK = '#3b1730', AnimatedPath = Animated.createAnimatedComponent(Path);

function Sheet({ k, b, children }: { k: number; b: Box; children: React.ReactNode }) {
  return <Svg width={b[2] * k} height={b[3] * k} viewBox={b.join(' ')} style={{ position: 'absolute', left: b[0] * k, top: b[1] * k }}>{children}</Svg>;
}
/** A joint pinned at (x, y). Children draw around (0,0). */
function Bone({ P, k, x = 0, y = 0, g, children }: { P: SharedValue<Pose>; k: number; x?: number; y?: number; g: Get; children: React.ReactNode }) {
  const st = useAnimatedStyle(() => {
    const q = g(P.value);
    return { opacity: q.o ?? 1, transform: [{ translateX: (q.x ?? 0) * k }, { translateY: (q.y ?? 0) * k }, { rotate: `${q.r ?? 0}deg` }, { scaleX: q.sx ?? 1 }, { scaleY: q.sy ?? 1 }] };
  });
  return (
    <Animated.View style={[{ position: 'absolute', left: x * k - 1, top: y * k - 1, width: 2, height: 2 }, st]}>
      <View style={{ position: 'absolute', left: 1, top: 1, width: 0, height: 0 }}>{children}</View>
    </Animated.View>
  );
}
/** Soft light: stops follow a smooth falloff so there is no visible edge. */
const Glow = memo(({ k, u, rx, ry = rx, c0, c1, o = 1 }: Art & { rx: number; ry?: number; c0: string; c1: string; o?: number }) => (
  <Sheet k={k} b={[-rx, -ry, rx * 2, ry * 2]}>
    <Defs><RadialGradient id={u} cx="50%" cy="50%" rx="50%" ry="50%" fx="50%" fy="50%">
      <Stop offset="0" stopColor={c0} stopOpacity={o} /><Stop offset="0.3" stopColor={c0} stopOpacity={o * 0.62} /><Stop offset="0.55" stopColor={c1} stopOpacity={o * 0.27} /><Stop offset="0.78" stopColor={c1} stopOpacity={o * 0.08} /><Stop offset="1" stopColor={c1} stopOpacity="0" />
    </RadialGradient></Defs>
    <Ellipse cx="0" cy="0" rx={rx} ry={ry} fill={`url(#${u})`} />
  </Sheet>
));

/** The living outline. Drawn around (100,168), its resting point. */
const Body = memo(({ P, k, u }: Art & { P: SharedValue<Pose> }) => {
  const shape = useAnimatedProps(() => ({ d: lightPath(P.value.bend, P.value.tall, P.value.wob, P.value.puff, P.value.armL, P.value.armR) }));
  const ember = useAnimatedProps(() => ({ d: lightPath(P.value.bend, P.value.tall, P.value.wob, P.value.puff, P.value.armL, P.value.armR), fillOpacity: P.value.ember }));
  return (
    <Sheet k={k} b={[-112, -206, 224, 212]}>
      <Defs>
        <RadialGradient id={u + 'b'} gradientUnits="userSpaceOnUse" cx="94" cy="112" rx="98" ry="98" fx="90" fy="116">
          <Stop offset="0" stopColor="#fff3bf" /><Stop offset="0.28" stopColor="#ffe08a" /><Stop offset="0.52" stopColor="#ffb87c" /><Stop offset="0.74" stopColor="#ff8a5f" /><Stop offset="1" stopColor="#ff6b4a" />
        </RadialGradient>
        <RadialGradient id={u + 'e'} gradientUnits="userSpaceOnUse" cx="94" cy="124" rx="92" ry="92" fx="92" fy="130">
          <Stop offset="0" stopColor="#ffdc9c" /><Stop offset="0.35" stopColor="#ffab70" /><Stop offset="0.7" stopColor="#ee7a5b" /><Stop offset="1" stopColor="#cf5a58" />
        </RadialGradient>
        <LinearGradient id={u + 'r'} gradientUnits="userSpaceOnUse" x1="50" y1="30" x2="150" y2="168"><Stop offset="0" stopColor="#fff6dc" stopOpacity="0.95" /><Stop offset="0.45" stopColor="#ffe3b8" stopOpacity="0.25" /><Stop offset="1" stopColor="#ffd6c0" stopOpacity="0.7" /></LinearGradient>
      </Defs>
      <G transform="translate(-100 -168)">
        <AnimatedPath animatedProps={shape} d={lightPath()} fill={`url(#${u}b)`} />
        <AnimatedPath animatedProps={ember} d={lightPath()} fill={`url(#${u}e)`} fillOpacity={0} />
        <AnimatedPath animatedProps={shape} d={lightPath()} fill="none" stroke={`url(#${u}r)`} strokeWidth={1.2} />
      </G>
    </Sheet>
  );
});
const Eye = memo(({ k, u }: Art) => (
  <Sheet k={k} b={[-9, -12, 18, 24]}>
    <Defs><LinearGradient id={u} x1="0" y1="0" x2="0" y2="1"><Stop offset="0" stopColor="#2a0f26" /><Stop offset="0.6" stopColor={INK} /><Stop offset="1" stopColor="#8a3648" /></LinearGradient></Defs>
    <Ellipse cx="0" cy="0" rx="8.200" ry="11.200" fill={`url(#${u})`} />
  </Sheet>
));
const Glint = memo(({ k }: { k: number }) => <Sheet k={k} b={[-9, -12, 18, 24]}><Circle cx="2.200" cy="-4" r="2.900" fill="#fff" /><Circle cx="-2.500" cy="4" r="1.400" fill="#ffe9c9" fillOpacity={0.9} /></Sheet>);
const Arc = memo(({ k, up }: { k: number; up?: boolean }) => <Sheet k={k} b={[-13, -10, 26, 20]}><Path d={up ? 'M-8 4Q0 -8 8 4' : 'M-8 -2Q0 7 8 -2'} fill="none" stroke={INK} strokeWidth={3.6} strokeLinecap="round" /></Sheet>);
const Smile = memo(({ k }: { k: number }) => <Sheet k={k} b={[-12, -5, 24, 16]}><Path d="M-7.500 0Q0 7.500 7.500 0" fill="none" stroke={INK} strokeWidth={3} strokeLinecap="round" /></Sheet>);
const Laugh = memo(({ k }: { k: number }) => <Sheet k={k} b={[-13, -3, 26, 22]}><Path d="M-9.500 0.500C-10 -1 -8 -1.500 -7 -1.300Q0 0.600 7 -1.300C8 -1.500 10 -1 9.500 0.500C8.500 10 4.500 13.500 0 13.500C-4.500 13.500 -8.500 10 -9.500 0.500Z" fill={INK} /><Path d="M-5 10.500Q0 5.500 5 10.500Q3 13.400 0 13.400Q-3 13.400 -5 10.500Z" fill="#ff7d74" /></Sheet>);
const Cheeks = memo(({ k }: { k: number }) => <Sheet k={k} b={[-50, -10, 100, 20]}><Ellipse cx="-35" cy="0" rx="8" ry="5" fill="#ff6f57" fillOpacity={0.42} /><Ellipse cx="35" cy="0" rx="8" ry="5" fill="#ff5f4c" fillOpacity={0.42} /></Sheet>);
const Spark = memo(({ k }: { k: number }) => <Sheet k={k} b={[-10, -10, 20, 20]}><Path d={spark(9)} fill="#fff4cf" /><Circle cx="0" cy="0" r="3" fill="#fff" /></Sheet>);
const Ring = memo(({ k }: { k: number }) => <Sheet k={k} b={[-104, -104, 208, 208]}><Circle cx="0" cy="0" r="100" fill="none" stroke="#ffe3b0" strokeWidth={1.3} /></Sheet>);
/** The path the spark travels, drawn behind the body like a planet's ring. */
const ORBIT = 'M' + Array.from({ length: 73 }, (_, i) => { const a = (i / 36) * Math.PI, c = Math.cos(a) * 80, s = Math.sin(a) * 80; return `${c.toFixed(2)} ${(s * 0.42 - c * 0.3).toFixed(2)}`; }).join('L');
const Orbit = memo(({ k, u }: Art) => (
  <Sheet k={k} b={[-84, -60, 168, 120]}>
    <Defs><LinearGradient id={u} x1="0" y1="0" x2="1" y2="0"><Stop offset="0" stopColor="#ffd9a0" stopOpacity="0.15" /><Stop offset="0.5" stopColor="#ffe9c0" stopOpacity="0.5" /><Stop offset="1" stopColor="#fff2d4" stopOpacity="0.9" /></LinearGradient></Defs>
    <Path d={ORBIT} fill="none" stroke={`url(#${u})`} strokeWidth={1.1} />
  </Sheet>
));
const gPool: Get = (p) => { 'worklet'; const s = 1 - Math.min(0.4, (p.hover - 18) * 0.007); return { x: p.x, sx: s * (0.86 + p.glow * 0.16), sy: s, o: Math.min(1, p.glow * (1.15 - p.hover * 0.009)) }; };
const gHalo: Get = (p) => { 'worklet'; const s = p.halo * (0.8 + p.glow * 0.2); return { x: p.x, y: p.y, sx: s, sy: s, o: Math.min(1, p.glow * 0.85) }; };
const gOrbit: Get = (p) => { 'worklet'; return { x: p.x, y: p.y + 18, sx: p.rad, sy: p.rad, o: 0.6 * Math.min(1, p.glow) * (1 - p.ember * 0.6) }; };
const gRingB: Get = (p) => { 'worklet'; const s = 0.92 + p.ring * 0.3; return { x: p.x, y: p.y, sx: s, sy: s, o: Math.min(0.55, p.ring * 0.6) }; };
const gRoot: Get = (p) => { 'worklet'; return { x: p.x, y: p.y, r: p.r, sx: p.sx, sy: p.sy }; };
const gCore: Get = (p) => { 'worklet'; return { x: p.fx * 0.35, y: p.fy * 0.3, o: Math.max(0, Math.min(1, p.glow * 0.9 - p.ember * 0.3)) }; };
const gFace: Get = (p) => { 'worklet'; return { x: p.fx, y: p.fy }; };
const gEye: Get = (p) => { 'worklet'; return { x: p.px, y: p.py, sx: p.wide * (1 + p.lid * 0.12), sy: p.wide * (1 - p.lid * 0.72), o: p.smile > 0.5 || p.lid > 0.86 ? 0 : 1 }; };
const gGlint: Get = (p) => { 'worklet'; return { x: p.px * 0.4, y: p.py * 0.4 }; };
const gJoy: Get = (p) => { 'worklet'; return { sy: 0.4 + 0.6 * p.smile, o: p.smile > 0.5 ? 1 : 0 }; };
const gShut: Get = (p) => { 'worklet'; return { y: 2, o: p.lid > 0.86 && p.smile <= 0.5 ? 1 : 0 }; };
const gSmile: Get = (p) => { 'worklet'; return { x: p.px * 0.3, sx: p.grin, sy: p.grin, o: p.mouth > 0.22 ? 0 : 1 }; };
const gLaugh: Get = (p) => { 'worklet'; return { x: p.px * 0.3, sx: 0.55 + 0.45 * Math.min(1.1, p.mouth), sy: p.mouth, o: p.mouth > 0.22 ? 1 : 0 }; };
const gCheeks: Get = (p) => { 'worklet'; return { o: 0.55 + 0.45 * p.smile, y: -p.smile * 1.5 }; };
const gBack: Get = (p) => { 'worklet'; return { x: p.x + p.ox, y: p.y + 18 + p.oy, sx: p.os, sy: p.os, r: p.ox * 0.5, o: p.oz < 0 ? 0.85 - 0.4 * p.ember : 0 }; };
const gFront: Get = (p) => { 'worklet'; return { x: p.x + p.ox, y: p.y + 18 + p.oy, sx: p.os, sy: p.os, r: p.ox * 0.5, o: p.oz >= 0 ? 1 - 0.4 * p.ember : 0 }; };
const TRAIL = Array.from({ length: 9 }, (_, i): Get => (p) => {
  'worklet';
  const f = p.flow + i / 9, v = f - Math.floor(f), s = (1 - v * 0.75) * (1.15 - (i % 3) * 0.24);
  return { x: p.x - 26 - v * 118, y: p.y + 6 * Math.sin(v * 5 + i * 2) + ((i * 37) % 5 - 2) * 9 * (0.3 + v), sx: s * 1.35, sy: s, o: p.trail * Math.min(1, v * 6) * (1 - v) * 0.95 };
});

const Rig = memo(({ P, k, u }: Art & { P: SharedValue<Pose> }) => {
  const b = { P, k };
  const mote = <><Glow k={k} u={u + 'mg'} rx={22} c0="#ffe7a6" c1="#ffb27a" o={0.85} /><Spark k={k} /></>;
  const eye = (x: number, id: string) => (
    <>
      <Bone {...b} x={x} g={gEye}><Eye k={k} u={u + id} /><Bone {...b} g={gGlint}><Glint k={k} /></Bone></Bone>
      <Bone {...b} x={x} g={gJoy}><Arc k={k} up /></Bone>
      <Bone {...b} x={x} g={gShut}><Arc k={k} /></Bone>
    </>
  );
  return (
    <>
      <Bone {...b} x={100} y={194} g={gPool}><Glow k={k} u={u + 'p1'} rx={112} ry={17} c0="#ffc27a" c1="#ff8a5a" o={0.75} /><Glow k={k} u={u + 'p2'} rx={50} ry={7} c0="#fff0b8" c1="#ffd08a" o={0.8} /></Bone>
      <Bone {...b} x={100} y={108 + 26} g={gHalo}><Glow k={k} u={u + 'h1'} rx={140} c0="#ffb676" c1="#ff7f5c" o={0.72} /></Bone>
      <Bone {...b} x={100} y={126} g={gOrbit}><Orbit k={k} u={u + 'o'} /></Bone>
      <Bone {...b} x={100} y={108 + 26} g={gRingB}><Ring k={k} /></Bone>
      {TRAIL.map((g, i) => <Bone key={i} {...b} x={92} y={134} g={g}><Glow k={k} u={`${u}t${i}`} rx={27} c0={i % 2 ? '#fff0b8' : '#ffd08a'} c1="#ff9a66" o={0.95} /></Bone>)}
      <Bone {...b} x={100} y={126} g={gBack}>{mote}</Bone>
      <Bone {...b} x={100} y={196} g={gRoot}>
        <Body P={P} k={k} u={u} />
        <Bone {...b} x={-5} y={-50} g={gCore}><Glow k={k} u={u + 'c'} rx={50} ry={46} c0="#fffbe6" c1="#fff0b0" o={0.85} /></Bone>
        <Bone {...b} x={-1} y={-60} g={gFace}>
          <Bone {...b} y={16} g={gCheeks}><Cheeks k={k} /></Bone>
          {eye(-19, 'i')}{eye(19, 'j')}
          <Bone {...b} y={15} g={gSmile}><Smile k={k} /></Bone>
          <Bone {...b} y={14} g={gLaugh}><Laugh k={k} /></Bone>
        </Bone>
      </Bone>
      <Bone {...b} x={100} y={126} g={gFront}>{mote}</Bone>
    </>
  );
});

type Puff = { id: number; a: number; d: number; s: number; delay: number; warm: boolean };
function Fleck({ p, k }: { p: Puff; k: number }) {
  const q = useSharedValue(0);
  useEffect(() => { const h = setTimeout(() => { q.value = withTiming(1, { duration: 1100, easing: Easing.out(Easing.cubic) }); }, p.delay); return () => { clearTimeout(h); cancelAnimation(q); }; }, []);
  const st = useAnimatedStyle(() => {
    const v = q.value, s = (v < 0.15 ? v / 0.15 : 1 - (v - 0.15) * 0.7);
    return { opacity: v <= 0 ? 0 : v > 0.5 ? 1 - (v - 0.5) / 0.5 : 1, transform: [{ translateX: Math.cos(p.a) * (54 + p.d * v) * k }, { translateY: (Math.sin(p.a) * (50 + p.d * v) + 26 * v * v) * k }, { rotate: `${v * 150 * (p.a > -1.57 ? 1 : -1)}deg` }, { scale: s }] };
  });
  return <Animated.View style={[{ position: 'absolute', left: (100 - p.s) * k, top: (112 - p.s) * k }, st]}><Svg width={p.s * 2 * k} height={p.s * 2 * k} viewBox="-10 -10 20 20"><Path d={spark(10)} fill={p.warm ? '#ffb27a' : '#fff0b8'} /></Svg></Animated.View>;
}

export interface CompanionProps {
  /** Side of the square box, in points. The bottom edge is the ground its light falls on. */
  size?: number;
  mood?: Mood;
  /** Makes it pettable: tap or stroke. Without it touches pass through to whatever is beneath. */
  onPet?: () => void;
  /** Live voice level, 0 to 1: it brightens, stretches and rings with the voice. */
  level?: SharedValue<number>;
}
export function Companion({ size = 180, mood = 'idle', onPet, level }: CompanionProps) {
  const k = size / 200, u = 'c' + useId().replace(/[^a-zA-Z0-9]/g, ''), still = useReducedMotion();
  const first = useMemo(() => step(newSim(mood), mood, 1 / 60, 0, 0, still), []);
  const P = useSharedValue<Pose>(first), sim = useSharedValue<Sim | null>(null), m = useSharedValue<Mood>(mood), pets = useSharedValue(0);
  useEffect(() => { m.value = mood; }, [mood]);
  useFrameCallback((f) => {
    'worklet';
    let z = sim.value;
    if (!z) { z = newSim(m.value); sim.value = z; }
    P.value = step(z, m.value, (f.timeSincePreviousFrame ?? 16) / 1000, level ? level.value : 0, pets.value, still);
  });
  const [puffs, setPuffs] = useState<Puff[]>([]);
  const n = useRef(0), timers = useRef<ReturnType<typeof setTimeout>[]>([]);
  useEffect(() => () => timers.current.forEach(clearTimeout), []);
  const pet = useCallback((soft: boolean) => {
    pets.value = pets.value + 1;
    if (Platform.OS !== 'web') (soft ? Haptics.selectionAsync() : Haptics.impactAsync(Haptics.ImpactFeedbackStyle.Light)).catch(() => {});
    if (still) return;
    const c = soft ? 4 : 9, made = Array.from({ length: c }, (_, i): Puff => ({ id: ++n.current, a: -Math.PI * (0.02 + 0.96 * ((i + Math.random() * 0.8) / c)), d: 34 + Math.random() * 46, s: 6 + Math.random() * 7, delay: i * 14, warm: i % 3 === 0 }));
    setPuffs((a) => [...a.slice(-14), ...made]);
    timers.current.push(setTimeout(() => setPuffs((a) => a.filter((p) => !made.includes(p))), 1400));
  }, [still]);
  const touch = useRef({ x: 0, y: 0, d: 0, at: 0 }), on = !!onPet;
  const hands = on ? {
    onStartShouldSetResponder: () => true,
    onResponderGrant: (e: GestureResponderEvent) => { touch.current = { x: e.nativeEvent.pageX, y: e.nativeEvent.pageY, d: 0, at: Date.now() }; pet(false); },
    onResponderMove: (e: GestureResponderEvent) => {
      const h = touch.current, { pageX, pageY } = e.nativeEvent;
      h.d += Math.hypot(pageX - h.x, pageY - h.y); h.x = pageX; h.y = pageY;
      if (h.d > 34 && Date.now() - h.at > 330) { h.d = 0; h.at = Date.now(); pet(true); }
    },
    onResponderRelease: () => onPet?.(),
  } : {};
  return (
    <View
      accessible accessibilityLabel="Companion" accessibilityRole={on ? 'button' : 'image'} accessibilityActions={on ? [{ name: 'activate', label: 'Pet' }] : undefined}
      onAccessibilityAction={on ? (e: AccessibilityActionEvent) => { if (e.nativeEvent.actionName === 'activate') { pet(false); onPet?.(); } } : undefined}
      pointerEvents={on ? 'box-only' : 'none'} style={{ width: size, height: size }} {...hands}
    >
      <View pointerEvents="none" style={{ position: 'absolute', left: 0, top: 0 }}>
        <Rig P={P} k={k} u={u} />
        {puffs.map((p) => <Fleck key={p.id} p={p} k={k} />)}
      </View>
    </View>
  );
}
