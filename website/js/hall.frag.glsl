#version 300 es
precision highp float;
precision highp sampler2DArray;
#define SLOTS 9
#define LIGHTS 3
// stone, baked by BAKE below: R the ink it takes, GB its slope, A how far it stands out
uniform sampler2D uWall, uVault, uMouth, uFilm;
uniform sampler2DArray uPlates;
uniform vec2 uRes, uTan, uShade;
uniform vec3 uCam, uLamp;
uniform vec4 uCentre[SLOTS];
uniform vec3 uRight[SLOTS];
uniform vec3 uUp[SLOTS];
// half width, light given, colour shown, loaded
uniform vec4 uState[SLOTS];
// the few pictures that are lit: centre and layer, then their right axis and power
uniform vec4 uLit[LIGHTS], uLitRight[LIGHTS];
uniform int uLights;
uniform float uPitch, uInk, uDpr, uSide;
out vec4 color;

const vec3 BONE = vec3(.804, .769, .729);
const float HALF = 4.20000, SPRING = 4.60000, TALL = .98000;
uniform float uEnd;
#define END uEnd
#define FILM vec3(0., 1.86, END + .45)
const vec2 FILMHALF = vec2(2.20444, 1.24000);

float hash(vec2 p) {
  vec3 q = fract(vec3(p.xyx) * .1031);
  q += dot(q, q.yzx + 33.33);
  return fract((q.x + q.y) * q.z);
}
float luma(vec3 c) { return dot(c, vec3(.3, .59, .11)); }

// lines `coord` apart that keep their density whatever the distance; `size` is one pixel in coord
float hatch(float coord, float size, float tone) {
  float level = log2(size * uPitch), whole = floor(level), part = level - whole;
  float apart = exp2(whole + 1.), phase = coord / apart, soft = size / apart;
  float width = tone / (2. * (2. - part));
  float a = clamp((width - abs(fract(phase + .5) - .5)) / soft + .5, 0., 1.);
  float b = clamp((width * (1. - part) - abs(fract(phase) - .5)) / soft + .5, 0., 1.);
  return max(a, b * (1. - smoothstep(.9, 1., part))) * smoothstep(.015, .07, tone);
}

// a dark picture still has to light a room, and a pale one must not bleach it
vec3 thrown(vec3 c) {
  float l = luma(c);
  return max(mix(vec3(l), c, 1.7), 0.) / (.16 + l * 1.5);
}

// what the lit pictures throw on a point
vec3 glow(vec3 p, vec3 n) {
  vec3 sum = vec3(0);
  for (int i = 0; i < uLights; i++) {
    vec3 to = uLit[i].xyz - p;
    float far2 = dot(to, to);
    vec2 uv = clamp(vec2(.5 - dot(to, uLitRight[i].xyz) * .16, .5 + to.y * .22), .15, .85);
    sum += thrown(textureLod(uPlates, vec3(uv, uLit[i].w), 6.).rgb) * uLitRight[i].w * max(dot(n, to) / sqrt(far2) * .85 + .15, 0.) * 13. / (far2 + 2.4);
  }
  if (p.z > END - 26.) {
    vec3 to = FILM - vec3(0, 0, 1.1) - p;
    float far2 = dot(to, to);
    vec2 uv = clamp(vec2(.5 - to.x * .14, .5 + to.y * .2), .1, .9);
    sum += thrown(textureLod(uFilm, uv, 6.).rgb) * max(dot(n, to) / sqrt(far2) * .85 + .15, 0.) * 34. / (far2 + 3.);
  }
  return sum;
}

// the torch that goes with the pointer, and what little light the hall has of its own
float torch(vec3 p, vec3 n, float far) {
  vec2 aim = (uLamp.xy / uRes * 2. - 1.) * vec2(1, -1) * uTan;
  vec3 to = uCam + vec3(aim, 1) * 3.4 - p;
  float far2 = dot(to, to);
  float ahead = max(dot(n, normalize(uCam - p)), 0.);
  return (.05 + .13 * ahead) * exp(-far / 22.)
    + uLamp.z * max(dot(n, to) / sqrt(far2), 0.) * 1.5 / (1. + far2 * .55);
}

