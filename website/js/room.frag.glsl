#version 300 es
precision highp float;
uniform sampler2D uTone, uToneRoom, uToneWall, uMaps, uCuts, uGate, uOil, uWall;
uniform vec2 uRes, uPan;
uniform vec3 uAt, uLamp;
uniform vec4 uLens;
uniform vec2 uShade;
uniform float uWide, uPitch, uInk, uOilOn, uDpr, uTime;
out vec4 color;

const vec3 BONE = vec3(.804, .769, .729);
const vec2 SUN = vec2(.451, .3597);
const float HORIZON = .425;

float hash(vec2 p) {
  vec3 q = fract(vec3(p.xyx) * .1031);
  q += dot(q, q.yzx + 33.33);
  return fract((q.x + q.y) * q.z);
}

float far(float near) { return 1. / mix(.34000, 1.05000, near); }

// where the ray through screen point s meets a surface z away
vec2 meet(vec2 s, float z) { return .5 + (uAt.xy + s * (z - uAt.z)) / z; }

float within(vec2 uv) {
  vec2 a = step(vec2(0), uv) * step(uv, vec2(1));
  return a.x * a.y;
}

// the two sheets of uMaps, kept off each other's edge
vec3 sheet(vec2 uv, float second) {
  return texture(uMaps, vec2(uv.x, (clamp(uv.y, .003, .997) + second) * .5)).rgb;
}

float mark(vec2 p, float kind) {
  p = abs(p - .5);
  float bar = step(p.y, .07) * step(p.x, .3);
  float post = step(p.x, .07) * step(p.y, .3);
  if (kind < .4) return max(bar, post);
  if (kind < .65) return bar;
  if (kind < .85) return step(abs(p.y - .14), .06) * step(p.x, .28);
  return step(p.x, .08) * step(abs(p.y - .2), .08);
}

