import { useEffect, useRef, useState } from 'react';
import { Linking, Platform, Pressable, TextInput, View, useWindowDimensions } from 'react-native';
import * as Notifications from 'expo-notifications';
import * as SMS from 'expo-sms';
import { Gesture, GestureDetector } from 'react-native-gesture-handler';
import Animated, { FadeIn, FadeInDown, FadeInUp, runOnJS, useAnimatedReaction, useAnimatedStyle, useSharedValue, withDelay, withRepeat, withSequence, withSpring, withTiming } from 'react-native-reanimated';
import { C, F } from '../theme';
import { feel } from '../haptics';
import { STARS, world } from '../world';
import { api, Learned, Step } from '../api';
import { Btn, Glass, Sample, Say, Sub, T, to } from '../ui/kit';
import { StageProps } from '../flow';

export function Rules({ next }: StageProps) {
  return (
    <>
      <View style={{ gap: 22 }}><Say style={{ marginBottom: 8 }}>My rules.</Say>
        {['I ask before anything happens.', 'I never send a text for you.', 'One nudge a day, at most.', 'In danger? I show you real people.'].map((r, i) => (
          <Animated.View key={r} entering={FadeInDown.delay(300 + i * 260).springify().damping(15)}><T style={{ fontFamily: F.titleMed, fontSize: 25, lineHeight: 31 }}>{r}</T></Animated.View>
        ))}
      </View>
      <Btn label="Sounds good" onPress={next} />
    </>
  );
}

const WEEKS = ['4 weeks ago', '3 weeks ago', '2 weeks ago', 'Last Sunday'];
export function PatternStage({ next, pattern, setPattern }: StageProps) {
  const { width: w, height: h } = useWindowDimensions();
  const [lit, setLit] = useState(0), [show, setShow] = useState(false), [fix, setFix] = useState(false);
  useEffect(() => {
    let ok = true;
    if (!pattern) void api.pattern().then((p) => ok && setPattern(p));
    world.stars.value = 0; world.link.value = 0;
    const t = [0, 1, 2, 3].map((i) => setTimeout(() => { world.stars.value = to(i + 1, 600); setLit(i + 1); feel.soft(); }, 700 + i * 800));
    t.push(setTimeout(() => { world.link.value = to(1, 1800); }, 4100), setTimeout(() => { feel.yes(); setShow(true); }, 5900));
    return () => { ok = false; t.forEach(clearTimeout); };
  }, []);
  return (
    <>
      {STARS.map(([x, y], i) => i < lit && (
        <Animated.View key={i} entering={FadeIn.duration(500)} pointerEvents="none" style={{ position: 'absolute', left: x * w - 60, top: y * h + (i === 1 || i === 3 ? -50 : 24), width: 120, alignItems: 'center' }}>
          <T style={{ fontSize: 14, textAlign: 'center' }}>{WEEKS[i]}</T>
        </Animated.View>
      ))}
      <View />
      <View style={{ gap: 14 }}>
        {show && pattern ? (
          <>
            <Say size={31}>{`Your hard hours: ${pattern.day}, ${pattern.from} to ${pattern.to}.`}</Say>
            <View style={{ gap: 6 }}>
              {pattern.reasons.map((r, i) => (
                <Animated.View key={r.label} entering={FadeInDown.delay(500 + i * 200)} style={{ flexDirection: 'row', alignItems: 'baseline', gap: 10 }}>
                  <T style={{ fontFamily: F.title, fontSize: 19, color: C.butter }}>{`${r.count} of ${r.of}`}</T><T style={{ fontSize: 17, flex: 1 }}>{r.label}</T>
                </Animated.View>
              ))}
            </View>
            {fix ? <Animated.View entering={FadeInDown} style={{ gap: 10 }}><T>Okay. I won’t plan around Sundays unless you say so.</T><Btn label="Plan anyway" onPress={() => { void api.feedback(true); next(); }} /></Animated.View> : (
              <Animated.View entering={FadeIn.delay(1200)} style={{ flexDirection: 'row', gap: 10 }}>
                <Btn label="That’s right" style={{ flex: 1 }} onPress={() => { void api.feedback(true); next(); }} />
                <Btn label="Not quite" kind="glass" style={{ flex: 1 }} onPress={() => { void api.feedback(false); setFix(true); }} />
              </Animated.View>
            )}
            {pattern.via === 'sample' && <Sample>Sample history</Sample>}
          </>
        ) : null}
      </View>
    </>
  );
}

