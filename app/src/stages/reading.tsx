import { useEffect, useMemo, useState } from 'react';
import { Pressable, View, useWindowDimensions } from 'react-native';
import Animated, { FadeIn, FadeInDown, FadeInRight, FadeOut, Easing, useAnimatedStyle, useReducedMotion, useSharedValue, withDelay, withSpring, withTiming } from 'react-native-reanimated';
import { C, F } from '../theme';
import { feel } from '../haptics';
import { Night, Pattern, api } from '../api';
import { Chat, Line, isLate, nightOf, people, pickChat } from '../chat';
import { Btn, Glass, Sample, Say, Sub, T } from '../ui/kit';
import { StageProps } from '../flow';

export function ShareChat({ next, setChat }: StageProps) {
  const [lines, setLines] = useState<Line[] | null>(null), [bad, setBad] = useState(false);
  const use = (c: Chat) => { setChat(c); if (!c.sample) void api.chat(c.name, c.sent.map((x) => x.at.toISOString())); next(); };
  const pick = async () => {
    try { const l = await pickChat(); if (l == null) return; if (people(l).length < 2) { setBad(true); return; } setBad(false); setLines(l); } catch { setBad(true); }
  };
  if (lines) return (
    <>
      <View><Say>Which one is you?</Say></View>
      <View style={{ gap: 12 }}>
        {people(lines).map((w) => <Btn key={w} label={w} kind="glass" onPress={() => use({ name: people(lines).length === 2 ? people(lines).find((x) => x !== w)! : 'them', sent: lines.filter((l) => l.who === w), sample: false })} />)}
      </View>
    </>
  );
  return (
    <>
      <View><Say>Share one chat.</Say><Sub>{bad ? 'That file isn’t a chat I can read. In WhatsApp, open the chat, then Export Chat.' : 'Just one, never your whole phone. The words stay here. I only use the times.'}</Sub></View>
      <View style={{ gap: 12 }}>
        <Btn label="Choose a WhatsApp chat" onPress={pick} />
        <Btn label="Use the sample: Sam" kind="glass" onPress={() => { feel.soft(); void import('../chat').then((m) => use(m.SAMPLE_CHAT)); }} />
        <Btn label="Skip" kind="quiet" onPress={next} />
      </View>
    </>
  );
}

const hm = (h: number) => `${Math.floor(h)}h ${String(Math.round((h % 1) * 60)).padStart(2, '0')}m`;
const day = (iso: string) => new Date(iso + 'T12:00').toLocaleDateString('en-US', { month: 'short', day: 'numeric' });
const stamp = (d: Date) => `Night of ${nightOf(d).toLocaleDateString('en-US', { month: 'short', day: 'numeric' })}, ${d.toLocaleTimeString('en-US', { hour: 'numeric', minute: '2-digit' })}`;

function Texts({ chat }: { chat: Chat }) {
  const late = chat.sent.filter((s) => isLate(s.at));
  const sun = late.filter((s) => nightOf(s.at).getDay() === 0);
  const show = (sun.length ? sun : late).slice(-4);
  return (
    <View style={{ gap: 16 }}>
      {show.map((s, i) => (
        <Animated.View key={i} entering={FadeInRight.delay(700 + i * 620).springify().damping(15)} style={{ alignItems: 'flex-end', gap: 4 }}>
          <T style={{ fontSize: 15 }}>{stamp(s.at)}</T>
          <View style={{ backgroundColor: C.coral, borderRadius: 24, borderBottomRightRadius: 7, paddingHorizontal: 18, paddingVertical: 11, maxWidth: '88%' }}>
            <T style={{ color: C.coralInk, fontSize: 18, lineHeight: 25 }}>{s.text.length > 80 ? s.text.slice(0, 78) + '…' : s.text}</T>
          </View>
        </Animated.View>
      ))}
    </View>
  );
}

