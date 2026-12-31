/**
 * The one silhouette: a small star of light with five soft points. The top one sweeps up like a flame and
 * leaves a crook where its spark rides; the side ones are its hands.
 * b: tip bend, h: tip height, w: wobble, p: puff, l / r: hands raised 0 to 1.
 */
export function lightPath(b = 0, h = 0, w = 0, p = 0, l = 0, r = 0): string {
  'worklet';
  const f = (n: number) => Math.round(n * 100) / 100, drop = Math.min(30, Math.abs(b) * 0.16);
  // x, y, handle length
  const q = [
    [139 + b, 8 - h + drop, 0.2], [133 + b * 0.62, 34 - h * 0.62 + drop * 0.4, 0.36], [140 + b * 0.16 + w, 64 - h * 0.12, 0.4],
    [166 + p + 17 * r, 106 - 40 * r, 0.3], [155 + p + 5 * r, 138 - 5 * r, 0.36], [135 + p * 0.6, 165, 0.32], [100, 162.5, 0.36],
    [65 - p * 0.6, 165, 0.32], [45 - p - 5 * l, 138 - 5 * l, 0.36], [34 - p - 17 * l, 104 - 40 * l, 0.3], [59 + b * 0.08 - w, 66 - h * 0.1, 0.4], [104 + b * 0.5, 36 - h * 0.6 + drop * 0.3, 0.36],
  ];
  const n = q.length;
  const dir = (i: number) => {
    const a = q[(i + n - 1) % n], c = q[(i + 1) % n], x = c[0] - a[0], y = c[1] - a[1], L = Math.sqrt(x * x + y * y) || 1;
    return [x / L, y / L];
  };
  let d = `M${f(q[0][0])} ${f(q[0][1])}`;
  for (let i = 0; i < n; i++) {
    const A = q[i], B = q[(i + 1) % n], u = dir(i), v = dir((i + 1) % n), L = Math.sqrt((B[0] - A[0]) * (B[0] - A[0]) + (B[1] - A[1]) * (B[1] - A[1]));
    d += `C${f(A[0] + u[0] * L * A[2])} ${f(A[1] + u[1] * L * A[2])} ${f(B[0] - v[0] * L * B[2])} ${f(B[1] - v[1] * L * B[2])} ${f(B[0])} ${f(B[1])}`;
  }
  return d + 'Z';
}
/** Four-point spark of radius r centred on (x, y). */
export function spark(r: number, x = 0, y = 0): string {
  const f = (n: number) => Math.round(n * 100) / 100, a = r * 0.13, c = r * 0.3;
  const P = (dx: number, dy: number) => `${f(x + dx)} ${f(y + dy)}`;
  return `M${P(0, -r)}C${P(a, -c)} ${P(c, -a)} ${P(r, 0)}C${P(c, a)} ${P(a, c)} ${P(0, r)}C${P(-a, c)} ${P(-c, a)} ${P(-r, 0)}C${P(-c, -a)} ${P(-a, -c)} ${P(0, -r)}Z`;
}
export const MARK = lightPath();
