import { useEffect, useState } from 'react';
import { Pressable, Switch, TextInput, View } from 'react-native';
import Animated, { FadeIn, FadeInDown, useAnimatedStyle, useReducedMotion, useSharedValue, withDelay, withRepeat, withSequence, withSpring, withTiming } from 'react-native-reanimated';
import { C, F } from '../theme';
import { feel } from '../haptics';
import { Btn, Glass, Say, Sub, T } from '../ui/kit';
import { Logo } from '../companion/Logo';
import { StageProps } from '../flow';

export function Hello({ next }: StageProps) {
  return (
    <>
      <View><Animated.View entering={FadeIn.duration(900)} style={{ marginBottom: 18 }}><Logo size={34} wordmark /></Animated.View><Say size={44} delay={400}>Hi, I’m your Companion.</Say><Sub>I learn your hard hours, and get there first.</Sub></View>
      <View style={{ gap: 6 }}><Btn label="Set up" onPress={next} /></View>
    </>
  );
}

const SOURCES: [string, string][] = [
  ['Messages', 'One chat you pick'], ['Calendar', 'Your evenings'], ['Sleep', 'When you fell asleep'], ['Voice notes', 'Only what you record'], ['Sky and weather', 'Near your home'],
];
export function Sources({ next }: StageProps) {
  const [on, set] = useState([true, true, true, true, true]);
  return (
    <>
      <View><Say>What can I see?</Say><Sub>You can turn any of these off.</Sub></View>
      <View style={{ gap: 18 }}>
        <Glass>
          {SOURCES.map(([a, b], i) => (
            <Animated.View key={a} entering={FadeInDown.delay(250 + i * 110).springify().damping(16)} style={{ flexDirection: 'row', alignItems: 'center', paddingHorizontal: 20, paddingVertical: 13 }}>
              <View style={{ flex: 1 }}><T style={{ fontFamily: F.title, fontSize: 20, lineHeight: 25 }}>{a}</T><T>{b}</T></View>
              <Switch accessibilityLabel={a} value={on[i]} onValueChange={(v) => { feel.tick(); set(on.map((x, j) => (j === i ? v : x))); }} trackColor={{ true: C.coral, false: 'rgba(255,255,255,.3)' }} thumbColor="#fff" {...({ activeThumbColor: "#fff" } as object)} />
            </Animated.View>
          ))}
        </Glass>
        <Btn label="Looks right" onPress={next} />
      </View>
    </>
  );
}

const HELPS = ['Maya', 'Sunset drives', 'Slow songs', 'Thai food', 'Being left alone', 'Long showers', 'Cooking', 'A walk'];
const SPOTS: [number, number, number][] = [[2, 0, 104], [116, 18, 132], [258, 2, 104], [22, 116, 116], [150, 148, 136], [272, 116, 92], [52, 240, 100], [262, 226, 92]];
function Bubble({ label, i, on, press }: { label: string; i: number; on: boolean; press: () => void }) {
  const still = useReducedMotion();
  const [x, y, d] = SPOTS[i];
  const inn = useSharedValue(0), bob = useSharedValue(0), pop = useSharedValue(1);
  useEffect(() => {
    inn.value = withDelay(200 + i * 90, withSpring(1, { damping: 11, stiffness: 110 }));
    if (!still) bob.value = withRepeat(withSequence(withTiming(1, { duration: 2100 + i * 230 }), withTiming(-1, { duration: 2300 + i * 190 })), -1, true);
  }, []);
  const a = useAnimatedStyle(() => ({ transform: [{ translateY: bob.value * 6 }, { scale: inn.value * pop.value }] }));
  return (
    <Animated.View style={[{ position: 'absolute', left: `${(x / 364) * 100}%`, top: y, width: d, height: d }, a]}>
      <Pressable accessibilityRole="checkbox" accessibilityState={{ checked: on }} accessibilityLabel={label}
        onPress={() => { feel.soft(); pop.value = withSequence(withTiming(0.86, { duration: 70 }), withSpring(1, { damping: 6, stiffness: 220 })); press(); }}
        style={{ flex: 1, borderRadius: d, alignItems: 'center', justifyContent: 'center', padding: 10, backgroundColor: on ? C.butter : 'rgba(255,255,255,.2)', boxShadow: on ? '0 0 34px rgba(255,224,138,.75)' : 'inset 0 2px 14px rgba(255,255,255,.35)' } as object}>
        <T style={{ fontFamily: F.title, fontSize: 17, lineHeight: 20, textAlign: 'center', color: on ? C.ink : C.white }}>{label}</T>
      </Pressable>
    </Animated.View>
  );
}
export function Helps({ next }: StageProps) {
  const [on, set] = useState<string[]>([]);
  const [own, setOwn] = useState('');
  return (
    <>
      <View><Say>What makes a bad night better?</Say></View>
      <View style={{ height: 346, marginTop: 16 }}>
        {HELPS.map((h, i) => <Bubble key={h} label={h} i={i} on={on.includes(h)} press={() => set(on.includes(h) ? on.filter((x) => x !== h) : [...on, h])} />)}
      </View>
      <View style={{ gap: 12, marginTop: 'auto' }}>
        <Glass><TextInput value={own} onChangeText={setOwn} placeholder="Something of your own" accessibilityLabel="Something of your own" placeholderTextColor="rgba(255,255,255,.85)" returnKeyType="done"
          style={{ fontFamily: F.body, fontSize: 18, color: C.white, paddingHorizontal: 20, height: 54 }} /></Glass>
        {on.length > 0 || own.trim() ? <Animated.View entering={FadeIn}><Btn label="These help" onPress={next} /></Animated.View> : <View style={{ height: 58 }} />}
      </View>
    </>
  );
}
