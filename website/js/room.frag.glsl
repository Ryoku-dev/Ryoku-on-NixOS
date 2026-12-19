#version 300 es
precision highp float;
uniform sampler2D uOil, uDepth, uGate;
uniform vec2 uRes, uPan;
uniform vec3 uAt, uLamp;
uniform vec4 uLens;
uniform vec2 uShade;
uniform float uWide, uPitch, uInk, uOilOn, uDpr, uTime;
out vec4 color;

const vec3 BONE = vec3(.804, .769, .729);
const vec2 SUN = vec2(.358, .681);

float hash(vec2 p) {
  vec3 q = fract(vec3(p.xyx) * .1031);
  q += dot(q, q.yzx + 33.33);
  return fract((q.x + q.y) * q.z);
}

float luma(vec3 c) { return dot(c, vec3(.299, .587, .114)); }
float far(float near) { return 1. / mix(.34, 1.05, near); }
vec2 meet(vec2 s, float z) { return .5 + (uAt.xy + s * (z - uAt.z)) / z; }
float within(vec2 uv) {
  vec2 a = step(vec2(0), uv) * step(uv, vec2(1));
  return a.x * a.y;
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

  // Follow the soft, hand-mapped depth field through the observatory.
  vec2 uv = meet(s, far(.12));
  for (int i = 0; i < 4; i++) {
    float near = texture(uDepth, uv).r;
    uv = mix(uv, meet(s, far(near)), .68);
  }
  float depth = texture(uDepth, uv).r;
  float inside = within(uv);
  vec2 safeUv = clamp(uv, 0., 1.);
  vec3 oil = texture(uOil, safeUv).rgb;
  float brightness = luma(oil);
  float broad = luma(textureLod(uOil, safeUv, 4.4).rgb);
  float medium = luma(textureLod(uOil, safeUv, 2.2).rgb);
  float relief = (broad * .72 + medium * .28) * 63. + depth * 44.;
  vec2 cut = safeUv * vec2(2880., 1620.);
  cut.y += relief + sin(safeUv.x * 14. + broad * 8.) * 2.4;

  float tone = pow(clamp((brightness - .022) * 1.28, 0., 1.), .94);
  tone = clamp(tone * 1.08 + (brightness - medium) * .42, 0., 1.);
  float edge = smoothstep(0., .025, uv.y) * smoothstep(1., .975, uv.y) *
    smoothstep(0., .025, uv.x) * smoothstep(1., .975, uv.x);
  oil *= edge;
  tone *= inside * edge * (.94 + .24 * lamp);
  float reach = length((safeUv - SUN) * vec2(1.77778, 1.));
  float glow = exp(-reach * 16.) * (.07 + .025 * sin(uTime * .36));
  tone = min(1., tone + glow * inside);

  float dust = 0.;
  for (int i = 0; i < 3; i++) {
    float z = .70 + float(i) * .48;
    vec2 p = (uAt.xy + s * (z - uAt.z)) / z * vec2(16., 9.) *
      (1.1 + float(i) * .5) + vec2(uTime * .012, -uTime * (.025 + .008 * float(i)));
    vec2 id = floor(p);
    vec2 to = fract(p) - vec2(.2 + .6 * hash(id + 3.), .2 + .6 * hash(id + 11.));
    float size = length(to / max(fwidth(p.x), .001)) / uDpr;
    dust = max(dust, smoothstep(1.5 - .28 * float(i), .55, size) * step(.76, hash(id + 5.)) *
      (.2 + .65 * lamp + .2 * hash(id + 17.)));
  }

  // The shared Hyperion gateway stands in front of the painting.
  vec2 d2 = max(uLens.xy - frag, frag - uLens.zw);
  float distance = max(d2.x, d2.y);
  float ahead = .55 - uAt.z;
  if (ahead > .02) {
    vec2 g = .5 + (uAt.xy + s * ahead) / .87;
    g.y -= .012;
    vec4 stone = textureGrad(uGate, g, dFdx(g), dFdy(g));
    float outer = step(0., g.x) * step(g.x, 1.) * step(0., g.y);
    float a = mix(1., stone.a, outer) * smoothstep(.02, .16, ahead);
    if (g.y > 1.) a = step(abs(g.x - .5), .3) < .5 ? 1. : 0.;
    a *= 1. - uOilOn * step(distance, 0.);
    float light = dot(stone.rgb, vec3(.4, .45, .15)) * outer * step(g.y, 1.);
    float ridge = dot(textureLod(uGate, g, 4.).rgb, vec3(.4, .45, .15));
    float edge = smoothstep(0., .06, g.x) * smoothstep(1., .94, g.x) * smoothstep(1., .86, g.y);
    tone = mix(tone, clamp((light - .07) * 2.4, 0., .95) * edge * (.8 + .5 * lamp), a);
    oil = mix(oil * inside, stone.rgb * 1.25 * edge, a);
    if (a > .5) cut = vec2(g.x * 2880., g.y * 1620. + ridge * 90.);
    dust *= mix(1., .4, a);
  }

  float clear = uRes.x > uRes.y
    ? smoothstep(uShade.x - .17, uShade.x + .17, view.x)
    : smoothstep(uShade.x + .08, uShade.x - .08, view.y);
  tone *= clear;
  dust *= .15 + .85 * clear;
  tone *= 1. - uShade.y * .8 * smoothstep(120., 50., frag.y / uDpr);

  float front = length((view - SUN) * vec2(1., uRes.y / uRes.x)) * .8 +
    hash(floor(frag / (3. * uDpr))) * .12;
  tone *= smoothstep(0., .16, uInk * 1.2 - front);

  float phase = cut.y / uPitch;
  float ridge = abs(fract(phase) * 2. - 1.);
  float soft = 2. * max(min(fwidth(phase), .5), 1e-4);
  float flick = hash(vec2(floor(phase), floor(cut.x / uPitch)));
  float width = tone * .92 * mix(step(flick, tone * 7.), 1., smoothstep(.1, .2, tone));
  float detail = smoothstep(.14, .4, depth);
  float fine = max(smoothstep(4.6, 7.4, uPitch / max(fwidth(cut.x) * uDpr, .001)),
    detail * smoothstep(1.2, 1.7, uDpr));
  float line = max(
    clamp((width * (1. - .42 * fine) - ridge) / soft + .5, 0., 1.),
    clamp((width * .58 * fine - 1. + ridge) / soft + .5, 0., 1.) * step(.04, fine)
  ) * step(.035, tone);

  float phase2 = (cut.y * .52 + cut.x * .86) / uPitch;
  float ridge2 = abs(fract(phase2) * 2. - 1.);
  float cross2 = clamp((tone * 1.5 - .74 - ridge2) /
    (2. * max(min(fwidth(phase2), .5), 1e-4)) + .5, 0., 1.);
  vec3 ink = BONE * max(max(line, cross2 * .82), dust * uInk * .7);

  float cell = 9. * uDpr;
  vec2 id = floor(frag / cell);
  float close = max(exp(-max(distance, 0.) / (24. * uDpr)) - .03, 0.) *
    step(0., distance) * uOilOn;
  float spot = step(hash(id + 7. + floor(uTime * 1.5)) + .001, close * (.08 + tone * .75));
  ink = mix(ink, BONE * mark(fract(frag / cell), hash(id + 31.)), spot);

  float rise = step(hash(floor(frag / (2. * uDpr))), uOilOn * 1.02) * step(distance, 0.);
  color = vec4(mix(ink, oil, rise), 1.);
}