const clock = (h: number) => { const m = Math.round(h * 60 / 5) * 5, H = Math.floor(m / 60) % 24; return `${H % 12 || 12}:${String(m % 60).padStart(2, '0')} ${H < 12 ? 'AM' : 'PM'}`; };
/** Drag the sky to move through Sunday. The hard hours are weather you can see coming. */
export function Sunday({ next }: StageProps) {
  const [hr, setHr] = useState(15), [seen, setSeen] = useState(false);
  const from = useSharedValue(15), hint = useSharedValue(0);
  useEffect(() => {
    world.hour.value = to(15, 1400); world.link.value = to(0, 800); world.stars.value = to(0, 800);
    hint.value = withDelay(1500, withRepeat(withSequence(withTiming(1, { duration: 900 }), withTiming(0, { duration: 900 })), 4));
  }, []);
  useAnimatedReaction(() => Math.round(world.hour.value * 12), (v, p) => { if (v !== p) runOnJS(setHr)(v / 12); });
  useAnimatedReaction(() => Math.floor(world.hour.value * 2), (v, p) => { if (p != null && v !== p) runOnJS(feel.tick)(); });
  useAnimatedReaction(() => Math.max(0, Math.min(1, (world.hour.value - 18.6) / 2)), (v) => { world.storm.value = v; });
  const pan = Gesture.Pan().onBegin(() => { from.value = world.hour.value; }).onUpdate((e) => {
    world.hour.value = Math.max(15, Math.min(26, from.value + e.translationX / 34));
    world.tiltX.value = Math.max(-20, Math.min(20, e.velocityX / 60));
    if (world.hour.value > 20.5) runOnJS(setSeen)(true);
  }).onEnd((e) => { world.tiltX.value = withSpring(0); world.hour.value = withSpring(Math.max(15, Math.min(26, world.hour.value + e.velocityX / 340)), { damping: 22, stiffness: 60 }); });
  const a = useAnimatedStyle(() => ({ transform: [{ translateX: hint.value * 26 }] }));
  const hard = hr >= 20;
  return (
    <GestureDetector gesture={pan}>
      <View style={{ flex: 1, justifyContent: 'space-between' }}>
        <View accessible accessibilityRole="adjustable" accessibilityLabel="Time on Sunday" accessibilityValue={{ text: clock(hr) }}
          accessibilityActions={[{ name: 'increment' }, { name: 'decrement' }]} onAccessibilityAction={(e) => { const n = Math.max(15, Math.min(26, world.hour.value + (e.nativeEvent.actionName === 'increment' ? 1 : -1))); world.hour.value = to(n, 500); if (n > 20.5) setSeen(true); }}>
          <T style={{ fontFamily: F.titleMed, fontSize: 21, lineHeight: 27 }}>Next Sunday</T>
          <T style={{ fontFamily: F.title, fontSize: 64, lineHeight: 72, fontVariant: ['tabular-nums'] }}>{clock(hr)}</T>
          <T style={{ fontSize: 19, lineHeight: 26 }}>{hard ? 'This is usually the hard part.' : hr > 16.6 && hr < 17.6 ? 'Sunset.' : 'You’re free.'}</T>
        </View>
        {seen ? <Animated.View entering={FadeInDown.springify()}><Btn label="Get there first" onPress={next} /></Animated.View>
          : <Animated.View style={[{ alignItems: 'center', height: 58, justifyContent: 'center' }, a]}><T style={{ fontFamily: F.bold, fontSize: 18 }}>Drag the sky to the right</T></Animated.View>}
      </View>
    </GestureDetector>
  );
}

