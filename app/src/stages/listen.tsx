import { useEffect, useRef, useState } from 'react';
import { Linking, Platform, Pressable, TextInput, View } from 'react-native';
import { RecordingPresets, requestRecordingPermissionsAsync, setAudioModeAsync, useAudioRecorder } from 'expo-audio';
import Animated, { FadeIn, FadeInDown, useAnimatedProps, useAnimatedStyle, useSharedValue, withSpring, withTiming } from 'react-native-reanimated';
import Svg, { Circle } from 'react-native-svg';
import { C, F } from '../theme';
import { feel } from '../haptics';
import { world } from '../world';
import { api, NoteResult, SAMPLE_NOTE } from '../api';
import { Btn, Glass, Sample, Say, Sub, T, to } from '../ui/kit';
import { StageProps } from '../flow';

const Ring = Animated.createAnimatedComponent(Circle);
const R = 62, LEN = 2 * Math.PI * R, MAX = 10000;

/** Hold to talk. Calls done(uri) on release; uri is null when nothing was recorded. */
export function Hold({ done, busy }: { done: (uri: string | null) => void; busy?: boolean }) {
  const rec = useAudioRecorder({ ...RecordingPresets.HIGH_QUALITY, isMeteringEnabled: true });
  const k = useSharedValue(0), press = useSharedValue(1);
  const live = useRef({ held: false, started: 0, timer: undefined as ReturnType<typeof setInterval> | undefined, recording: false });
  const end = async () => {
    const l = live.current;
    if (!l.held) return;
    l.held = false; clearInterval(l.timer);
    world.voice.value = withTiming(0, { duration: 500 }); k.value = withTiming(0, { duration: 300 }); press.value = withSpring(1, { damping: 9 });
    const long = Date.now() - l.started > 700;
    let uri: string | null = null;
    if (l.recording) { try { await rec.stop(); uri = rec.uri; } catch {} l.recording = false; }
    if (long) { feel.thud(); done(uri); }
  };
  const start = async () => {
    const l = live.current;
    if (busy || l.held) return;
    l.held = true; l.started = Date.now(); feel.thud();
    press.value = withSpring(1.14, { damping: 10 }); k.value = withTiming(1, { duration: MAX });
    try {
      if ((await requestRecordingPermissionsAsync()).granted && l.held) {
        await setAudioModeAsync({ allowsRecording: true, playsInSilentMode: true });
        await rec.prepareToRecordAsync();
        if (l.held) { rec.record(); l.recording = true; }
      }
    } catch {}
    if (!l.held) return;
    l.timer = setInterval(() => {
      const t = Date.now() - l.started;
      let v = 0;
      if (l.recording) { const m = rec.getStatus().metering; v = m == null ? 0.4 : Math.max(0, Math.min(1, (m + 52) / 44)); }
      world.voice.value = withTiming(l.recording ? v : 0.45 + 0.4 * Math.abs(Math.sin(t / 160) * Math.sin(t / 410)), { duration: 90 });
      if (t > MAX) void end();
    }, 80);
  };
  useEffect(() => () => { clearInterval(live.current.timer); world.voice.value = 0; }, []);
  const a = useAnimatedStyle(() => ({ transform: [{ scale: press.value + world.voice.value * 0.09 }] }));
  const ring = useAnimatedProps(() => ({ strokeDashoffset: LEN * (1 - k.value) }));
  return (
    <Animated.View style={[{ width: 136, height: 136, alignSelf: 'center', alignItems: 'center', justifyContent: 'center' }, a]}>
      <Svg width={136} height={136} style={{ position: 'absolute' }}>
        <Ring cx={68} cy={68} r={R} stroke={C.butter} strokeWidth={6} fill="none" strokeLinecap="round" strokeDasharray={`${LEN} ${LEN}`} animatedProps={ring} rotation={-90} origin="68,68" />
      </Svg>
      <Pressable accessibilityRole="button" accessibilityLabel="Hold and talk" onPressIn={start} onPressOut={end}
        style={{ width: 108, height: 108, borderRadius: 54, backgroundColor: C.coral, alignItems: 'center', justifyContent: 'center', boxShadow: '0 0 44px rgba(255,107,74,.65)' } as object}>
        <T style={{ fontFamily: F.title, fontSize: 19, lineHeight: 22, textAlign: 'center', color: C.coralInk }}>{busy ? 'One\nsecond' : 'Hold\nand talk'}</T>
      </Pressable>
    </Animated.View>
  );
}