function Bar({ n, i, h, hard }: { n: Night; i: number; h: number; hard: boolean }) {
  const still = useReducedMotion(), k = useSharedValue(still ? 1 : 0);
  useEffect(() => { k.value = withDelay(500 + i * 38, withSpring(1, { damping: 14, stiffness: 120 })); if (hard) { const t = setTimeout(feel.soft, 500 + i * 38); return () => clearTimeout(t); } }, []);
  const a = useAnimatedStyle(() => ({ height: Math.max(3, h * k.value) }));
  return <Animated.View style={[{ flex: 1, borderTopLeftRadius: 4, borderTopRightRadius: 4, backgroundColor: hard ? C.coral : 'rgba(255,255,255,.42)', boxShadow: hard ? '0 0 20px rgba(255,107,74,.7)' : undefined } as object, a]} />;
}
/** Hours slept, four weeks, Sundays picked out. */
function Sleep({ nights }: { nights: Night[] }) {
  const H = 210, max = 7.8, other = nights.filter((n) => !n.sunday), avg = other.reduce((s, n) => s + n.asleepHours, 0) / Math.max(1, other.length);
  return (
    <View accessible accessibilityLabel={`Hours slept. Sundays: ${nights.filter((n) => n.sunday).map((n) => `${day(n.date)}, ${hm(n.asleepHours)}`).join('; ')}. Other nights: about ${avg.toFixed(0)} hours.`}>
      <View style={{ flexDirection: 'row', height: 26 }}>{nights.map((n) => <View key={n.date} style={{ flex: 1 }}>{n.sunday && <Animated.View entering={FadeIn.delay(1900)} style={{ position: 'absolute', right: 0, width: 70 }}><T style={{ fontFamily: F.title, fontSize: 17, textAlign: 'right' }}>{hm(n.asleepHours)}</T></Animated.View>}</View>)}</View>
      <View style={{ height: H, flexDirection: 'row', alignItems: 'flex-end', gap: 2 }}>
        {nights.map((n, i) => (
          <View key={n.date} style={{ flex: 1, justifyContent: 'flex-end' }}>
            <View style={{ flexDirection: 'row', alignItems: 'flex-end' }}><Bar n={n} i={i} hard={n.sunday} h={(n.asleepHours / max) * H} /></View>
          </View>
        ))}
      </View>
      <View style={{ height: 1, backgroundColor: 'rgba(255,255,255,.4)' }} />
      <View style={{ flexDirection: 'row' }}>{nights.map((n) => <View key={n.date} style={{ flex: 1 }}>{n.sunday && <View style={{ position: 'absolute', right: 0, width: 62 }}><T style={{ fontSize: 14, textAlign: 'right' }}>{day(n.date)}</T></View>}</View>)}</View>
      <Animated.View entering={FadeIn.delay(2300)} style={{ marginTop: 40 }}><T style={{ fontSize: 18 }}>{`Other nights: about ${avg.toFixed(0)} hours.`}</T></Animated.View>
    </View>
  );
}

function Evenings({ nights }: { nights: Night[] }) {
  return (
    <View style={{ gap: 9 }}>
      {nights.filter((n) => n.sunday).map((n, i) => (
        <Animated.View key={n.date} entering={FadeInDown.delay(500 + i * 240)} style={{ flexDirection: 'row', alignItems: 'center', gap: 14 }}>
          <T style={{ width: 58, fontSize: 16 }}>{day(n.date)}</T>
          <View style={[{ flex: 1, height: 50, borderRadius: 16, justifyContent: 'center', paddingHorizontal: 18 }, n.evening ? { backgroundColor: C.butter } : { borderWidth: 1.5, borderStyle: 'dashed', borderColor: 'rgba(255,255,255,.6)' }]}>
            <T style={{ fontFamily: n.evening ? F.title : F.body, fontSize: 17, color: n.evening ? C.ink : C.white }}>{n.evening ?? 'Nothing planned'}</T>
          </View>
        </Animated.View>
      ))}
    </View>
  );
}