const VIA: Record<string, string> = { calendar: 'Google Calendar', 'open-meteo': 'Live forecast', claude: 'Claude', pinecone: 'Pinecone', sample: 'Sample', local: 'On the agent' };
function StepRow({ s, i }: { s: Step; i: number }) {
  const k = useSharedValue(0.4);
  useEffect(() => { k.value = s.status === 'working' ? withRepeat(withSequence(withTiming(1, { duration: 420 }), withTiming(0.4, { duration: 420 })), -1) : withSpring(s.status === 'waiting' ? 0.4 : 1); if (s.status === 'done') feel.soft(); }, [s.status]);
  const dot = useAnimatedStyle(() => ({ opacity: k.value, transform: [{ scale: 0.6 + k.value * 0.5 }] }));
  const on = s.status === 'done';
  return (
    <Animated.View entering={FadeInDown.delay(i * 90)} style={{ flexDirection: 'row', gap: 16, opacity: s.status === 'waiting' ? 0.6 : 1, alignItems: 'center' }}>
      <Animated.View style={[{ width: 16, height: 16, borderRadius: 8, backgroundColor: on ? C.butter : C.white, boxShadow: on ? '0 0 18px rgba(255,224,138,.95)' : undefined } as object, dot]} />
      <View style={{ flex: 1, minHeight: 50, justifyContent: 'center' }}>
        <T style={{ fontFamily: F.title, fontSize: 20, lineHeight: 25 }}>{s.label}</T>
        <T>{on ? s.result : s.status === 'working' ? (s.id === 'maya' ? 'Writing a question' : 'Checking') : s.status === 'skipped' ? 'Couldn’t check' : ' '}</T>
      </View>
      {on && <T style={{ fontSize: 14 }}>{VIA[s.via] ?? ''}</T>}
    </Animated.View>
  );
}
export function PlanStage({ next, plan, setPlan }: StageProps) {
  const [done, setDone] = useState(false);
  useEffect(() => {
    let ok = true;
    world.aurora.value = to(1, 1200);
    void api.plan((p) => ok && setPlan(p)).then(() => {
      if (!ok) return;
      world.aurora.value = to(0, 1600); world.part.value = to(1, 2600); feel.yes(); setDone(true);
    });
    return () => { ok = false; };
  }, []);
  return (
    <>
      <View><Say key={String(done)}>{done ? 'Sunday looks different now.' : 'It’s only Thursday. I’m on it.'}</Say></View>
      <View style={{ gap: 22 }}>
        <View style={{ gap: 8 }}>{(plan?.steps ?? []).map((s, i) => <StepRow key={s.id} s={s} i={i} />)}</View>
        {done ? <Animated.View entering={FadeInDown}><Btn label="What’s next?" onPress={next} /></Animated.View> : <View style={{ height: 58 }} />}
      </View>
    </>
  );
}

/** A real iPhone notification when allowed; the same words also land on screen. */
export function Nudge({ next }: StageProps) {
  const drop = useSharedValue(-190);
  useEffect(() => {
    let sub: { remove(): void } | undefined;
    world.hour.value = to(15.5, 1800); world.storm.value = to(0, 1800); world.part.value = to(0, 1800); world.link.value = to(0); world.stars.value = to(0);
    drop.value = withDelay(1900, withSpring(0, { damping: 13, stiffness: 130 }));
    const t = setTimeout(feel.thud, 2050);
    if (Platform.OS !== 'web') (async () => {
      try {
        sub = Notifications.addNotificationResponseReceivedListener(() => next());
        const p = await Notifications.requestPermissionsAsync();
        if (p.granted) await Notifications.scheduleNotificationAsync({ content: { title: 'Companion', body: 'Some ideas for tonight. Want to see them?', sound: true }, trigger: { type: Notifications.SchedulableTriggerInputTypes.TIME_INTERVAL, seconds: 6 } });
      } catch {}
    })();
    return () => { sub?.remove(); clearTimeout(t); if (Platform.OS !== 'web') void Notifications.cancelAllScheduledNotificationsAsync().catch(() => {}); };
  }, []);
  const a = useAnimatedStyle(() => ({ transform: [{ translateY: drop.value }], opacity: drop.value > -170 ? 1 : 0 }));
  return (
    <>
      <View style={{ alignItems: 'center', gap: 22 }}>
        <View style={{ alignItems: 'center' }}>
          <T style={{ fontFamily: F.titleMed, fontSize: 21, lineHeight: 27 }}>Sunday</T>
          <T style={{ fontFamily: F.title, fontSize: 92, lineHeight: 100 }}>3:30</T>
        </View>
        <Animated.View style={[{ width: '100%' }, a]}>
          <Pressable accessibilityRole="button" accessibilityLabel="Companion: Some ideas for tonight. Want to see them?" onPress={() => { feel.tap(); next(); }}>
            <Glass style={{ paddingHorizontal: 20, paddingVertical: 16 }}><T style={{ fontFamily: F.title, fontSize: 18 }}>Companion</T><T style={{ fontSize: 17, lineHeight: 24 }}>Some ideas for tonight. Want to see them?</T></Glass>
          </Pressable>
        </Animated.View>
      </View>
      <View />
    </>
  );
}

