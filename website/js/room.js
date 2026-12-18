import { bitmap, texture, program, locations, clamp, smooth, mix, immersive, resize, motion } from './gl.js';
import { hotspots } from './copernicus.js';

const room = document.querySelector('.room');
const stage = document.querySelector('.room-stage');
const canvas = document.querySelector('#room-canvas');
const lens = document.querySelector('#lens');
const lensLink = document.querySelector('#lens-link');
const nixLogo = lens.querySelector('.lens-nix-logo');

const grid = document.querySelector('#discovery-grid');
hotspots.forEach(({name, role, quote, note, object, url, logo}) => {
  const card = document.createElement('article');
  card.className = 'discovery-card';
  const h = document.createElement('h3'), subtitle = document.createElement('p');
  const line = document.createElement('blockquote'), p = document.createElement('p'), a = document.createElement('a');
  h.textContent = name;
  if (logo) {
    const img = document.createElement('img');
    img.src = new URL('../assets/branding/nixos-logomark.svg', import.meta.url).href;
    img.className = 'discovery-logo';
    img.alt = '';
    h.prepend(img);
    h.classList.add('discovery-brand');
  }
  subtitle.className = 'discovery-role';
  subtitle.textContent = role + ' · ' + object;
  line.textContent = '“' + quote + '”';
  p.textContent = note;
  a.textContent = 'Learn more ↗';
  a.href = url;
  card.append(h, subtitle, line, p, a);
  grid.append(card);
});

const pointer = { x: 0, y: 0, active: false };
let frame = 0, running = false, visible = true, failed = false;
const reduce = motion;
const textureNames = { uOil: 'copernicus', uDepth: 'copernicus-depth', uGate: 'gate' };

function updatePointer(event) {
  if (event.pointerType !== 'mouse' && event.pointerType !== 'pen') return;
  pointer.x = event.clientX;
  pointer.y = event.clientY;
  const rect = stage.getBoundingClientRect();
  pointer.active = visible && !event.target.closest('.quiet,.site-header,.nav,dialog') &&
    pointer.x >= rect.left && pointer.x <= rect.right && pointer.y >= rect.top && pointer.y <= rect.bottom;
}
document.addEventListener('pointermove', updatePointer, { passive: true });
document.addEventListener('pointerleave', () => { pointer.active = false; });
document.addEventListener('pointerout', event => { if (!event.relatedTarget) pointer.active = false; });

function camera(w, h, t) {
  const aspect = h / w * 16 / 9;
  const homeWidth = clamp(1.07 / aspect, .985, 1.4);
  const installWidth = clamp(1 / aspect, .98, 1.16);
  const nx = pointer.active ? (pointer.x / w - .5) * .062 : 0;
  const ny = pointer.active ? (pointer.y / h - .5) * .03 : 0;
  return {
    x: mix(0, -.03, t) + nx, y: mix(.034, .05, t) + ny, z: .40 * t,
    wide: mix(homeWidth, installWidth, t),
    panX: mix(.4965 - homeWidth / 2, .42 - installWidth / 2, t),
    panY: mix(Math.min(0, (1 - aspect * homeWidth) / 2) - .018, .42 * aspect * installWidth - .545, t)
  };
}
function project(u, v, near, c, w, h) {
  const depth = 1 / mix(.34, 1.05, near);
  const x = ((u - .5) * depth - c.x) / (depth - c.z);
  const y = ((v - .5) * depth - c.y) / (depth - c.z);
  return [(x - c.panX) / c.wide * w + w / 2, (y - c.panY) / (c.wide * h / w * 16 / 9) * h + h / 2];
}
function hitbox(hotspot, c, w, h) {
  const [a,b,d,e] = hotspot.box;
  const [x,y] = project(a,b,hotspot.near,c,w,h);
  const [x2,y2] = project(d,e,hotspot.near,c,w,h);
  return [x,y,x2,y2];
}
function findHotspot(c,w,h) {
  return hotspots.map(item => ({ item, rect: hitbox(item,c,w,h) })).filter(({rect:[x,y,x2,y2]}) =>
    pointer.x >= x-12 && pointer.x <= x2+12 && pointer.y >= y-12 && pointer.y <= y2+12
  ).sort((a,b) => (a.rect[2]-a.rect[0])*(a.rect[3]-a.rect[1]) - (b.rect[2]-b.rect[0])*(b.rect[3]-b.rect[1]))[0];
}

