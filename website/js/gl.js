export const asset = path => new URL('../assets/' + path, import.meta.url).href;
export const shader = async name => {
  const response = await fetch(new URL(name, import.meta.url));
  if (!response.ok) throw new Error('Shader not found: ' + name);
  return response.text();
};
export async function program(gl, fragment) {
  const sources = await Promise.all([shader('scene.vert.glsl'), shader(fragment)]);
  const result = gl.createProgram();
  const shaders = [gl.VERTEX_SHADER, gl.FRAGMENT_SHADER].map((type, i) => {
    const stage = gl.createShader(type);
    gl.shaderSource(stage, sources[i]);
    gl.compileShader(stage);
    gl.attachShader(result, stage);
    return stage;
  });
  gl.linkProgram(result);
  const parallel = gl.getExtension('KHR_parallel_shader_compile');
  while (parallel && !gl.isContextLost() && !gl.getProgramParameter(result, parallel.COMPLETION_STATUS_KHR)) {
    await new Promise(resolve => setTimeout(resolve, 16));
  }
  if (!gl.getProgramParameter(result, gl.LINK_STATUS)) {
    throw new Error(shaders.map(stage => gl.getShaderInfoLog(stage)).join('\n') || 'WebGL link failed');
  }
  shaders.forEach(stage => gl.deleteShader(stage));
  return result;
}
export async function bitmap(path, options = {}) {
  const response = await fetch(asset(path));
  if (!response.ok) throw new Error('Image not found: ' + path);
  return createImageBitmap(await response.blob(), { premultiplyAlpha: 'none', colorSpaceConversion: 'none', ...options });
}
export function texture(gl, unit, image, { mipmap = true, wrap = gl.CLAMP_TO_EDGE } = {}) {
  gl.activeTexture(gl.TEXTURE0 + unit);
  const tex = gl.createTexture();
  gl.bindTexture(gl.TEXTURE_2D, tex);
  if (image) gl.texImage2D(gl.TEXTURE_2D, 0, gl.RGBA, gl.RGBA, gl.UNSIGNED_BYTE, image);
  else gl.texImage2D(gl.TEXTURE_2D, 0, gl.RGBA, 1, 1, 0, gl.RGBA, gl.UNSIGNED_BYTE, new Uint8Array([0, 0, 0, 255]));
  gl.texParameteri(gl.TEXTURE_2D, gl.TEXTURE_MIN_FILTER, mipmap ? gl.LINEAR_MIPMAP_LINEAR : gl.LINEAR);
  gl.texParameteri(gl.TEXTURE_2D, gl.TEXTURE_MAG_FILTER, gl.LINEAR);
  gl.texParameteri(gl.TEXTURE_2D, gl.TEXTURE_WRAP_S, wrap);
  gl.texParameteri(gl.TEXTURE_2D, gl.TEXTURE_WRAP_T, wrap);
  if (mipmap) gl.generateMipmap(gl.TEXTURE_2D);
  return tex;
}
export function locations(gl, p) {
  const cache = new Map();
  return name => {
    if (!cache.has(name)) cache.set(name, gl.getUniformLocation(p, name));
    return cache.get(name);
  };
}
export const clamp = (x, min = 0, max = 1) => Math.max(min, Math.min(max, x));
export const smooth = x => { const y = clamp(x); return y * y * (3 - 2 * y); };
export const mix = (a, b, t) => a + (b - a) * t;
export const motion = matchMedia('(prefers-reduced-motion: reduce)');
export const immersive = () => !motion.matches && matchMedia('(min-width: 701px) and (min-height: 420px) and (pointer: fine)').matches;
export function resize(gl, canvas, cap = 1800000) {
  const w = canvas.clientWidth, h = canvas.clientHeight;
  const dpr = Math.min(devicePixelRatio, 2, Math.sqrt(cap / Math.max(1, w * h)));
  const width = Math.max(1, Math.round(w * dpr)), height = Math.max(1, Math.round(h * dpr));
  if (canvas.width !== width || canvas.height !== height) {
    canvas.width = width;
    canvas.height = height;
  }
  gl.viewport(0, 0, width, height);
  return { w, h, width, height, dpr };
}
