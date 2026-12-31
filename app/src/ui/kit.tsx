import { ReactNode, useEffect } from 'react';
import { Pressable, StyleSheet, Text, TextStyle, View, ViewStyle } from 'react-native';
import { BlurView } from 'expo-blur';
import Animated, { FadeIn, FadeOut, useAnimatedStyle, useReducedMotion, useSharedValue, withDelay, withSpring, withTiming } from 'react-native-reanimated';
import { C, F } from '../theme';
import { feel } from '../haptics';

const SHADOW: TextStyle = { textShadowColor: 'rgba(8,20,44,.45)', textShadowRadius: 14, textShadowOffset: { width: 0, height: 1 } };

function Word({ w, i, delay, style }: { w: string; i: number; delay: number; style: TextStyle }) {
  const still = useReducedMotion();
  const k = useSharedValue(still ? 1 : 0);
  useEffect(() => { k.value = withDelay(delay + i * 55, withSpring(1, { damping: 16, stiffness: 120 })); }, []);
  const a = useAnimatedStyle(() => ({ opacity: Math.min(1, k.value), transform: [{ translateY: (1 - k.value) * 18 }] }));
  return <Animated.Text style={[style, a]}>{w + ' '}</Animated.Text>;
}
/** Large words that rise in one at a time. */
export function Say({ children, size = 38, delay = 0, style }: { children: string; size?: number; delay?: number; style?: ViewStyle }) {
  return (
    <View accessible accessibilityRole="header" accessibilityLabel={children} style={[{ flexDirection: 'row', flexWrap: 'wrap' }, style]}>
      {children.split(' ').map((w, i) => (
        <Word key={children + i} w={w} i={i} delay={delay} style={{ fontFamily: F.title, fontSize: size, lineHeight: size * 1.12, color: C.white, ...SHADOW }} />
      ))}
    </View>
  );
}
export function Sub({ children, delay = 350, style }: { children: ReactNode; delay?: number; style?: TextStyle }) {
  return <Animated.Text entering={FadeIn.delay(delay).duration(500)} style={[{ fontFamily: F.body, fontSize: 18, lineHeight: 26, color: C.white, marginTop: 10, ...SHADOW }, style]}>{children}</Animated.Text>;
}
export function Btn({ label, onPress, kind = 'main', style }: { label: string; onPress: () => void; kind?: 'main' | 'glass' | 'quiet'; style?: ViewStyle }) {
  const p = useSharedValue(1);
  const a = useAnimatedStyle(() => ({ transform: [{ scale: p.value }] }));
  return (
    <Animated.View style={[a, style]}>
      <Pressable accessibilityRole="button" onPress={() => { feel.tap(); onPress(); }}
        onPressIn={() => { p.value = withSpring(0.95, { damping: 14, stiffness: 400 }); }} onPressOut={() => { p.value = withSpring(1, { damping: 9, stiffness: 260 }); }}
        style={[s.btn, kind === 'main' && { backgroundColor: C.coral }, kind === 'glass' && { backgroundColor: 'rgba(255,255,255,.2)' }, kind === 'quiet' && { minHeight: 44 }]}>
        <Text style={{ fontFamily: F.bold, fontSize: kind === 'quiet' ? 16 : 18, color: kind === 'main' ? C.coralInk : C.white }}>{label}</Text>
      </Pressable>
    </Animated.View>
  );
}
export function Glass({ children, style, on }: { children: ReactNode; style?: ViewStyle; on?: boolean }) {
  return (
    <View style={[{ borderRadius: 26, overflow: 'hidden' }, style]}>
      <BlurView intensity={34} tint="dark" style={StyleSheet.absoluteFill} />
      <View style={[StyleSheet.absoluteFill, { backgroundColor: on ? C.coral : 'rgba(14,32,62,.42)' }]} />
      {children}
    </View>
  );
}
export const T = ({ children, style }: { children: ReactNode; style?: TextStyle }) => <Text style={[{ fontFamily: F.body, fontSize: 16, lineHeight: 22, color: C.white }, style]}>{children}</Text>;
/** Honest label shown whenever something on screen is not live. */
export function Sample({ children = 'Sample data' }: { children?: string }) {
  return <Animated.Text entering={FadeIn.delay(600)} exiting={FadeOut} style={{ fontFamily: F.body, fontSize: 14, color: 'rgba(255,255,255,.85)', textAlign: 'center', ...SHADOW }}>{children}</Animated.Text>;
}
export const to = (v: number, ms = 1600) => withTiming(v, { duration: ms });
const s = StyleSheet.create({ btn: { minHeight: 58, borderRadius: 29, alignItems: 'center', justifyContent: 'center', paddingHorizontal: 26 } });
