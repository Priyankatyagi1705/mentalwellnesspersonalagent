import React, { useId } from 'react';
import { Text, View } from 'react-native';
import Svg, { Defs, Path, RadialGradient, Stop } from 'react-native-svg';
import { MARK, spark } from './shape';

/** The Companion mark: the character's own silhouette with its spark resting in the crook. `size` is the mark's height. */
export function Logo({ size = 48, wordmark = false, color = '#fff6e0' }: { size?: number; wordmark?: boolean; color?: string }) {
  const id = 'lg' + useId().replace(/[^a-zA-Z0-9]/g, ''), small = size < 40;
  return (
    <View accessible accessibilityRole="image" accessibilityLabel="Companion" style={{ flexDirection: 'row', alignItems: 'center' }}>
      <Svg width={size} height={size} viewBox="20 -4 180 180">
        <Defs>
          <RadialGradient id={id} gradientUnits="userSpaceOnUse" cx="94" cy="116" rx="112" ry="112" fx="94" fy="116">
            <Stop offset="0" stopColor="#fff3bf" /><Stop offset="0.28" stopColor="#ffe08a" /><Stop offset="0.52" stopColor="#ffb87c" /><Stop offset="0.76" stopColor="#ff8a5f" /><Stop offset="1" stopColor="#ff6b4a" />
          </RadialGradient>
        </Defs>
        <Path d={MARK} fill={`url(#${id})`} />
        <Path d={spark(small ? 28 : 23, 173, 42)} fill={color} />
      </Svg>
      {wordmark && <Text allowFontScaling={false} style={{ fontFamily: 'Fredoka_600SemiBold', fontSize: size * 0.62, lineHeight: size * 0.8, color, marginLeft: size * 0.16, letterSpacing: -size * 0.004 }}>Companion</Text>}
    </View>
  );
}
