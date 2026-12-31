import { useCallback, useEffect, useRef, useState } from 'react';
import { KeyboardAvoidingView, Platform, View, useWindowDimensions } from 'react-native';
import { StatusBar } from 'expo-status-bar';
import { GestureHandlerRootView } from 'react-native-gesture-handler';
import { SafeAreaProvider, useSafeAreaInsets } from 'react-native-safe-area-context';
import Animated, { FadeIn, FadeOut, useAnimatedStyle, useReducedMotion, useSharedValue, withSpring } from 'react-native-reanimated';
import { DeviceMotion } from 'expo-sensors';
import { useFonts } from 'expo-font';
import { Fredoka_500Medium } from '@expo-google-fonts/fredoka/500Medium';
import { Fredoka_600SemiBold } from '@expo-google-fonts/fredoka/600SemiBold';
import { NunitoSans_500Medium } from '@expo-google-fonts/nunito-sans/500Medium';
import { NunitoSans_700Bold } from '@expo-google-fonts/nunito-sans/700Bold';
import { Sky } from './sky/Sky';
import { Companion, Mood } from './companion/Companion';
import { SAMPLE_CHAT, Chat } from './chat';
import { GROUND, world } from './world';
import { STAGES, Stage, StageProps } from './flow';
import { Pattern, Plan, api } from './api';
import { to } from './ui/kit';
import { Hello, Helps, Sources } from './stages/start';
import { Keep, Support, Vent } from './stages/listen';
import { ShareChat, Reading } from './stages/reading';
import { Checkin, Choose, LearnedStage, Maya, Night, Nudge, PatternStage, PlanStage, Rules, Sunday, Walk } from './stages/sunday';

const VIEW: Record<Stage, (p: StageProps) => React.JSX.Element> = {
  hello: Hello, sources: Sources, chat: ShareChat, reading: Reading, rules: Rules, helps: Helps, vent: Vent, pattern: PatternStage, sunday: Sunday, plan: PlanStage,
  nudge: Nudge, choose: Choose, maya: Maya, walk: Walk, checkin: Checkin, keep: Keep, learned: LearnedStage, night: Night,
};
/** Companion in each stage: mood, size, horizontal place (fraction), or hidden when the screen needs the room. */
const DOG: Record<Stage, [Mood, number, number] | null> = {
  hello: ['hello', 230, 0.5], sources: null, chat: null, reading: null, rules: null, helps: null, vent: ['listen', 170, 0.5], pattern: null, sunday: ['idle', 190, 0.5], plan: null,
  nudge: ['think', 220, 0.5], choose: null, maya: ['idle', 160, 0.5], walk: ['ready', 220, 0.5], checkin: ['calm', 190, 0.5], keep: null, learned: ['calm', 170, 0.5], night: ['sleep', 230, 0.5],
};
/** Where the dune rises to in each stage, so buttons sit on dark ground and Companion stands above them. */
const DUNE: Partial<Record<Stage, number>> = { hello: 0.84, vent: 0.66, reading: 0.82, chat: 0.7, pattern: 0.6, sunday: 0.84, plan: 0.5, maya: 0.5, walk: 0.84, checkin: 0.64, keep: 0.74, learned: 0.58 };