// light off the stone met by a ray, with the coordinate its lines follow and one pixel of it.
// `soft` is the floor's view of it: blurred, and without the lines.
vec4 stone(vec3 ro, vec3 rd, vec3 dx, vec3 dy, bool soft, out vec2 cut, out vec3 p) {
  float side = rd.x < 0. ? -1. : 1.;
  float tWall = (side * HALF - ro.x) / (side * max(abs(rd.x), 1e-5));
  float t = tWall;
  bool vault = false;
  if (ro.y + rd.y * tWall > SPRING) {
    vec2 o = vec2(ro.x, ro.y - SPRING);
    float a = dot(rd.xy, rd.xy), b = dot(o, rd.xy), c = dot(o, o) - HALF * HALF;
    t = (-b + sqrt(max(b * b - a * c, 0.))) / a;
    vault = true;
  }
  float tEnd = (END - ro.z) / rd.z;
  bool end = tEnd < t;
  if (end) t = tEnd;
  p = ro + rd * t;

  vec3 n = end ? vec3(0, 0, -1) : vault ? vec3(-p.x, SPRING - p.y, 0) / HALF : vec3(-side, 0, 0);
  // how far the point slides when the ray moves over by one pixel
  vec3 px = t * (dx - rd * dot(dx, n) / dot(rd, n)), py = t * (dy - rd * dot(dy, n) / dot(rd, n));
  // along the surface: u runs with the picture, v up it
  vec3 tu, tv;
  vec2 uv, scale;
  if (end) {
    tu = vec3(1, 0, 0); tv = vec3(0, 1, 0); scale = vec2(8.4, -6.3);
    uv = vec2(p.x / 8.4 + .5, 1. - p.y / 6.3);
  } else if (vault) {
    tu = vec3(0, 0, 1); tv = vec3(-n.y, n.x, 0); scale = vec2(6.6, 6.6);
    uv = vec2(p.z, HALF * atan(p.x, p.y - SPRING)) / 6.6;
    tv = vec3(p.y - SPRING, -p.x, 0) / HALF;
  } else {
    tu = vec3(0, 0, 1); tv = vec3(0, 1, 0); scale = vec2(8.18, -4.6);
    uv = vec2(p.z / 8.18, 1. - p.y / 4.6);
  }
  vec2 gx = vec2(dot(px, tu), dot(px, tv)) / scale, gy = vec2(dot(py, tu), dot(py, tv)) / scale;
  vec4 chip;
  float deep = 0.;
  if (soft) {
    chip = end ? textureLod(uMouth, uv, 2.5) : vault ? textureLod(uVault, uv, 3.) : textureLod(uWall, uv, 3.);
  } else if (end) { chip = textureGrad(uMouth, uv, gx, gy); deep = textureLod(uMouth, uv, 5.).a; }
  else if (vault) { chip = textureGrad(uVault, uv, gx, gy); deep = textureLod(uVault, uv, 4.5).a; }
  else { chip = textureGrad(uWall, uv, gx, gy); deep = textureLod(uWall, uv, 4.5).a; }
  vec2 slope = (chip.gb - .5) / 1.5;
  vec3 relief = normalize(n - (slope.x * tu + slope.y * tv) * (end ? 18. : 13.));

  // the walls' lines run down the hall, the vault's go over it
  float ride = deep * (end ? .3 : .09);
  if (!end && vault) cut = vec2(p.z + ride, length(vec2(px.z, py.z)));
  else cut = vec2(p.y + ride, length(vec2(px.y, py.y)));

  float far = t * length(rd);
  vec3 light = BONE * torch(p, relief, far) * 2.1 + glow(p, relief) * 1.25;
  if (end) light *= smoothstep(8.4, 6.2, p.y);
  // the last column is the mouth: nothing there to light
  return vec4(light * chip.r * chip.r * 1.9, end && chip.a < .1 ? 1. : 0.);
}

// the nearest picture on a ray: its slot and where on it, in metres from its centre
int hangs(vec3 ro, vec3 rd, out vec2 q, out float t) {
  for (int i = 0; i < SLOTS; i++) {
    if (uState[i].x <= 0.) continue;
    vec3 n = cross(uRight[i], uUp[i]);
    t = dot(uCentre[i].xyz - ro, n) / dot(rd, n);
    if (t < .05) continue;
    vec3 p = ro + rd * t - uCentre[i].xyz;
    q = vec2(dot(p, uRight[i]), dot(p, uUp[i]));
    if (abs(q.x) < uState[i].x + .075 && abs(q.y) < TALL + .075) return i;
    if (q.y > 0. && abs(abs(q.x) - uState[i].x * .8) < .024) return i;
  }
  t = 1e5;
  return -1;
}

