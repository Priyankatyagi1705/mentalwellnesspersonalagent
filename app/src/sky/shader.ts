import { Skia } from '@shopify/react-native-skia';
import { STARS, VOICE_AT } from '../world';
import { HORIZON } from './palette';

const f = (n: number) => n.toFixed(5);
const star = (i: number) => `float2(${f(STARS[i][0])}, ${f(STARS[i][1])} * A)`;

/** Coordinates are in screen widths: x 0..1, y 0..A (A = height / width). */
const SRC = `
uniform float2 res; uniform float t;
// palette: top, mid, low, horizon, cloud lit, cloud shade, sea, sand
uniform float3 pal0; uniform float3 pal1; uniform float3 pal2; uniform float3 pal3; uniform float3 pal4; uniform float3 pal5; uniform float3 pal6; uniform float3 pal7;
uniform float3 sun; uniform float3 moon;
uniform float night; uniform float storm; uniform float part; uniform float voice;
uniform float lift; uniform float link; uniform float aurora; uniform float flash; uniform float flashX;
uniform float2 tilt; uniform float ground; uniform float joy;

float hash(float2 p){ float3 q = fract(p.xyx * .1031); q += dot(q, q.yzx + 33.33); return fract((q.x + q.y) * q.z); }
float noise(float2 p){
  float2 i = floor(p), u = fract(p); u = u*u*u*(u*(u*6.-15.)+10.);
  return mix(mix(hash(i), hash(i+float2(1,0)), u.x), mix(hash(i+float2(0,1)), hash(i+float2(1,1)), u.x), u.y);
}
float2 rot(float2 p){ return float2(p.x*.8 + p.y*.6, p.y*.8 - p.x*.6); }
float fbm3(float2 p){ float s = .5*noise(p); p = rot(p)*2.03+7.1; s += .3*noise(p); p = rot(p)*2.07+3.7; return s + .2*noise(p); }
float fbm5(float2 p){
  float s = .48*noise(p); p = rot(p)*2.03+7.1; s += .26*noise(p); p = rot(p)*2.07+3.7; s += .14*noise(p);
  p = rot(p)*2.11+1.3; s += .08*noise(p); p = rot(p)*2.05+5.9; return s + .04*noise(p);
}
// rounded heads of cumulus: spheres packed on spheres
float lump(float2 p){
  float2 i = floor(p), u = fract(p); float m = 1.2;
  for (int y = -1; y <= 1; y++) for (int x = -1; x <= 1; x++) {
    float2 g = float2(float(x), float(y)); float n = hash(i+g);
    float2 d = g + .5 + .42*float2(cos(n*43.), sin(n*43.)) - u;
    float q = dot(d,d); m = m - max(.18-abs(m-q),0.)*max(.18-abs(m-q),0.)*1.39 - max(m-q,0.);
  }
  return 1. - m;
}
float puff(float2 p){ return .56*lump(p) + .27*lump(rot(p)*2.13+4.3) + .13*lump(p*4.4+1.7) + .07*noise(p*11.); }
float seg(float2 p, float2 a, float2 b, out float h){ float2 q = p-a, d = b-a; h = clamp(dot(q,d)/dot(d,d), 0., 1.); return length(q-d*h); }

float3 skyAt(float y){
  float3 c = mix(pal0, pal1, smoothstep(.02, .55, y));
  c = mix(c, pal2, smoothstep(.48, .90, y));
  return mix(c, pal3, smoothstep(.80, 1.0, y));
}

half4 main(float2 frag){
  float A = res.y / res.x;
  float2 p = frag / res.x;
  float2 uv = float2(p.x, p.y / A);

  // the voice bends the whole world, like a finger on still water
  float2 vo = float2(${f(VOICE_AT[0])}, ${f(VOICE_AT[1])} * A);
  float ring = 0.; float loud = pow(clamp(voice,0.,1.), .6);
  if (voice > .002) {
    float2 v = p - vo; float r = length(v) + 1e-4;
    float env = loud * exp(-r*1.45) * smoothstep(.06, .2, r);
    float ph = r*34. - t*6. + 1.2*sin(r*9. - t*2.);
    p += v/r * sin(ph) * env * .022;
    ring = cos(ph) * env;
  }
  float hz = ${f(HORIZON)} * A;
  float2 par = tilt / 393.;
  float e = hz - p.y;
  float2 sp = float2(sun.x, sun.y*A) + par*.15;
  float2 mp = float2(moon.x, moon.y*A) + par*.15;
  float day = 1. - night;
  float3 warm = float3(1., .70, .38);
  float gx = p.x + par.x*.5, cx = gx-.5;
  float gA = ground*A, rise = clamp((.86-ground)/.36, 0., 1.);
  float far = gA - .055*smoothstep(.62, 1.05, gx) - .07*smoothstep(.36, -.05, gx) - .008*sin(gx*9.+1.) + .012;
  float near = gA + .012*(1.-cos(cx*4.)) + .010*sin(gx*7.+.5)*smoothstep(.1,.5,abs(cx)) + rise*cx*cx*(.16+.12*cx);
  bool seen = p.y - near < .004;  // sand hides everything behind it, so skip that work
  float3 col = pal7;

  float open = 0.;
  float2 po = float2(.5, .38*A);

  if (seen && e > 0.) {
    float y = clamp(1. - e/hz, 0., 1.);
    col = skyAt(y);

    // sun: disc, halo, and a wide band of colour along the horizon
    float2 sd = p - sp;
    float ds = length(sd);
    float low = smoothstep(.30*A, .64*A, sp.y);
    float halo = exp(-ds*5.) * .55 + exp(-length(sd*float2(.6,1.7))*3.2) * .55 * low;
    float3 sunC = mix(float3(1.,.95,.82), float3(1.,.66,.36), low);
    col = mix(col, sunC, clamp(halo*mix(.62, .92, low), 0., 1.) * sun.z);
    col += float3(.22,.13,.05) * exp(-ds*11.) * sun.z;
    float disc = mix(smoothstep(.074, .006, ds)*.9, smoothstep(.0625, .0565, ds), low) * sun.z;
    col += float3(.80,.66,.40) * (exp(-ds*13.)*1.1 + exp(-ds*5.)*.34 + exp(-ds*2.2)*.12) * (1.-low) * sun.z;
    col = mix(col, mix(float3(1.3,1.28,1.18), float3(1.45,1.25,.98), low), disc);

    if (night > .01) {
      // faint river of stars
      float2 g = rot(p - float2(.3,.5));
      float band = exp(-g.y*g.y*9.) * fbm5(g*4.+2.);
      col += float3(.16,.24,.34) * band * band * 1.3 * night * smoothstep(1., .4, y);
      float2 md = p - mp; float dm = length(md);
      col += float3(.50,.66,.72) * (exp(-dm*9.)*.42 + exp(-dm*2.6)*.14) * moon.z;
      float R = .058;
      if (dm < R*1.1) {
        float2 q = md/R; float z = sqrt(max(0., 1.-dot(q,q)));
        float lit = smoothstep(-.12, .5, dot(float3(q, z), normalize(float3(-.55,-.35,.75))));
        float maria = smoothstep(.45, .68, fbm3(q*1.7+11.));
        float3 mc = mix(float3(.99,.95,.86), float3(.74,.77,.78), maria*.75) * (.86+.14*z);
        col = mix(col, mc, smoothstep(R*1.02, R*.97, dm) * mix(.1, 1., lit) * moon.z);
      }
    }

    if (joy > .002) {
      float2 jd = (p - float2(.5, .43*A)) * float2(1., .8);
      float jn = fbm3(p*3.4 + float2(t*.03, -t*.05));
      float jr = length(jd);
      col += float3(.98,.60,.26) * exp(-jr*jr*7.) * (.10+.50*jn*jn) * smoothstep(.35,1.,joy);
      float wave0 = jr - max(0., joy-.55)*2.4;
      col += float3(1.,.78,.44) * exp(-wave0*wave0*160.) * .34 * smoothstep(.55,.62,joy) * (1.-smoothstep(.72,1.,joy));
    }

    if (storm < .985 || part > .01) {
    // fair weather clouds on a plane that runs to the horizon
    float k = 1./(e + .20);
    float2 cp = float2((p.x-.5+par.x*.4)*k*1.15 + t*.006, k*2.5) ;
    float2 wq = cp*float2(1.1, 1.);
    wq += (fbm3(wq*1.3+3.)-.5)*.75;
    float cd = fbm5(wq*float2(1.9,2.3));
    float2 toSun = normalize(float2((sp.x-p.x)*1.3, .55));
    float cl = fbm3((wq + toSun*.17)*float2(1.9,2.3));
    float dens = smoothstep(.47, .72, cd) * smoothstep(.0, .16, e) * smoothstep(1.55, .8, e);
    dens *= mix(mix(.62,.92,low), .42, max(night, 1.-sun.z)) * mix(1., .78, smoothstep(.45,.75,e));
    float lit = clamp(.42 + (cd-cl)*3.4, 0., 1.);
    float3 cc = mix(pal5, pal4, lit);
    cc += sunC * exp(-ds*2.6) * (1.-dens*.6) * .5 * sun.z;
    col = mix(col, cc, dens*(1.-storm*.5));

    // a bank of cumulus resting on the water
    float bh = .035 + .15*fbm3(float2(p.x*2.6 - t*.004 + 1.7, 4.2)) ;
    float bp = puff(float2(p.x*6. - t*.006, e*8.+2.));
    float bank = smoothstep(0., .035, bh*(.45+bp*.9) - e) * smoothstep(-.01,.05,e);
    float bl = clamp((bp-.5)*1.6 + e*3.5, 0., 1.);
    float3 bc = mix(mix(pal5, pal2, .45), mix(pal4, pal3, .3), bl);
    col = mix(col, bc + sunC*exp(-ds*4.)*.35*sun.z, bank*.72*(1.-disc*.6));
    }

    // the storm: tall soft towers sliding in from the right
    if (storm > .002) {
      float2 q = float2(p.x + par.x*.8 - (1.-storm)*.5, p.y);
      float depth = 1. + 1.1*smoothstep(.75, .05, e);
      float2 s1 = float2((q.x-.5)*depth, q.y*(.75+.55*depth))*2.15 + float2(t*.014+3., -t*.003);
      s1 += (float2(noise(s1*1.7+t*.012), noise(s1*1.7+9.))-.5)*.30 + (float2(noise(s1*6.), noise(s1*6.+5.))-.5)*.10;
      float h0 = puff(s1);
      float2 L = normalize(float2(-.45, -.9));
      if (part > .01) L = normalize(mix(L, (po-p)*float2(1.,1.) + 1e-4, part*.8));
      float h1 = puff(s1 + L*.16);
      float big = fbm3(s1*.62 + 5.);
      float cov = smoothstep(0., .42, storm*1.75 - (1.-p.x)*1.15 + (h0-.55)*.7 + (big-.5)*.5);
      if (part > .002) {
        float2 oq = (p - po) / (float2(.50, .60) * (.35+.65*part));
        float od = length(oq) + ((h0-.6)*.62 + (big-.5)*.8 + (noise(p*7.+3.)-.5)*.22) * (1.7-.7*part);
        open = (1.-smoothstep(.45, 1., od)) * smoothstep(0., .3, part);
      }
      float shape = clamp(.36 + (h0-h1)*1.55 + (h0-.62)*1.05 + (big-.5)*1.5, 0., 1.);
      float3 dk = mix(float3(.125,.165,.275), pal5*.8, .42);
      float3 lt = mix(float3(.60,.66,.80), pal4, .45*day) * mix(.84, .72, night);
      float3 sc = mix(dk, lt, shape*shape*(3.-2.*shape));
      sc = mix(sc, dk*.8, smoothstep(.35, 1.3, e)*.42);
      sc = mix(sc, mix(pal2, pal3, .5), smoothstep(.22, .0, e)*.55);
      // lightning is only ever a lantern glowing deep inside a cloud
      float2 fp = p - float2(flashX, .46*A);
      sc += float3(.62,.66,.86) * flash * exp(-dot(fp,fp)*7.) * (.25+.75*shape) * .62;
      float rim = open*(1.-open)*4.;
      sc += warm * (rim*.34 + exp(-length(p-po)*2.6)*.30*part) * (.35+.9*shape);
      // clear warm air behind the opening
      float od2 = length((p-po)*float2(1.,.8));
      float3 glow = mix(float3(.96,.66,.38), float3(.80,.46,.44), smoothstep(.0,.34,od2));
      glow = mix(glow, float3(.42,.36,.56), smoothstep(.24,.62,od2));
      float3 behind = mix(col, glow, smoothstep(0.,.5,part)*.88);
      col = mix(col, mix(sc, behind, open), cov);
      open *= cov;
    }
  } else if (seen) {
    // the Pacific
    float d = -e; float D = (A - hz);
    float z = 1./(d + .022);
    float2 w = float2((p.x-.5+par.x*.3)*z*2.2, z*3.2);
    float n1 = noise(w*float2(.9,2.2) + float2(t*.22, t*.55));
    float n2 = noise(w*float2(2.3,5.1) - float2(t*.31, -t*.8));
    float wave = n1*.6 + n2*.4;
    float m = clamp(1. - d*1.9 - (wave-.5)*.55, 0., 1.);
    col = mix(pal6*.72, skyAt(m)*.86, .30 + .52*m*m);
    col = mix(col, pal6*.55, smoothstep(.45,.75,wave)*.35);
    // glitter path
    float sx = abs(p.x - sp.x - (wave-.5)*.05);
    float lowS = smoothstep(.35*A, .66*A, sp.y);
    float width = .035 + d*.55;
    float gl = exp(-sx*sx/(width*width));
    float spark = smoothstep(.50, .74, wave);
    col += float3(1.,.70,.40) * gl * (.20 + 1.05*spark) * exp(-d*1.6) * sun.z * mix(.28, 1., lowS) * (1.-storm*.85);
    float mx = abs(p.x - mp.x - (wave-.5)*.05);
    float mg = exp(-mx*mx/(width*width*.6));
    col += float3(.62,.78,.82) * mg * (.07 + .75*spark) * exp(-d*2.4) * moon.z * (1.-storm*.8);
    float3 st = mix(float3(.13,.20,.30), pal6, .45);
    col = mix(col, st*(.45+1.1*wave), storm*.50);
    // light through the storm lands on the water
    float ox = abs(p.x-.5-(wave-.5)*.05);
    col += warm * exp(-ox*ox*16.) * (.16+.62*spark) * part*storm;
    float jx = abs(p.x-.5-(wave-.5)*.06);
    col += float3(1.,.72,.38) * exp(-jx*jx*9.) * (.05+.5*spark) * joy;
    // long pacific breakers
    for (int i = 0; i < 3; i++) {
      float fi = float(i);
      float cyc = fract(t*.035 + fi*.333);
      float by = D*(.20 + cyc*.42) + (noise(float2(p.x*3.+fi*9., fi+t*.05))-.5)*.05;
      float q = d - by;
      float life = sin(cyc*3.1416);
      float foam = smoothstep(-.004, .003, q) * exp(-max(q,0.)*mix(60.,26.,cyc));
      float lace = noise(float2(p.x*34.+fi*7.+q*30., q*120.-t*.5))*.5 + noise(float2(p.x*11.-fi*3., q*40.+t*.12+fi))*.5;
      foam *= smoothstep(.30, .72, lace + .12) * (.35+.65*smoothstep(.25,.7,noise(float2(p.x*2.6+fi*4., fi+t*.03))));
      col = mix(col, mix(pal4, pal3, .4)*mix(1.,.72,storm), foam*life*.62);
    }
    // haze where sea meets sky
    col = mix(col, skyAt(1.)*mix(1.,.55,storm*.7), exp(-d*46.)*.55);
  }

  if (seen) {
  // headland and Seal Rocks
  float hx = p.x + par.x*.25;
  float land = smoothstep(.70, 1.02, hx)*.085*(.75+.5*noise(float2(hx*11.,3.))) + .006*noise(float2(hx*60.,1.))*step(.72,hx);
  float rock = max(.026 - abs(hx-.135)*.55, .018 - abs(hx-.195)*.7) + .008*(noise(float2(hx*70.,8.))-.5);
  land = max(land*step(.70,hx), rock);
  float lm = smoothstep(-.002, .003, land - max(e, -e*7.));
  col = mix(col, mix(pal5*.72, skyAt(.97), .22)*mix(1.,.62,storm), lm*.92);

  // aurora: two silk curtains
  if (aurora > .002) {
    float3 au = float3(0.);
    for (int i = 0; i < 2; i++) {
      float fi = float(i);
      float x = p.x*1.3 + fi*2.7;
      float c = (.47 - fi*.13)*A + .13*sin(x*2.6 + t*.21 + fi) + .06*sin(x*5.7 - t*.33) + .05*(fbm3(float2(x*2., t*.09))-.5);
      float u = c - p.y + .012*sin(p.x*30.+t*.5);
      float fold = noise(float2(x*7. + sin(u*3.+t*.2)*.5, t*.16)) ;
      float ray = .35 + .65*noise(float2(x*46. + u*2., t*.35)) ;
      float body = smoothstep(-.012, .035, u) * exp(-max(u,0.)*(3.4 + 3.*fold));
      float3 hue = mix(float3(.20,.95,.66), float3(.24,.62,.98), smoothstep(.04,.30,u));
      hue = mix(hue, float3(.86,.42,.86), smoothstep(.22,.60,u));
      au += hue * body * (.30+.9*fold) * ray * (1.-fi*.35);
    }
    au *= aurora * smoothstep(.0,.12,uv.y) * step(0., e);
    if (e <= 0.) {
      au = float3(.12,.55,.46) * exp(e*3.) * (.25+.5*noise(float2(p.x*9., e*60.+t))) * aurora * .6;
    }
    col = col*(1.-aurora*.22) ;
    col = 1.-(1.-clamp(col,0.,1.))*(1.-clamp(au*.95,0.,1.));
  }

  // god rays
  float2 rs = float2(.5, .20*A);
  if (part > .002) {
    float2 v = p - rs; float an = v.x/max(v.y, .02);
    float rr = noise(float2(an*9. + t*.05, 2.))*.6 + noise(float2(an*23. - t*.07, 5.))*.4;
    rr = smoothstep(.30, .82, rr);
    float cone = exp(-an*an*7.) * smoothstep(.10, .62, v.y) * smoothstep(1.62, .7, v.y);
    col += warm * (rr*.40+.10) * cone * smoothstep(0.,.8,part) * max(storm,.35);
  }

  }

  // dunes: they rise in front of the sea when a stage needs quiet ground
  float3 sand = pal7, rimC = mix(pal4, pal3, .5);
  float side = clamp(1. - abs(gx-sp.x)*1.5, 0., 1.) * sun.z;
  float3 moonC = float3(.42,.60,.70) * moon.z * (.35+.65*clamp(1.-abs(gx-mp.x)*1.3,0.,1.)) * (1.-storm*.6);
  float fm = smoothstep(-.0015, .0025, p.y-far);
  if (fm > 0.) {
    float dd = max(p.y-far, 0.);
    float3 c = mix(sand*1.5, skyAt(.85)*.5, .28);
    c += rimC * exp(-dd*70.) * (.16+.40*side) * (1.-storm*.6) + moonC*exp(-dd*60.)*.30;
    col = mix(col, c*(1.-smoothstep(0.,.2,dd)*.4), fm);
  }
  float nm = smoothstep(-.0015, .0025, p.y-near);
  if (nm > 0.) {
    float dd = max(p.y-near, 0.);
    float bend = noise(float2(gx*3.2, dd*6.));
    float rip = noise(float2(gx*5. + dd*10., (dd*80. + bend*9.)/(1.+dd*1.2)));
    float grain = hash(floor(frag)) - .5;
    float3 c = sand*(1.16 + (rip-.5)*(.50*exp(-dd*4.)+.20) + (bend-.5)*.34 + grain*.09);
    // a second fold of sand, lit along its lip
    float d2 = dd - (.26 + .10*sin(gx*3.1+.7) + .05*gx);
    float lip = d2 > 0. ? exp(-d2*16.) : exp(d2*70.)*.25;
    c += (sand*.55 + rimC*.05 + moonC*.05) * lip * (.35+.5*side+.3*moon.z) * rise;
    c *= 1. - .22*rise*smoothstep(-.16,-.01,d2)*step(d2,0.);
    c += rimC * (exp(-dd*42.)*(.12+.36*side) + exp(-dd*9.)*rip*.07) * (1.-storm*.55);
    c += moonC * (exp(-dd*55.)*.42 + exp(-dd*8.)*rip*.10);
    c += warm * exp(-cx*cx*14. - dd*5.) * (.30+.22*rip) * part * max(storm,.35);
    c += float3(1.,.70,.36) * exp(-cx*cx*9. - dd*7.) * (.10+.16*rip) * joy;
    float gl = step(.9988, grain+.5) * (.5+.5*sin(t*1.7+gx*90.));
    c += (rimC*sun.z*.5 + moonC*.7) * gl * exp(-dd*3.);
    c *= 1.-smoothstep(.02,.6,dd)*.34;
    col = mix(col, c, nm);
  }

  // the crest of each voice ring catches light
  if (voice > .002) {
    float crest = pow(max(ring,0.), 1.5);
    float3 rc = mix(float3(1.,.86,.70), float3(.72,.94,.92), night);
    col += rc * crest * .66;
    col *= 1. - max(-ring,0.)*.28;
    float r = length(frag/res.x - vo);
    col += rc * exp(-r*7.) * loud * .34;
  }

  // the spoken note rising
  if (lift > .001 && lift < .999) {
    float2 a = vo, b = ${star(3)}, m = float2(.16, .42*A);
    float2 prev = float2(0.); float best = 0.; float h;
    float2 fp = frag/res.x;
    for (int i = 0; i <= 14; i++) {
      float u = lift - float(14-i)*.030*(.4+.6*lift);
      u = clamp(u, 0., 1.);
      float2 c = mix(mix(a,m,u), mix(m,b,u), u);
      c.x += .012*sin(u*26.+t*1.4)*(1.-float(i)/14.);
      if (i > 0 && u > 0.) {
        float d = seg(fp, prev, c, h);
        float w = (float(i-1)+h)/14.;
        best = max(best, w*w*(exp(-d*d/(.00003+.00009*w))*.95 + exp(-d*24.)*.42));
      }
      prev = c;
    }
    float d = length(fp-prev);
    float fade = 1.-smoothstep(.93,1.,lift);
    col += float3(1.,.84,.56) * (best + exp(-d*13.)*.65 + exp(-d*4.)*.20) * fade;
  }

  // light running through the Sunday stars
  if (link > .001) {
    float2 fp = frag/res.x; float h; float g = 0.; float3 L3;
    float2 s0 = ${star(0)}, s1 = ${star(1)}, s2 = ${star(2)}, s3 = ${star(3)};
    float k = link*3.;
    float d = seg(fp, s0, mix(s0,s1,clamp(k,0.,1.)), h);
    if (k > 1.) d = min(d, seg(fp, s1, mix(s1,s2,clamp(k-1.,0.,1.)), h));
    if (k > 2.) d = min(d, seg(fp, s2, mix(s2,s3,clamp(k-2.,0.,1.)), h));
    float done = smoothstep(.94, 1., link);
    float run = .8+.2*sin(fp.x*14.-t*1.8);
    g = exp(-d*70.)*.42*run + exp(-d*15.)*(.10+.20*done);
    col += float3(.78,.93,1.) * g;
    float2 head = k<1. ? mix(s0,s1,k) : (k<2. ? mix(s1,s2,k-1.) : mix(s2,s3,k-2.));
    float dh = length(fp-head);
    col += float3(1.,.95,.82) * (exp(-dh*40.)*.9+exp(-dh*12.)*.3) * (1.-done);
  }

  col *= mix(.84, 1., smoothstep(0., .42, uv.y));
  col *= 1. - .16*smoothstep(.3, .75, abs(uv.x-.5)*1.2);
  float3 x = max(col - .72, 0.);
  col = min(col, .72) + x/(1.+x*2.4);
  col += (hash(frag + fract(t)*61.) - .5) * .014;
  return half4(half3(col), 1.);
}`;
export const skyEffect = Skia.RuntimeEffect.Make(SRC);