void main() {
  vec2 frag = vec2(gl_FragCoord.x, uRes.y - gl_FragCoord.y);
  vec2 view = frag / uRes;
  vec2 s = (view - .5) * vec2(uWide, uWide * uRes.y / uRes.x * 1.77778) + uPan;
  float lamp = uLamp.z * exp(-dot(frag - uLamp.xy, frag - uLamp.xy) / pow(.23 * min(uRes.x, uRes.y * 1.5), 2.));

  // the shore: walk the ray back onto its own depth
  vec2 uv = meet(s, far(.01));
  vec3 map;
  for (int i = 0; i < 5; i++) { map = sheet(uv, 1.); uv = meet(s, far(map.r)); }
  // above the canvas the sky folds back on itself
  uv.y = abs(uv.y);
  float in0 = within(uv);

  // the swell rolls in, longer and slower the nearer it comes
  float out0 = sqrt(max(uv.y - HORIZON, 0.));
  float swell = map.b * sin(out0 * 62. - uTime * .95 + 2.2 * sin(uv.x * 5. + uTime * .11) + sin(uv.x * 17. - uTime * .23) * .6);
  uv += swell * out0 * vec2(.006, .011);

  // the clouds turn over slowly, with what is in them
  vec2 drift = vec2(sin(uv.y * 8. + uTime * .19), cos(uv.x * 6. + uTime * .15)) * .0035;
  float demons = texture(uToneWall, uv + drift).r;
  float tone = texture(uToneRoom, uv).r * (.62 + .5 * lamp) * (1. + .5 * swell);
  tone = max(tone * (1. - .75 * lamp * step(.01, demons)), demons * min(.16 + lamp * 1.05, 1.)) * in0 * smoothstep(0., .06, uv.x);
  vec3 oil = texture(uWall, uv).rgb * in0 * 1.15;
  vec2 cut = vec2(uv.x * 2880., uv.y * 1620. + (.45 * map.g + .55 * map.r) * 100. + swell * out0 * 26.);

  // the sun's last light stands around it
  vec2 ray = (uv - SUN) * vec2(1.77778, 1.);
  float turn = atan(ray.y, ray.x), reach = length(ray);
  float flare = sin(turn * 11. + uTime * .31) * sin(turn * 7. - uTime * .23) * .5 + .5;
  float corona = exp(-max(reach - .05, 0.) * mix(34., 13., flare)) * step(.05, reach) * step(uv.y, HORIZON);
  tone = min(1., tone + corona * .5);
  oil += vec3(1., .36, .1) * corona * .3;
  tone = mix(tone, 1.2, step(reach, .052) * smoothstep(.3, .5, tone));
  // what is small and worth reading is cut with a finer tool
  float detail = smoothstep(1., .4, length((uv - vec2(.497, .925)) / vec2(.11, .09)));
  tone = mix(tone, smoothstep(.1, .8, texture(uToneRoom, uv).r) * .78, detail);

  // the officers, up on the bank
  float a;
  uv = meet(s, far(.21200));
  a = texture(uCuts, uv).b * within(uv);
  tone = mix(tone, texture(uTone, uv).r * (1.05 + .4 * lamp), a);
  oil = mix(oil, texture(uOil, uv).rgb, a);
  detail = max(detail * (1. - a), a);
  if (a > .5) cut = vec2(uv.x * 2880., uv.y * 1620. + sheet(uv, 0.).g * 60.);

  // Napoleon
  uv = meet(s, far(.45));
  for (int i = 0; i < 3; i++) { map = sheet(uv, 0.); uv = meet(s, far(map.r)); }
  a = texture(uCuts, uv).r * within(uv);
  tone = mix(tone, texture(uTone, uv).r * (.94 + .3 * lamp), a);
  oil = mix(oil, texture(uOil, uv).rgb, a);
  detail = mix(detail, smoothstep(1., .7, length((uv - vec2(.6, .235)) / vec2(.062, .12))), a);
  if (a > .5) cut = vec2(uv.x * 2880., uv.y * 1620. + (.45 * map.g + .55 * map.r) * 100.);

  // the mask in the sand, small enough to stand flat
  uv = meet(s, far(.38800));
  a = texture(uCuts, uv).g * within(uv);
  tone = mix(tone, texture(uTone, uv).r * (1.1 + .4 * lamp), a);
  oil = mix(oil, texture(uOil, uv).rgb, a);
  detail = max(detail, a);
  if (a > .5) cut = vec2(uv.x * 2880., uv.y * 1620. + sheet(uv, 0.).g * 60.);
  oil = pow(oil, vec3(.82)) * 1.1;

  // spray hangs in the air at three depths
  float dust = 0.;
  for (int i = 0; i < 3; i++) {
    float z = .62 + float(i) * .42;
    vec2 q = (uAt.xy + s * (z - uAt.z)) / z * vec2(16., 9.) * (1.1 + float(i) * .5) + vec2(uTime * .02, -uTime * (.035 + .012 * float(i)));
    vec2 id = floor(q);
    vec2 to = fract(q) - vec2(.2 + .6 * hash(id + 3.), .2 + .6 * hash(id + 11.)) - .12 * vec2(sin(uTime * .3 + hash(id) * 6.3), cos(uTime * .23 + hash(id) * 6.3));
    float size = length(to / fwidth(q.x)) / uDpr;
    dust = max(dust, smoothstep(1.7 - .35 * float(i), .6, size) * step(.45, hash(id + 5.)) * (.35 + .65 * lamp + .3 * hash(id + 17.)));
  }

  vec2 d2 = max(uLens.xy - frag, frag - uLens.zw);
  float d = max(d2.x, d2.y);

  // the gateway, and nothing but dark around it; the lens sees straight through it
  float ahead = .55000 - uAt.z;
  if (ahead > .02) {
    vec2 g = .5 + (uAt.xy + s * ahead) / .87000;
    g.y -= .012;
    vec4 stone = textureGrad(uGate, g, dFdx(g), dFdy(g));
    float outer = step(0., g.x) * step(g.x, 1.) * step(0., g.y);
    a = mix(1., stone.a, outer) * smoothstep(.02, .16, ahead);
    if (g.y > 1.) a = step(abs(g.x - .5), .3) < .5 ? 1. : 0.;
    a *= 1. - uOilOn * step(d, 0.);
    float light = dot(stone.rgb, vec3(.4, .45, .15)) * outer * step(g.y, 1.);
    float ridge = dot(textureLod(uGate, g, 4.).rgb, vec3(.4, .45, .15));
    float edge = smoothstep(0., .06, g.x) * smoothstep(1., .94, g.x) * smoothstep(1., .86, g.y);
    tone = mix(tone, clamp((light - .07) * 2.4, 0., .95) * edge * (.8 + .5 * lamp), a);
    oil = mix(oil, stone.rgb * 1.25 * edge, a);
    if (a > .5) cut = vec2(g.x * 2880., g.y * 1620. + ridge * 90.);
    dust *= mix(1., .4, a);
    detail *= 1. - a;
  }

  float clear = uRes.x > uRes.y
    ? smoothstep(uShade.x - .17, uShade.x + .17, view.x)
    : smoothstep(uShade.x + .08, uShade.x - .08, view.y);
  tone *= clear;
  dust *= .2 + .8 * clear;
  tone *= 1. - uShade.y * .8 * smoothstep(120., 50., frag.y / uDpr);

  // the plate is cut from the sun outward, ragged at its front
  float front = length((view - vec2(.45, .36)) * vec2(1., uRes.y / uRes.x)) * .8 + hash(floor(frag / (3. * uDpr))) * .12;
  tone *= smoothstep(0., .16, uInk * 1.2 - front);

  float phase = cut.y / uPitch;
  float ridge = abs(fract(phase) * 2. - 1.);
  float soft = 2. * max(min(fwidth(phase), .5), 1e-4);
  float flick = hash(vec2(floor(phase), floor(cut.x / uPitch)));
  float width = tone * .94 * mix(step(flick, tone * 7.), 1., smoothstep(.1, .2, tone));
  // where the plate is drawn large, or a small thing needs it, a finer line grows between every two
  float fine = max(smoothstep(4.6, 7.4, uPitch / (fwidth(cut.x) * uDpr)), detail * smoothstep(1.2, 1.7, uDpr));
  float line = max(
    clamp((width * (1. - .42 * fine) - ridge) / soft + .5, 0., 1.),
    clamp((width * .58 * fine - 1. + ridge) / soft + .5, 0., 1.) * step(.04, fine)
  ) * step(.02, tone);

  // the lights are crossed by a second, finer cut
  float phase2 = (cut.y * .52 + cut.x * .86) / uPitch;
  float ridge2 = abs(fract(phase2) * 2. - 1.);
  float cross2 = clamp((tone * 1.5 - .72 - ridge2) / (2. * max(min(fwidth(phase2), .5), 1e-4)) + .5, 0., 1.);
  vec3 ink = BONE * max(max(line, cross2 * .8), dust * uInk * .9);

  // loose marks gather round the lens, thick where the plate is bright
  float cell = 9. * uDpr;
  vec2 id = floor(frag / cell);
  float close = max(exp(-max(d, 0.) / (24. * uDpr)) - .03, 0.) * step(0., d) * uOilOn;
  float spot = step(hash(id + 7. + floor(uTime * 1.5)) + .001, close * (.1 + tone * 1.1));
  ink = mix(ink, BONE * mark(fract(frag / cell), hash(id + 31.)), spot);

  // the oil comes up through the lines rather than fading over them
  float rise = step(hash(floor(frag / (2. * uDpr))), uOilOn * 1.02) * step(d, 0.);
  color = vec4(mix(ink, oil, rise), 1);
}
