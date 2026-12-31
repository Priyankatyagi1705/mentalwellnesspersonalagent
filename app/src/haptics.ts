import { Platform } from 'react-native';
import * as H from 'expo-haptics';
const run = (f: () => Promise<void>) => { if (Platform.OS !== 'web') f().catch(() => {}); };
export const feel = {
  tick: () => run(() => H.selectionAsync()),
  soft: () => run(() => H.impactAsync(H.ImpactFeedbackStyle.Soft)),
  tap: () => run(() => H.impactAsync(H.ImpactFeedbackStyle.Light)),
  thud: () => run(() => H.impactAsync(H.ImpactFeedbackStyle.Medium)),
  yes: () => run(() => H.notificationAsync(H.NotificationFeedbackType.Success)),
};