void main() {
  vec2 frag = vec2(gl_FragCoord.x, uRes.y - gl_FragCoord.y);
  vec2 view = frag / uRes;
  vec3 rd = vec3((view * 2. - 1.) * vec2(1, -1) * uTan, 1);
  vec3 dx = vec3(2. * uTan.x / uRes.x, 0, 0), dy = vec3(0, 2. * uTan.y / uRes.y, 0);

  vec2 q, cut;
  vec3 p, light = vec3(0), shown = vec3(0);
  float t, tone = 0.;
  bool floorHit = false;
  int slot = hangs(uCam, rd, q, t);
  float tFloor = rd.y < 0. ? -uCam.y / rd.y : 1e6;
  if (t > (END - uCam.z) || (t > tFloor)) slot = -1;

  if (slot >= 0) {
    vec4 state = uState[slot];
    vec3 at = vec3(q / (2. * TALL * vec2(1.77778, -1)) + .5, uCentre[slot].w);
    vec3 n = cross(uRight[slot], uUp[slot]);
    vec3 px = t * (dx - rd * dot(dx, n) / dot(rd, n)), py = t * (dy - rd * dot(dy, n) / dot(rd, n));
    float size = length(vec2(dot(px, uUp[slot]), dot(py, uUp[slot])));
    vec2 over = abs(q) - vec2(state.x, TALL);
    float out1 = max(over.x, over.y);
    float far = exp(-t / 30.);
    if (out1 < 0.) {
      vec2 g = 1. / (2. * TALL * vec2(1.77778, -1));
      vec3 c = textureGrad(uPlates, at, vec2(dot(px, uRight[slot]), dot(px, uUp[slot])) * g, vec2(dot(py, uRight[slot]), dot(py, uUp[slot])) * g).rgb;
      float l = luma(c), around = luma(textureLod(uPlates, at, 4.5).rgb);
      float plain = clamp(.05 + .72 * pow(l, .8) + .9 * (l - around), 0., .86) * state.w * (.35 + .65 * far);
      // the colour opens from the middle, and the lines widen until they close
      float front = length(q / vec2(1.77778, 1) / TALL) * .72 + hash(floor(frag / (2. * uDpr))) * .05;
      float open = smoothstep(0., .42, state.z * 1.6 - front);
      tone = mix(plain, 1.6, open * open);
      shown = mix(BONE, c * 1.04, smoothstep(0., .35, open));
      cut = vec2(q.y + around * .05, size);
    } else if (out1 < .076) {
      // a narrow moulding: a bright lip, a dark groove, a worn edge
      float lip = smoothstep(.0, .004, out1) * smoothstep(.022, .018, out1);
      float worn = smoothstep(.058, .062, out1);
      tone = max(lip * (.3 + 1.3 * far), worn * (.25 + .5 * far));
      vec3 near = thrown(textureLod(uPlates, vec3(clamp(at.xy, .04, .96), at.z), 5.).rgb);
      shown = mix(BONE, min(near * .8, 1.), .7 * state.z);
      cut = vec2(q.x - q.y, size);
    } else {
      // chain links, flat and edge on by turns
      float x = abs(q.x) - state.x * .8, link = fract(q.y * 5.5) - .5;
      float ring = length(vec2(x / .021, link / .36));
      tone = max(step(abs(ring - .8), .24), step(abs(x), .007) * step(.24, abs(link))) * 1.6 * far * smoothstep(7., 1., q.y);
      shown = BONE * .9;
      cut = vec2(q.y, size);
    }
  } else {
    vec4 found = stone(uCam, rd, dx, dy, false, cut, p);
    t = p.z - uCam.z;
    if (tFloor < t) {
      floorHit = true;
      t = tFloor;
      p = uCam + rd * t;
      vec3 n = vec3(0, 1, 0);
      float far = t * length(rd);
      vec2 tile = p.xz / 1.4 + vec2(.5, 0);
      vec2 edge = abs(fract(tile) - .5);
      float pale = mod(floor(tile.x) + floor(tile.y), 2.);
      float seam = smoothstep(.492, .5, max(edge.x, edge.y));
      vec3 own = (BONE * torch(p, n, far) * 2.6 + glow(p, n) * .9) * mix(.12, .62, pale) * (1. - seam);
      // the polish: the hall again, upside down and soft
      vec3 back = vec3(rd.x, -rd.y, rd.z);
      back.xz += (vec2(hash(floor(p.xz * 60.)), hash(floor(p.zx * 60.) + 9.)) - .5) * .012;
      vec2 q2, cut2;
      vec3 p2, seen;
      float t2;
      int slot2 = hangs(p, back, q2, t2);
      if (slot2 >= 0 && t2 < END - p.z) {
        vec4 state = uState[slot2];
        vec3 c = textureLod(uPlates, vec3(clamp(q2 / (2. * TALL * vec2(1.77778, -1)) + .5, 0., 1.), uCentre[slot2].w), 1.5 + min(t2, 6.) * .3).rgb;
        seen = mix(BONE * luma(c) * .5 * exp(-far / 22.), c * 1.15, state.z) * step(abs(q2.y), TALL + .07);
      } else {
        vec4 wall = stone(p, back, dx, dy, true, cut2, p2);
        seen = wall.rgb;
        if (wall.a > .5) {
          vec2 f = (p + back * ((FILM.z - p.z) / back.z) - FILM).xy / FILMHALF;
          seen = textureLod(uFilm, f * vec2(.5, -.5) + .5, 3.).rgb * step(abs(f.x), 1.) * step(abs(f.y), 1.);
        }
      }
      float graze = pow(1. - abs(rd.y) / length(rd), 3.);
      light = own + seen * mix(.3, .95, graze) * mix(1., .72, pale) * (1. - .6 * seam);
      cut = vec2(p.z, length(vec2(t * rd.z * dy.y / rd.y, 0)));
    } else light = found.rgb;

    float most = max(light.r, max(light.g, light.b));
    tone = 1. - exp(-1.55 * most);
    vec3 hue = light / max(most, 1e-4);
    shown = hue * mix(.8, 1.02, smoothstep(.1, .5, 1. - min(hue.r, min(hue.g, hue.b))));
    if (found.a > .5 && !floorHit) {
      vec3 f = uCam + rd * ((FILM.z - uCam.z) / rd.z) - FILM;
      f.xy /= FILMHALF;
      if (max(abs(f.x), abs(f.y)) < 1.) {
        shown = texture(uFilm, f.xy * vec2(.5, -.5) + .5).rgb;
        tone = 1.6;
      } else tone = 0.;
    }
  }

  // a loose scatter of specks hangs in the air and is lit like everything else
  vec3 dust = vec3(0);
  for (int i = 0; i < 5; i++) {
    float near = float(i + 1) * 1.3 - mod(uCam.z, 1.3);
    if (near > t || near < .25) continue;
    float sheet = floor(uCam.z / 1.3) + float(i);
    vec3 at = uCam + rd * near;
    vec2 g = at.xy * 1.15 + vec2(sheet * 1.7, sheet * .6);
    vec2 id = floor(g);
    vec2 to = fract(g) - .2 - .6 * vec2(hash(id + sheet), hash(id + sheet + 7.));
    float size = length(to) / (1.15 * near * dy.y) / uDpr;
    if (size < 1.6 && hash(id + sheet * 3.) > .35) {
      dust += smoothstep(1.6, .5, size) * min(BONE * .5 + glow(at, normalize(uCam - at)) * .8, vec3(1)) * smoothstep(.25, 1.1, near) * (slot < 0 ? 1. : 1. - .9 * uState[slot].z);
    }
  }

  float clear = uRes.x > uRes.y
    ? smoothstep(uShade.x - .2, uShade.x + .2, mix(view.x, 1. - view.x, uSide))
    : smoothstep(uShade.x + .09, uShade.x - .09, view.y);
  clear *= 1. - uShade.y * .8 * smoothstep(120., 50., frag.y / uDpr);
  // the hall is cut from where you stand toward its far end
  float front = min(t / 46., 1.) + hash(floor(frag / (3. * uDpr))) * .14;
  clear *= smoothstep(0., .18, uInk * 1.34 - front);

  color = vec4(shown * hatch(cut.x, cut.y, tone * clear) + dust * clear, 1);
}
