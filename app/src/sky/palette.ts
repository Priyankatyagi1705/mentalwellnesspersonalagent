/** Hour by hour colour script for Ocean Beach. Interpolated on the UI thread, so the shader stays cheap. */
export const HORIZON = 0.675;
type RGB = [number, number, number];
const h = (s: string): RGB => [0, 2, 4].map((i) => parseInt(s.slice(i, i + 2), 16) / 255) as RGB;
const row = (hour: number, ...c: string[]) => ({ hour, c: c.map(h) });
//            top       mid       low       horizon   cloud lit cloud shade  sea      sand
export const KEYS = [
  row(15,    '0f4f7a', '1f769c', '4a9fb4', 'c3e2d0', 'f6efdf', '5f93ae', '10597a', '54483f'),
  row(16.1,  '174f7e', '3f76a0', 'a58f9c', 'f7cf98', 'ffdcb4', '7d82a4', '285f7e', '54413e'),
  row(16.6,  '204479', '6f6299', 'd37c7c', 'ffc077', 'ffbd8e', '80608f', '465180', '38283a'),
  row(17.05, '243770', '944f86', 'e26a66', 'ffb45c', 'ffa271', '764880', '4c3f74', '291a34'),
  row(17.4,  '262f66', '834480', 'dc606c', 'ff965c', 'ff7f70', '5c3a72', '3c2f64', '231630'),
  row(18,    '251d4c', '5c356a', 'a24e74', 'e67f66', 'd9627c', '422b5c', '2a214c', '1a1230'),
  row(18.6,  '1a1840', '402a5c', '6e3f6e', 'b06170', '94507c', '2e224e', '1d1a3e', '1a1533'),
  row(19.3,  '0c1631', '1c2b50', '354470', '5f5f82', '4e5280', '162040', '0e1c38', '151d36'),
  row(20.3,  '06132a', '0c2742', '15405a', '28697a', '3a6078', '0a1c34', '08202f', '12233a'),
  row(24,    '050e22', '09203a', '10364e', '1d4f60', '2f5068', '081830', '061826', '0f1e33'),
  row(27,    '060d23', '0b1f3c', '14334f', '274d63', '30506a', '09182f', '071727', '0f1d33'),
];
/** 8 colours, flat list of 24 numbers. */
export function paletteAt(hour: number): number[] {
  'worklet';
  const n = KEYS.length;
  let i = 0;
  while (i < n - 2 && hour > KEYS[i + 1].hour) i++;
  const a = KEYS[i], b = KEYS[i + 1];
  let k = (hour - a.hour) / (b.hour - a.hour);
  k = k < 0 ? 0 : k > 1 ? 1 : k;
  k = k * k * (3 - 2 * k) * 0.5 + k * 0.5;
  const out: number[] = [];
  for (let c = 0; c < 8; c++) for (let j = 0; j < 3; j++) out.push(a.c[c][j] + (b.c[c][j] - a.c[c][j]) * k);
  return out;
}
export const ss = (a: number, b: number, x: number) => {
  'worklet';
  let k = (x - a) / (b - a);
  k = k < 0 ? 0 : k > 1 ? 1 : k;
  return k * k * (3 - 2 * k);
};
/** Fractions of the screen: x, y, and how visible. */
export function sunAt(hour: number): [number, number, number] {
  'worklet';
  const k = (hour - 15) / 2.05;
  return [0.86 - 0.2 * k, 0.15 + (HORIZON - 0.15) * k, 1 - ss(17.25, 18.3, hour)];
}
export function moonAt(hour: number): [number, number, number] {
  'worklet';
  const k = ss(18.6, 25.5, hour);
  return [0.88 - 0.04 * k, 0.625 - 0.075 * k, ss(18.9, 20.4, hour)];
}
