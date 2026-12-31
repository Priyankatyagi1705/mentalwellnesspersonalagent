import { Skia } from '@shopify/react-native-skia';
/** Companion drawn in light, on a 393 x 852 screen. The twelve GOLD stars in world.ts sit on these curves. */
const S = (d: string) => Skia.Path.MakeFromSVGString(d)!;
export const BODY = S('M224 223 C218 258 264 286 284 328 C300 358 306 392 298 420 C290 450 274 470 250 481 C218 497 174 497 142 481 C118 470 102 450 94 420 C84 380 96 340 124 310 C146 286 208 282 224 223 Z');
export const SMILE = S('M156 418 C166 452 226 452 236 418');
export const EYES: [number, number][] = [[160, 376], [232, 376]];
export const CHEEKS: [number, number][] = [[128, 412], [264, 412]];
