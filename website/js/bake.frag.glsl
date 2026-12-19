#version 300 es
precision highp float;
uniform sampler2D uTone, uUp;
uniform vec2 uSize, uStep;
out vec4 color;
void main() {
  vec2 uv = gl_FragCoord.xy / uSize;
  float h = texture(uUp, uv).r;
  vec2 slope = vec2(texture(uUp, uv + vec2(uStep.x, 0)).r, texture(uUp, uv + vec2(0, uStep.y)).r) - h;
  color = vec4(texture(uTone, uv).r, clamp(slope * 1.5 + .5, 0., 1.), h);
}