export function Choose({ next, go, plan, picked, setPicked, asked }: StageProps) {
  const options = (plan?.options ?? []).filter((o) => o.id !== 'maya' || asked).map((o) => (o.id === 'maya' ? { ...o, title: 'Dinner with Maya', detail: 'Thai at 7. She said yes.' } : o));
  const [own, setOwn] = useState('');
  const flip = (id: string) => {
    feel.soft();
    if (id === 'space' || id === 'own') return setPicked(picked.includes(id) ? [] : [id]);
    const p = picked.filter((x) => x !== 'space' && x !== 'own');
    setPicked(p.includes(id) ? p.filter((x) => x !== id) : [...p, id]);
  };
  useEffect(() => {
    world.hour.value = to(picked.includes('sunset') ? 17 : picked.includes('maya') ? 18.3 : 15.8, 1500);
  }, [picked]);
  const space = picked.includes('space');
  const enter = () => (space ? go('night') : picked.includes('sunset') ? next() : go('checkin'));
  return (
    <>
      <View><Say>What sounds good tonight?</Say></View>
      <View style={{ gap: 11 }}>
        {options.map((o, i) => {
          const on = picked.includes(o.id);
          return (
            <Animated.View key={o.id} entering={FadeInDown.delay(200 + i * 110).springify().damping(15)}>
              <Pressable accessibilityRole="checkbox" accessibilityState={{ checked: on }} onPress={() => flip(o.id)}>
                <Glass on={on} style={{ paddingHorizontal: 22, paddingVertical: 14 }}>
                  <T style={{ fontFamily: F.title, fontSize: 21, lineHeight: 26, color: on ? C.coralInk : C.white }}>{o.title}</T>
                  <T style={{ color: on ? C.coralInk : C.white }}>{o.detail}</T>
                </Glass>
              </Pressable>
            </Animated.View>
          );
        })}
        {picked.includes('own') && <Animated.View entering={FadeInDown}><Glass><TextInput autoFocus value={own} onChangeText={setOwn} accessibilityLabel="Your plan" placeholder="What do you feel like?" placeholderTextColor="rgba(255,255,255,.85)" style={{ fontFamily: F.body, fontSize: 18, color: C.white, height: 54, paddingHorizontal: 20 }} /></Glass></Animated.View>}
        {picked.length ? <Btn label={space ? 'Leave me be tonight' : picked.length > 1 ? 'Both of these' : 'Let’s do it'} onPress={enter} /> : <View style={{ height: 58 }} />}
      </View>
    </>
  );
}

export function Maya({ next, setAsked, playful }: StageProps) {
  const [text, setText] = useState('Hey! Are you free for Thai at 7 on Sunday? Would love the company.');
  const [state, setState] = useState<'draft' | 'sent' | 'demo' | 'yes'>('draft');
  const timers = useRef<ReturnType<typeof setTimeout>[]>([]);
  useEffect(() => () => timers.current.forEach(clearTimeout), []);
  const fly = useSharedValue(0);
  const a = useAnimatedStyle(() => ({ transform: [{ translateY: -fly.value * 30 }, { scale: 1 - fly.value * 0.04 }] }));
  const send = async () => {
    let real = false;
    if (Platform.OS !== 'web') {
      try { if (await SMS.isAvailableAsync()) { const r = await SMS.sendSMSAsync([], text); if (r.result === 'cancelled') return; real = r.result === 'sent'; } } catch {}
    }
    feel.yes(); fly.value = withSpring(1); setState(real ? 'sent' : 'demo');
    timers.current.push(setTimeout(() => { setState('yes'); setAsked(true); feel.yes(); playful('happy'); }, 2300));
  };
  const draft = state === 'draft';
  return (
    <>
      <View><Say key={state}>{draft ? 'Shall we ask Maya?' : state === 'yes' ? 'She said yes!' : 'Asked.'}</Say>{draft ? <Sub>Change anything. Only you can send it.</Sub> : null}</View>
      <View style={{ gap: 14 }}>
        <Animated.View style={a}>
          <View style={{ alignSelf: 'flex-end', maxWidth: '92%', borderRadius: 26, borderBottomRightRadius: 8, backgroundColor: draft ? C.white : C.coral, paddingHorizontal: 20, paddingVertical: 12 }}>
            <TextInput editable={draft} multiline value={text} onChangeText={setText} accessibilityLabel="Message to Maya" style={{ fontFamily: F.body, fontSize: 19, lineHeight: 27, color: draft ? C.ink : C.coralInk, minHeight: 84, padding: 0 }} />
          </View>
        </Animated.View>
        {state === 'yes' && (
          <Animated.View entering={FadeInUp.springify().damping(13)} style={{ alignSelf: 'flex-start', borderRadius: 26, borderBottomLeftRadius: 8, backgroundColor: C.white, paddingHorizontal: 20, paddingVertical: 14, maxWidth: '86%' }}>
            <T style={{ fontFamily: F.bold, color: C.ink, fontSize: 15 }}>Maya</T><T style={{ color: C.ink, fontSize: 19, lineHeight: 26 }}>YES. I’ll bring dessert!</T>
          </Animated.View>
        )}
        <View style={{ height: 130, justifyContent: 'flex-end', gap: 8 }}>
          {draft ? <><Btn label="Send" onPress={send} /><Btn label="Not now" kind="quiet" onPress={next} /></> : state === 'yes' ? <Animated.View entering={FadeIn.delay(500)} style={{ gap: 8 }}><Sample>Sample reply</Sample><Btn label="Skip ahead to Sunday" onPress={next} /></Animated.View> : null}
        </View>
      </View>
    </>
  );
}