export function Support({ back }: { back: () => void }) {
  const go = (u: string) => Linking.openURL(u).catch(() => {});
  return (
    <>
      <View><Say>You deserve a real person right now.</Say><Sub>This wasn’t saved. If you might be in danger, call now.</Sub></View>
      <View style={{ gap: 12 }}>
        <Btn label="Call or text 988" onPress={() => go('tel:988')} />
        <Btn label="Call 911" kind="glass" onPress={() => go('tel:911')} />
        <Btn label="Call someone I trust" kind="glass" onPress={() => go('tel:')} />
        <Btn label="Back" kind="quiet" onPress={back} />
      </View>
    </>
  );
}

export function Vent({ next, help }: StageProps) {
  const [busy, setBusy] = useState(false), [typing, setTyping] = useState(false), [text, setText] = useState('');
  const [note, setNote] = useState<(NoteResult & { sample?: boolean }) | null>(null), [missed, setMissed] = useState(false);
  const settle = (n: NoteResult & { sample?: boolean }) => {
    if (n.support) return help();
    setNote(n); setMissed(false);
    world.lift.value = 0; world.lift.value = to(1, 2600);
    setTimeout(() => { feel.yes(); }, 2500);
  };
  const heard = async (uri: string | null) => {
    setBusy(true);
    const n = uri ? await api.voiceNote(uri) : null;
    setBusy(false);
    if (n?.text) return settle(n);
    if (!api.base) return settle({ ...(await api.textNote(SAMPLE_NOTE)), sample: true });
    setMissed(true);
  };
  if (note) return (
    <>
      <View>
        <Say size={44}>Got it.</Say>
        <Sub style={{ fontSize: 20, lineHeight: 29 }}>“{note.text}”</Sub>
      </View>
      <Animated.View entering={FadeIn.delay(2600)} style={{ gap: 8 }}>
        {note.sample && <Sample>Sample note. The agent isn’t connected.</Sample>}
        <Btn label="Skip ahead: four weeks" onPress={next} />
      </Animated.View>
    </>
  );
  return (
    <>
      <View><Say>Rough night?</Say><Sub>{missed ? 'I couldn’t hear that. Try again, or type it.' : 'Say it out loud. I won’t give advice.'}</Sub></View>
      <View style={{ gap: 10 }}>
        {typing ? (
          <Animated.View entering={FadeInDown} style={{ gap: 12 }}>
            <Glass><TextInput autoFocus multiline value={text} onChangeText={setText} accessibilityLabel="Your note" maxLength={600} style={{ fontFamily: F.body, fontSize: 18, lineHeight: 26, color: C.white, padding: 20, minHeight: 110 }} /></Glass>
            <Btn label={busy ? 'One second' : 'Keep it'} onPress={async () => { if (!text.trim() || busy) return; setBusy(true); const n = await api.textNote(text.trim()); setBusy(false); settle(n); }} />
          </Animated.View>
        ) : <Hold done={heard} busy={busy} />}
        <Btn kind="quiet" label={typing ? 'Talk instead' : 'Type instead'} onPress={() => setTyping(!typing)} />
      </View>
    </>
  );
}

/** One good thing becomes a gold star. */
export function Keep({ next, help, gold, setGold }: StageProps) {
  const [text, setText] = useState(''), [kept, setKept] = useState(false), [whole, setWhole] = useState(false), [busy, setBusy] = useState(false);
  const keep = async (t: string) => {
    setKept(true); await api.moment(t);
    world.lift.value = 0;
    world.gold.value = to(Math.min(gold + 1, 12), 2600);
    setGold(gold + 1); feel.yes();
    if (gold + 1 >= 12) setTimeout(() => { setWhole(true); feel.yes(); }, 5200);
  };
  const heard = async (uri: string | null) => {
    setBusy(true);
    const n = uri ? await api.voiceNote(uri) : null;
    setBusy(false);
    if (n?.support) return help();
    const t = n?.text ?? 'The sky went pink and Maya laughed the whole time.';
    setText(t); void keep(t);
  };
  if (kept) return (
    <>
      <View><Say key={String(whole)} size={42}>{whole ? 'I was here the whole time.' : 'That one’s yours to keep.'}</Say>{!whole && text ? <Sub>“{text}”</Sub> : null}</View>
      <Animated.View entering={FadeIn.delay(2200)} style={{ gap: 8 }}><Sub delay={0} style={{ textAlign: 'center' }}>{gold >= 12 ? `${gold} good evenings. All still here.` : `${gold} good evenings. ${12 - gold} more and you’ll see who it is.`}</Sub><Btn label="Done" onPress={next} /></Animated.View>
    </>
  );
  return (
    <>
      <View><Say>One good thing about tonight?</Say><Sub>I’ll put it in your sky. It never goes out.</Sub></View>
      <View style={{ gap: 14 }}>
        <Hold done={heard} busy={busy} />
        <Btn kind="quiet" label="Skip" onPress={next} />
      </View>
    </>
  );
}