let box = [0,0,0,0], reveal = 0, lastHotspot = null;
function drawLens(c, w, h, dpr, gl, u, dt) {
  const ahead = .55 - c.z;
  const sx = (pointer.x / w - .5) * c.wide + c.panX;
  const sy = (pointer.y / h - .5) * c.wide * h / w * 16 / 9 + c.panY;
  const gx = .5 + (c.x + sx * ahead) / .87;
  const gy = .488 + (c.y + sy * ahead) / .87;
  const throughGate = ahead <= .02 || (gx > .18 && gx < .82 && gy > .20);
  const canReveal = pointer.active && throughGate && !reduce.matches && stage.getBoundingClientRect().top >= -1;
  const target = canReveal ? findHotspot(c,w,h) : null;
  const desired = target ? target.rect.map((value,i) => clamp(value, 8, i%2 ? h-8 : w-8))
    : [pointer.x-22,pointer.y-22,pointer.x+22,pointer.y+22];
  const blend = 1 - Math.exp(-dt * 18);
  if (canReveal && reveal < .02) box = desired.slice();
  box = box.map((value,i) => mix(value, desired[i], blend));
  reveal = mix(reveal, canReveal ? 1 : 0, blend);
  gl.uniform4f(u('uLens'), ...box.map(value => value*dpr));
  gl.uniform1f(u('uOilOn'), reveal);
  lens.hidden = reveal < .04;
  lens.classList.toggle('lens-edge',box[0] > w-240);
  lens.style.left = box[0] + 'px';
  lens.style.top = box[1] + 'px';
  lens.style.width = Math.max(1,box[2]-box[0]) + 'px';
  lens.style.height = Math.max(1,box[3]-box[1]) + 'px';
  const label = lens.querySelector('.lens-label');
  const note = lens.querySelector('.lens-note');
  const item = target?.item;
  if (item !== lastHotspot) {
    nixLogo.hidden = !item?.logo;
    lens.querySelector('.lens-name').textContent = item?.name ?? 'Explore';
    lens.querySelector('.lens-role').textContent = item?.role ?? '';
    lens.querySelector('.lens-role').hidden = !item;
    lens.querySelector('.lens-quote').textContent = item ? '“' + item.quote + '”' : '';
    lens.querySelector('.lens-context').textContent = item?.note ?? '';
    if (item) {
      lensLink.href = item.url;
      lensLink.setAttribute('aria-label', item.name + ', ' + item.role);
    }
    lastHotspot = item;
  }
  label.style.top = box[1] < 125 ? (box[3] - box[1]) + 'px' : '0';
  label.style.transform = box[1] < 125 ? 'none' : 'translateY(-100%)';
  const coordinates = lens.querySelector('.lens-coordinates');
  coordinates.textContent = item ? 'Open ↗' :
    Math.round(pointer.x / w * 2880) + ' · ' + Math.round(pointer.y / h * 1620);
  coordinates.hidden = false;
  note.hidden = !item;
  if (item) {
    const noteWidth = Math.min(270,w*.3);
    note.style.width = noteWidth + 'px';
    const noteHeight = note.offsetHeight;
    const right = box[2]+12, left = box[0]-noteWidth-12;
    let noteX, noteY;
    if (right+noteWidth <= w-12) {
      noteX = right;
      noteY = clamp(box[1]+20,82,Math.max(82,h-noteHeight-16));
    } else if (left >= 12) {
      noteX = left;
      noteY = clamp(box[1]+20,82,Math.max(82,h-noteHeight-16));
    } else {
      noteX = clamp(box[0],12,w-noteWidth-12);
      noteY = box[3]+noteHeight+52 < h ? box[3]+45 :
        Math.max(82,box[1]-noteHeight-48);
    }
    note.style.left = (noteX-box[0])+'px';
    note.style.top = (noteY-box[1])+'px';
  }
  lensLink.hidden = !item || !canReveal;
  if (item && canReveal) {
    lensLink.style.cssText = 'left:'+box[0]+'px;top:'+box[1]+'px;width:'+Math.max(1,box[2]-box[0])+'px;height:'+Math.max(1,box[3]-box[1])+'px';
  }
}