export function Walk({ next, playful }: StageProps) {
  const [go, setGo] = useState(false);
  useEffect(() => { world.hour.value = to(16.75, 1600); world.storm.value = to(0); world.part.value = to(0); }, []);
  useEffect(() => { if (!go) return; playful('walk'); world.hour.value = to(17.25, 14000); const t = setTimeout(next, 16000); return () => clearTimeout(t); }, [go]);
  return go ? (
    <><View><Say size={44} delay={600}>Look up.</Say></View><Animated.View entering={FadeIn.delay(6000)}><Btn kind="quiet" label="We’re back" onPress={next} /></Animated.View></>
  ) : (
    <><View><Say>Put me in your pocket.</Say><Sub>I’ll walk with you. No screen needed.</Sub></View><Btn label="Let’s go" onPress={() => setGo(true)} /></>
  );
}

export function Checkin({ next, setAnswer, help }: StageProps) {
  const [worse, setWorse] = useState(false);
  useEffect(() => { world.hour.value = to(22.7, 2600); world.storm.value = to(0); }, []);
  if (worse) return (
    <><View><Say>Thanks for telling me.</Say><Sub>Tonight was hard. You don’t have to do it alone.</Sub></View>
      <View style={{ gap: 12 }}><Btn label="Call someone I trust" onPress={() => Linking.openURL('tel:').catch(() => {})} /><Btn label="Get real support" kind="glass" onPress={help} /><Btn label="Just sit with me" kind="quiet" onPress={next} /></View></>
  );
  const pick = (a: 'better' | 'same' | 'worse') => { setAnswer(a); if (a === 'worse') setWorse(true); else { if (a === 'better') feel.yes(); next(); } };
  return (
    <><View><Say>How was tonight?</Say></View>
      <View style={{ gap: 12 }}><Btn label="Better" onPress={() => pick('better')} /><Btn label="About the same" kind="glass" onPress={() => pick('same')} /><Btn label="Worse" kind="glass" onPress={() => pick('worse')} /></View></>
  );
}

export function LearnedStage({ next, answer, picked }: StageProps) {
  const [l, setL] = useState<Learned | null>(null), [gone, setGone] = useState<string[]>([]);
  useEffect(() => { let ok = true; void api.checkin(answer, picked).then((x) => ok && setL(x)); return () => { ok = false; }; }, []);
  return (
    <>
      <View><Say>What I know about you</Say></View>
      <View style={{ gap: 20 }}>
        <View style={{ gap: 14 }}>
          {l?.learned.filter((x) => !gone.includes(x.label)).map((x, i) => (
            <Animated.View key={x.label} entering={FadeInDown.delay(200 + i * 160)} exiting={FadeInUp.duration(1)} style={{ flexDirection: 'row', alignItems: 'center' }}>
              <View style={{ flex: 1 }}><T style={{ fontFamily: F.title, fontSize: 21, lineHeight: 27 }}>{x.label}</T><T>{x.verdict}</T></View>
              <Pressable accessibilityRole="button" accessibilityLabel={`Forget ${x.label}`} onPress={() => { feel.tick(); setGone([...gone, x.label]); }} style={{ minHeight: 48, justifyContent: 'center', paddingLeft: 16 }}><T style={{ fontFamily: F.bold, color: C.butter }}>Forget</T></Pressable>
            </Animated.View>
          ))}
        </View>
        {l && <Animated.View entering={FadeIn.delay(700)} style={{ gap: 14 }}><T style={{ fontSize: 18 }}>{`Next Sunday: ${l.next}.`}</T><Btn label="Good night" onPress={next} /></Animated.View>}
      </View>
    </>
  );
}

export function Night({ go, picked }: StageProps) {
  useEffect(() => { world.hour.value = to(24.5, 3000); world.storm.value = to(0); world.part.value = to(0); }, []);
  return (
    <><View><Say size={46}>{picked.includes('space') ? 'I’ll be right here.' : 'Sleep well.'}</Say><Sub>{picked.includes('space') ? 'No more from me tonight.' : 'I’ve got next Sunday.'}</Sub></View>
      <Btn kind="quiet" label="Start again" onPress={() => go('hello')} /></>
  );
}