function Flow() {
  const { width, height } = useWindowDimensions(), inset = useSafeAreaInsets(), still = useReducedMotion();
  const [stage, setStage] = useState<Stage>('hello'), [help, setHelp] = useState(false), [run, setRun] = useState(0);
  const [picked, setPicked] = useState<string[]>([]), [plan, setPlan] = useState<Plan | null>(null), [pattern, setPattern] = useState<Pattern | null>(null);
  const [answer, setAnswer] = useState<'better' | 'same' | 'worse'>('better'), [gold, setGold] = useState(11), [play, setPlay] = useState<Mood | null>(null), [asked, setAsked] = useState(false), [chat, setChat] = useState<Chat>(SAMPLE_CHAT);
  const cur = useRef(stage); cur.current = stage;

  useEffect(() => { void api.moments().then(setGold); }, []);
  useEffect(() => {
    if (still || Platform.OS === 'web') return;
    let sub: { remove(): void } | undefined;
    DeviceMotion.setUpdateInterval(50);
    DeviceMotion.isAvailableAsync().then((ok) => {
      if (ok) sub = DeviceMotion.addListener((m) => { if (cur.current === 'sunday' || !m.rotation) return;
        world.tiltX.value = withSpring(Math.max(-20, Math.min(20, m.rotation.gamma * 28)), { damping: 20 });
        world.tiltY.value = withSpring(Math.max(-20, Math.min(20, (m.rotation.beta - 0.8) * 20)), { damping: 20 }); });
    }).catch(() => {});
    return () => sub?.remove();
  }, [still]);

  const go = useCallback((s: Stage) => {
    if (s === 'hello') { setPicked([]); setPlan(null); setAsked(false); setRun((r) => r + 1); }
    setPlay(null); setStage(s);
  }, []);
  const next = useCallback(() => { const i = STAGES.indexOf(cur.current); if (i < STAGES.length - 1) go(STAGES[i + 1]); }, [go]);

  useEffect(() => { // the sky each stage opens on
    const w = world;
    if (['hello', 'sources', 'chat', 'rules', 'helps'].includes(stage)) { w.hour.value = to({ hello: 16.9, sources: 16.2, chat: 16.4, rules: 16.6, helps: 17.6 }[stage as 'hello'], 1800); w.storm.value = to(0); w.part.value = to(0); w.stars.value = 0; w.link.value = 0; w.gold.value = to(0); }
    if (stage === 'vent') { w.hour.value = to(23.8, 2600); w.storm.value = to(0.3); w.stars.value = 0; w.lift.value = 0; }
    if (stage === 'reading') { w.lift.value = 0; w.stars.value = 0; w.storm.value = to(0.12); w.hour.value = to(19.7, 1200); }
    if (stage === 'pattern') { w.lift.value = 0; w.storm.value = to(0.12); w.hour.value = to(24, 900); }
    if (stage === 'plan') { w.hour.value = to(21, 1800); w.storm.value = to(0.9); }
    if (stage === 'keep') { w.lift.value = 0; w.gold.value = to(Math.min(gold, 11), 2800); }
    if (stage === 'learned') w.gold.value = to(0);
    if (stage === 'night') w.gold.value = to(Math.min(gold, 12), 3200);
  }, [stage, run]);

  const S = VIEW[stage], dog = DOG[stage];
  useEffect(() => { world.ground.value = withSpring(help ? 0.5 : DUNE[stage] ?? GROUND, { damping: 22, stiffness: 60 }); }, [stage, help]);
  const at = useAnimatedStyle(() => ({ transform: [{ translateX: world.tiltX.value * 0.5 }, { translateY: (world.ground.value - GROUND) * height }] }));
  return (
    <View style={{ flex: 1, backgroundColor: '#0b1730' }}>
      <Sky />
      {dog && !help && (
        <Animated.View entering={FadeIn.duration(500)} exiting={FadeOut.duration(250)} style={[{ position: 'absolute', left: width * dog[2] - dog[1] / 2, top: height * GROUND - dog[1] + 14 }, at]}>
          <Companion size={dog[1]} mood={play ?? dog[0]} onPet={() => {}} level={world.voice} />
        </Animated.View>
      )}
      <KeyboardAvoidingView pointerEvents="box-none" behavior={Platform.OS === 'ios' ? 'padding' : undefined} style={{ flex: 1 }}>
        <Animated.View pointerEvents="box-none" key={help ? 'help' : stage + run} entering={FadeIn.duration(350).delay(120)} exiting={FadeOut.duration(180)}
          style={{ flex: 1, paddingTop: Math.max(inset.top, 20) + 28, paddingBottom: Math.max(inset.bottom, 20) + 8, paddingHorizontal: 26, justifyContent: 'space-between' }}>
          {help ? <Support back={() => setHelp(false)} /> : (
            <S next={next} go={go} help={() => setHelp(true)} chat={chat} setChat={setChat} asked={asked} setAsked={setAsked} picked={picked} setPicked={setPicked} plan={plan} setPlan={setPlan} pattern={pattern} setPattern={setPattern}
              answer={answer} setAnswer={setAnswer} gold={gold} setGold={setGold} playful={setPlay} />
          )}
        </Animated.View>
      </KeyboardAvoidingView>
    </View>
  );
}

export default function App() {
  const [ready] = useFonts({ Fredoka_500Medium, Fredoka_600SemiBold, NunitoSans_500Medium, NunitoSans_700Bold });
  if (!ready) return <View style={{ flex: 1, backgroundColor: '#0b1730' }} />;
  return <GestureHandlerRootView style={{ flex: 1 }}><SafeAreaProvider><StatusBar style="light" /><Flow /></SafeAreaProvider></GestureHandlerRootView>;
}