const ROWS: [string, (n: Night) => boolean][] = [['Late texts', (n) => n.lateTexts > 0], ['Short sleep', (n) => n.asleepHours < 5.5], ['Voice notes', (n) => n.note], ['Empty evenings', (n) => n.free]];
function Column({ show, delay, width }: { show: boolean; delay: number; width: number }) {
  const k = useSharedValue(0);
  useEffect(() => { if (show) k.value = withDelay(delay, withTiming(1, { duration: 700, easing: Easing.out(Easing.cubic) })); }, [show]);
  const a = useAnimatedStyle(() => ({ opacity: k.value, transform: [{ scaleY: 0.4 + k.value * 0.6 }] }));
  return <Animated.View pointerEvents="none" style={[{ position: 'absolute', top: -7, bottom: -7, left: -4, width: width + 8, borderRadius: 8, borderWidth: 2, borderColor: C.butter, boxShadow: '0 0 22px rgba(255,224,138,.75)' } as object, a]} />;
}
/** Every signal on one page: four rows, four weeks, one column that keeps lighting up. */
function Together({ nights }: { nights: Night[] }) {
  const { width } = useWindowDimensions(), gap = 2, lab = 78, w = (Math.min(width, 520) - 52 - lab - gap * 27) / 28;
  return (
    <View style={{ gap: 14 }}>
      <View accessible accessibilityLabel="Late texts, short sleep, voice notes and empty evenings line up on Sundays." style={{ gap: 14 }}>
        {ROWS.map(([label, hit], r) => (
          <View key={label} style={{ flexDirection: 'row', alignItems: 'center' }}>
            <T style={{ width: lab, fontSize: 15, lineHeight: 18 }}>{label.replace(' ', '\n')}</T>
            <View style={{ flexDirection: 'row', gap }}>
              {nights.map((n, i) => {
                const on = hit(n);
                return (
                  <View key={n.date} style={{ width: w, height: 52 }}>
                    <Animated.View entering={FadeIn.delay(300 + r * 420 + i * 22)} style={{ flex: 1, borderRadius: 3, backgroundColor: on ? (n.sunday ? C.coral : 'rgba(255,255,255,.62)') : 'rgba(255,255,255,.15)' }} />
                  </View>
                );
              })}
            </View>
          </View>
        ))}
        <View pointerEvents="none" style={{ position: 'absolute', top: 0, bottom: 0, left: lab, right: 0 }}>
          {nights.map((n, i) => n.sunday && <View key={n.date} style={{ position: 'absolute', top: 0, bottom: 0, left: i * (w + gap) }}><Column show delay={2700 + i * 30} width={w} /></View>)}
        </View>
      </View>
      <View style={{ height: 24, marginTop: 6 }}>{nights.map((n, i) => n.sunday && <Animated.View key={n.date} entering={FadeIn.delay(3000)} style={{ position: 'absolute', width: 60, left: lab + i * (w + gap) + w - 56 }}><T style={{ fontSize: 14, textAlign: 'right' }}>Sunday</T></Animated.View>)}</View>
    </View>
  );
}

const HOLD = [5200, 5200, 5200, 4800, 6200];
/** Shows its working, one signal at a time, then all of them together. Tap to move on. */
export function Reading({ next, chat, pattern, setPattern }: StageProps) {
  const [i, setI] = useState(0);
  useEffect(() => { let ok = true; void api.pattern().then((p) => ok && setPattern(p)); return () => { ok = false; }; }, []);
  const nights = useMemo(() => pattern?.nights ?? [], [pattern]), last4 = nights.slice(-28);
  const step = () => { feel.tick(); if (i < 4) setI(i + 1); else next(); };
  useEffect(() => { if (!pattern) return; const t = setTimeout(step, HOLD[i]); return () => clearTimeout(t); }, [i, pattern]);
  if (!pattern) return <View><Say>Looking back four weeks.</Say></View>;
  const sun = last4.filter((n) => n.sunday), short = sun.filter((n) => n.asleepHours < 5.5).length;
  const texts = new Set(chat.sent.filter((s) => isLate(s.at) && nightOf(s.at).getDay() === 0).map((s) => nightOf(s.at).toDateString())).size;
  const words = ['No', 'One', 'Two', 'Three', 'Four'];
  const beats: [string, string, React.ReactNode][] = [
    ['Messages', texts ? `${words[Math.min(4, texts)]} Sunday${texts > 1 ? 's' : ''}, texting ${chat.name} late.` : `No late Sunday texts to ${chat.name}.`, <Texts chat={chat} />],
    ['Sleep', short >= 3 ? 'Those same nights, you barely slept.' : 'How you slept.', <Sleep nights={last4} />],
    ['Voice notes', 'You said why yourself.', <Animated.View entering={FadeIn.delay(700).duration(900)}><T style={{ fontFamily: F.titleMed, fontSize: 28, lineHeight: 39, color: C.butter }}>{`“${pattern.quote?.text ?? 'Nothing recorded yet.'}”`}</T></Animated.View>],
    ['Calendar', 'And Sunday evenings went empty.', <Evenings nights={nights} />],
    ['Together', 'One night keeps lighting up.', <Together nights={last4} />],
  ];
  return (
    <Pressable accessibilityRole="button" accessibilityLabel={`${beats[i][0]}. ${beats[i][1]} Tap for the next.`} onPress={step} style={{ flex: 1 }}>
      <View style={{ flexDirection: 'row', gap: 6, marginBottom: 22 }}>{beats.map((b, j) => <View key={b[0]} style={{ flex: 1, height: 4, borderRadius: 2, backgroundColor: j <= i ? C.white : 'rgba(255,255,255,.3)' }} />)}</View>
      <Animated.View key={i} entering={FadeIn.duration(300)} style={{ flex: 1 }}>
        <T style={{ fontFamily: F.bold, fontSize: 17, marginBottom: 4 }}>{beats[i][0]}</T>
        <Say size={32}>{beats[i][1]}</Say>
        <View style={{ marginTop: 34 }}>{beats[i][2]}</View>
      </Animated.View>
      {(chat.sample || pattern.via === 'sample') && <Sample>Sample history</Sample>}
    </Pressable>
  );
}