async function init() {
  if (!immersive()) return;
  const gl = canvas.getContext('webgl2', { alpha: false, antialias: false, powerPreference: 'high-performance' });
  if (!gl) return;
  canvas.addEventListener('webglcontextlost', event => {
    event.preventDefault();
    failed = true;
    stage.classList.remove('rendered');
    lens.hidden = lensLink.hidden = true;
    cancelAnimationFrame(frame);
  });
  try {
    const entries = Object.entries(textureNames);
    const [p, images] = await Promise.all([
      program(gl,'room.frag.glsl'),
      Promise.all(entries.map(([,name]) => bitmap('hyperion/'+name+'.webp')))
    ]);
    gl.useProgram(p);
    const u = locations(gl,p);
    entries.forEach(([uniform],i) => {
      texture(gl,i,images[i],{mipmap:uniform !== 'uDepth'});
      gl.uniform1i(u(uniform),i);
      images[i].close();
    });
    const began = performance.now();
    let last = began, pose, resolution = 1800000, slow = 0;
    const draw = now => {
      if (failed || document.hidden || !visible || reduce.matches) { running = false; return; }
      running = true;
      const delta = now-last;
      const dt = Math.min(.1, delta/1000);
      last = now;
      if (delta > 45) slow++; else slow = Math.max(0,slow-1);
      if (slow > 25 && resolution > 520000) { resolution *= .8; slow = 0; }
      if (!immersive()) { stage.classList.remove('rendered'); lens.hidden = lensLink.hidden = true; running = false; return; }
      const {w,h,width,height,dpr} = resize(gl,canvas,resolution);
      const t = smooth(clamp(-room.getBoundingClientRect().top / Math.max(1,h)));
      const wanted = camera(w,h,t);
      if (!pose) pose = wanted;
      else Object.keys(wanted).forEach(key => { pose[key] = mix(pose[key],wanted[key],1-Math.exp(-dt*9)); });
      gl.uniform2f(u('uRes'),width,height);
      gl.uniform2f(u('uPan'),pose.panX,pose.panY);
      gl.uniform3f(u('uAt'),pose.x,pose.y,pose.z);
      gl.uniform1f(u('uWide'),pose.wide);
      gl.uniform1f(u('uPitch'),Math.max(5.4,3.7*2880/(w>h?w:w/.6)));
      gl.uniform1f(u('uInk'),smooth((now-began)/1300));
      gl.uniform2f(u('uShade'),Math.min(.49, .12+330/w),.8);
      gl.uniform3f(u('uLamp'),pointer.x*dpr,pointer.y*dpr,pointer.active ? .7 : .1);
      gl.uniform1f(u('uTime'),(now-began)/1000);
      gl.uniform1f(u('uDpr'),dpr);
      drawLens(pose,w,h,dpr,gl,u,dt);
      gl.drawArrays(gl.TRIANGLES,0,3);
      stage.classList.add('rendered');
      frame = requestAnimationFrame(draw);
    };
    const resume = () => {
      if (!running && visible && !document.hidden && !failed && !reduce.matches && immersive()) {
        last = performance.now();
        running = true;
        frame = requestAnimationFrame(draw);
      }
    };
    new IntersectionObserver(([entry]) => {
      visible = entry.isIntersecting;
      if (!visible) {
        pointer.active = false;
        lens.hidden = lensLink.hidden = true;
      }
      resume();
    }).observe(room);
    document.addEventListener('visibilitychange',resume);
    window.addEventListener('resize',resume,{passive:true});
    reduce.addEventListener('change', () => {
      if (reduce.matches) {
        stage.classList.remove('rendered');
        lens.hidden = lensLink.hidden = true;
      } else resume();
    });
    resume();
  } catch (error) {
    console.warn('Ryoku engraving is using the static artwork:', error);
    stage.classList.remove('rendered');
  }
}
init();
