import { exhibits } from './exhibits.js';
import { asset, bitmap, texture, program, locations, resize, immersive, motion, clamp, smooth, mix } from './gl.js';

const hall = document.querySelector('#hall');
const stage = document.querySelector('.hall-stage');
const canvas = document.querySelector('#hall-canvas');
const intro = document.querySelector('#hall-intro');
const caption = document.querySelector('#hall-caption');
const finale = document.querySelector('#hall-finale');
const rail = document.querySelector('#hall-rail');
const controls = document.querySelector('#hall-controls');
const gallery = document.querySelector('#gallery-grid');
const dialog = document.querySelector('#exhibit-dialog');
const filmToggle = document.querySelector('#film-toggle');
const end = 9 + 5.2 * (exhibits.length - 1) + 8.8;
const count = exhibits.length + 1;
const plates = exhibits.map((item, i) => ({
  x: (i % 2 ? -1 : 1) * 2.1, y: 2.4, z: 9 + 5.2 * i,
  half: Math.min(16/9, item.w/item.h) * .98, swing: 0, lit: 0, shown: 0
}));
let active = 0, dialogTrigger;

function openExhibit(i, trigger) {
  const item = exhibits[i];
  if (!item) return;
  dialogTrigger = trigger;
  dialog.querySelector('#dialog-name').textContent = item.name;
  dialog.querySelector('#dialog-image').src = asset('showroom/'+item.src+'.webp');
  dialog.querySelector('#dialog-image').alt = item.name + ': ' + item.shows;
  dialog.querySelector('#dialog-description').textContent = item.shows;
  if (typeof dialog.showModal === 'function') dialog.showModal();
  else window.open(asset('showroom/'+item.src+'.webp'), '_blank', 'noopener');
}
dialog.querySelector('#close-exhibit').addEventListener('click', () => dialog.close());
dialog.addEventListener('click', event => { if (event.target === dialog) dialog.close(); });
dialog.addEventListener('close', () => dialogTrigger?.focus());
exhibits.forEach((item,i) => {
  const button = document.createElement('button');
  const img = document.createElement('img');
  const name = document.createElement('span');
  const desc = document.createElement('span');
  button.type = 'button';
  button.className = 'exhibit';
  img.src = asset('showroom/'+item.src+'.webp');
  img.alt = item.name + ': ' + item.shows;
  img.width = item.w;
  img.height = item.h;
  img.loading = 'lazy';
  img.decoding = 'async';
  name.textContent = item.name;
  name.className = 'exhibit-title';
  desc.textContent = item.shows;
  desc.className = 'exhibit-desc';
  button.append(img,name,desc);
  button.addEventListener('click', () => openExhibit(i,button));
  gallery.append(button);
});

function jump(i) {
  const index = clamp(i,0,count);
  const top = scrollY + hall.getBoundingClientRect().top;
  const distance = hall.offsetHeight - stage.clientHeight;
  window.scrollTo({ top: top + distance * index / count, behavior: motion.matches ? 'instant' : 'smooth' });
}
['Entrance', ...exhibits.map(item => item.name), 'Film'].forEach((name,i) => {
  const btn = document.createElement('button');
  btn.type = 'button';
  btn.textContent = i === 0 ? '◇' : i === count ? '▶' : String(i).padStart(2,'0');
  btn.title = name;
  btn.setAttribute('aria-label', name);
  btn.addEventListener('click', () => jump(i));
  rail.append(btn);
});
document.querySelector('#prev-plate').addEventListener('click', () => jump(active-1));
document.querySelector('#next-plate').addEventListener('click', () => jump(active+1));
document.addEventListener('keydown', event => {
  if (!hall.classList.contains('immersive') || dialog.open || event.target.closest('button,a,input,textarea,video')) return;
  const rect = hall.getBoundingClientRect();
  if (rect.top > 0 || rect.bottom < innerHeight) return;
  if (event.key === 'ArrowRight' || event.key === 'ArrowLeft') {
    event.preventDefault();
    jump(active + (event.key === 'ArrowRight' ? 1 : -1));
  }
});
document.querySelector('#open-plate').addEventListener('click', event => openExhibit(active-1, event.currentTarget));
function setActive(index) {
  active = index;
  stage.classList.toggle('caption-right', index > 0 && index < count && index % 2 === 0);
  intro.hidden = index !== 0;
  caption.hidden = index < 1 || index >= count;
  finale.hidden = index !== count;
  [...rail.children].forEach((button,i) => {
    if (i === index) button.setAttribute('aria-current','step');
    else button.removeAttribute('aria-current');
  });
  document.querySelector('#prev-plate').disabled = index === 0;
  document.querySelector('#next-plate').disabled = index === count;
  if (!caption.hidden) {
    const item = exhibits[index-1];
    document.querySelector('#plate-number').textContent = String(index).padStart(2,'0') + ' / ' + exhibits.length;
    document.querySelector('#plate-name').textContent = item.name;
    document.querySelector('#plate-description').textContent = item.shows;
  }
}

function geometry(plate, camZ) {
  const distance = plate.z-camZ;
  const angle = Math.sign(plate.x) * (.5*smooth((distance-5)/8.2)+.55*smooth((distance-3.4)/-3.4));
  const cos = Math.cos(angle), sin = Math.sin(angle), swing = plate.swing;
  const right = [cos,0,-sin], up = [-sin*Math.sin(swing),Math.cos(swing),-cos*Math.sin(swing)];
  const drop = 7.6-plate.y;
  const centre = [plate.x-up[0]*drop,7.6-up[1]*drop,plate.z-up[2]*drop];
  return {right,up,centre};
}
function cameraPoints(w,h) {
  const aspect = w/h, tanY = Math.max(.75/aspect,.367), tanX = tanY*aspect;
  const offset = clamp(4.2*tanX*.93-1.74,0,1.5);
  const points = [[-1.7,1.1,0], ...plates.map(p => [p.x-Math.sign(p.x)*offset,p.y-.1,p.z-4.2]),
    [0,3.1,end-Math.min(8.2,Math.max(3.35/tanY,3.2/tanX))]];
  return {points,tanX,tanY};
}

const film = document.createElement('video');
film.muted = true;
film.loop = true;
film.playsInline = true;
film.preload = 'none';
film.src = asset('showroom/tour.mp4');
let manualPause = false, autoplayBlocked = false, playPending = false;
film.addEventListener('play', () => { filmToggle.textContent = 'Pause film'; });
film.addEventListener('pause', () => { filmToggle.textContent = 'Play film'; });
filmToggle.textContent = 'Play film';
filmToggle.addEventListener('click', () => {
  if (film.paused) {
    manualPause = autoplayBlocked = false;
    film.play().catch(() => { autoplayBlocked = true; });
  } else {
    manualPause = true;
    film.pause();
  }
});

async function bakeStone(gl, bake, destination, unit, name, spanX, spanY) {
  const images = await Promise.all([bitmap('hyperion/'+name+'.webp'),bitmap('hyperion/'+name+'-height.webp')]);
  const u = locations(gl,bake);
  const inputs = images.map((image,i) => texture(gl,5+i,image,{mipmap:false,wrap:gl.MIRRORED_REPEAT}));
  gl.useProgram(bake);
  gl.uniform1i(u('uTone'),5);
  gl.uniform1i(u('uUp'),6);
  gl.uniform2f(u('uSize'),images[0].width,images[0].height);
  gl.uniform2f(u('uStep'),.035/spanX,.035/spanY);
  gl.activeTexture(gl.TEXTURE0 + unit);
  gl.bindTexture(gl.TEXTURE_2D,destination);
  gl.texImage2D(gl.TEXTURE_2D,0,gl.RGBA,images[0].width,images[0].height,0,gl.RGBA,gl.UNSIGNED_BYTE,null);
  const framebuffer = gl.createFramebuffer();
  gl.bindFramebuffer(gl.FRAMEBUFFER,framebuffer);
  gl.framebufferTexture2D(gl.FRAMEBUFFER,gl.COLOR_ATTACHMENT0,gl.TEXTURE_2D,destination,0);
  if (gl.checkFramebufferStatus(gl.FRAMEBUFFER) !== gl.FRAMEBUFFER_COMPLETE) throw new Error('Incomplete stone framebuffer');
  gl.viewport(0,0,images[0].width,images[0].height);
  gl.drawArrays(gl.TRIANGLES,0,3);
  gl.bindFramebuffer(gl.FRAMEBUFFER,null);
  gl.deleteFramebuffer(framebuffer);
  gl.generateMipmap(gl.TEXTURE_2D);
  inputs.forEach(tex => gl.deleteTexture(tex));
  images.forEach(image => image.close());
}

let frame = 0, failed = false, visible = true, running = false;
let pointer = {x:0,y:0,active:false};
document.addEventListener('pointermove', event => {
  pointer = { x:event.clientX,y:event.clientY,active:!event.target.closest('.quiet,.site-header') && visible };
}, {passive:true});
document.addEventListener('pointerout',event => { if (!event.relatedTarget) pointer.active = false; });
function fallback(error) {
  if (error) console.warn('Ryoku showroom is using the standard gallery:',error);
  failed = true;
  cancelAnimationFrame(frame);
  film.pause();
  hall.classList.remove('immersive');
  hall.style.height = '';
  stage.classList.remove('rendered','caption-right');
  rail.hidden = controls.hidden = caption.hidden = finale.hidden = true;
  intro.hidden = false;
  intro.querySelector('p:not(.eyebrow)').textContent = 'Explore the Hyperion collection below.';
}
async function init() {
  if (!immersive()) { fallback(); return; }
  const gl = canvas.getContext('webgl2',{alpha:false,antialias:false,powerPreference:'high-performance'});
  if (!gl || gl.getParameter(gl.MAX_ARRAY_TEXTURE_LAYERS) < exhibits.length) { fallback(); return; }
  canvas.addEventListener('webglcontextlost', event => { event.preventDefault(); fallback(); });
  motion.addEventListener('change', () => { if (motion.matches) fallback(); });
  try {
    const [p,bake] = await Promise.all([program(gl,'hall.frag.glsl'),program(gl,'bake.frag.glsl')]);
    const names = ['uWall','uVault','uMouth','uFilm'];
    const tex = names.map((_,i) => texture(gl,i,null,{wrap:gl.MIRRORED_REPEAT}));
    await bakeStone(gl,bake,tex[0],0,'hall-wall',8.18,-4.6);
    await bakeStone(gl,bake,tex[1],1,'hall-vault',6.6,6.6);
    await bakeStone(gl,bake,tex[2],2,'hall-mouth',8.4,-6.3);
    const poster = await bitmap('showroom/tour-poster.webp');
    gl.activeTexture(gl.TEXTURE0+3);
    gl.bindTexture(gl.TEXTURE_2D,tex[3]);
    gl.texImage2D(gl.TEXTURE_2D,0,gl.RGBA,gl.RGBA,gl.UNSIGNED_BYTE,poster);
    gl.generateMipmap(gl.TEXTURE_2D);
    poster.close();
    const width = 768, height = 432;
    gl.activeTexture(gl.TEXTURE0+4);
    const array = gl.createTexture();
    gl.bindTexture(gl.TEXTURE_2D_ARRAY,array);
    gl.texStorage3D(gl.TEXTURE_2D_ARRAY,Math.floor(Math.log2(width))+1,gl.RGBA8,width,height,exhibits.length);
    gl.texParameteri(gl.TEXTURE_2D_ARRAY,gl.TEXTURE_MIN_FILTER,gl.LINEAR_MIPMAP_LINEAR);
    gl.texParameteri(gl.TEXTURE_2D_ARRAY,gl.TEXTURE_MAG_FILTER,gl.LINEAR);
    gl.texParameteri(gl.TEXTURE_2D_ARRAY,gl.TEXTURE_WRAP_S,gl.CLAMP_TO_EDGE);
    gl.texParameteri(gl.TEXTURE_2D_ARRAY,gl.TEXTURE_WRAP_T,gl.CLAMP_TO_EDGE);
    const anisotropy = gl.getExtension('EXT_texture_filter_anisotropic');
    if (anisotropy) gl.texParameterf(gl.TEXTURE_2D_ARRAY,anisotropy.TEXTURE_MAX_ANISOTROPY_EXT,Math.min(4,gl.getParameter(anisotropy.MAX_TEXTURE_MAX_ANISOTROPY_EXT)));
    const loaded = exhibits.map(() => 0);
    const loading = new Set();
    let concurrent = 0;
    async function loadPlate(i) {
      if (!exhibits[i] || loading.has(i) || concurrent >= 3) return;
      loading.add(i);
      concurrent++;
      const item = exhibits[i], ratio = item.w/item.h;
      const w = Math.round(width*Math.min(1,ratio/(16/9))), h = Math.round(height*Math.min(1,(16/9)/ratio));
      try {
        const image = await bitmap('showroom/'+item.src+'.webp',{resizeWidth:w,resizeHeight:h,resizeQuality:'high'});
        if (failed) { image.close(); return; }
        gl.activeTexture(gl.TEXTURE0+4);
        gl.bindTexture(gl.TEXTURE_2D_ARRAY,array);
        gl.texSubImage3D(gl.TEXTURE_2D_ARRAY,0,(width-w)>>1,(height-h)>>1,i,w,h,1,gl.RGBA,gl.UNSIGNED_BYTE,image);
        gl.generateMipmap(gl.TEXTURE_2D_ARRAY);
        image.close();
        loaded[i] = .01;
      } catch (error) { console.warn('Exhibit could not be loaded:',item.src,error); }
      finally { concurrent--; }
    }
    await Promise.all([loadPlate(0),loadPlate(1),loadPlate(2)]);
    gl.useProgram(p);
    const u = locations(gl,p);
    [...names,'uPlates'].forEach((name,i) => gl.uniform1i(u(name),i));
    gl.uniform1f(u('uEnd'),end);
    if (failed || motion.matches) { fallback(); return; }
    hall.classList.add('immersive');
    intro.querySelector('p:not(.eyebrow)').textContent = 'Sixteen glimpses into Hyperion. Scroll to wander through the gallery.';
    hall.style.height = 'calc(100svh + '+count*74+'svh)';
    if (location.hash === '#gallery' || location.hash === '#tour') {
      requestAnimationFrame(() => {
        if (location.hash === '#gallery' || location.hash === '#tour') {
          document.querySelector(location.hash).scrollIntoView({behavior:'instant'});
        }
      });
    }
    rail.hidden = controls.hidden = false;
    setActive(0);
    let cam, last = performance.now(), filmTime = -1, resolution = 1500000, slow = 0, shadeSide = 0;
    const start = last;
    function draw(now) {
      if (failed || document.hidden || !visible) { running = false; film.pause(); return; }
      if (!immersive()) { fallback(); return; }
      running = true;
      const delta = now-last;
      const dt = Math.min(.12,delta/1000);
      last = now;
      if (delta > 45) slow++; else slow = Math.max(0,slow-1);
      if (slow > 25 && resolution > 520000) { resolution *= .75; slow = 0; }
      const {w,h,width:pixelW,height:pixelH,dpr} = resize(gl,canvas,resolution);
      const {points,tanX,tanY} = cameraPoints(w,h);
      const at = clamp(-hall.getBoundingClientRect().top / Math.max(1,hall.offsetHeight-h) * count,0,count);
      const whole = Math.min(count-1,Math.floor(at)), fraction = at-whole;
      const step = smooth(fraction);
      const wanted = points[whole].map((x,i) => mix(x,points[whole+1][i],step));
      if (!cam) cam = wanted;
      else cam = cam.map((x,i) => mix(x,wanted[i],1-Math.exp(-dt*8)));
      const index = clamp(Math.round(at),0,count);
      if (active !== index) setActive(index);
      const [cx,cy,cz] = cam;
      const first = Math.max(0,plates.findIndex(plate => plate.z > cz-6));
      const centre = [], right = [], up = [], states = [], lights = [];
      for (let i=0;i<9;i++) {
        const layer = first+i, plate = plates[layer];
        if (!plate) {
          centre.push(0,0,0,0); right.push(1,0,0); up.push(0,1,0); states.push(0,0,0,0);
          continue;
        }
        loadPlate(layer);
        if (loaded[layer]) loaded[layer] = Math.min(1,loaded[layer]+dt*3);
        const near = 1-smooth(Math.abs(plate.z-cz-4.2)/7);
        const projection = [(plate.x-cx)/Math.max(.1,plate.z-cz)/tanX*.5*w+w/2, h/2-(plate.y-cy)/Math.max(.1,plate.z-cz)/tanY*.5*h];
        const hover = pointer.active && Math.abs(pointer.x-projection[0])<w*.16 && Math.abs(pointer.y-projection[1])<h*.21 && plate.z>cz;
        plate.lit = mix(plate.lit,Math.max(near,hover?.8:0),1-Math.exp(-dt*5));
        plate.shown = mix(plate.shown,Math.max(near > .72 ? 1 : near*.45,hover?1:0),1-Math.exp(-dt*6));
        plate.swing = mix(plate.swing,Math.sin(now*.0015+layer)*.022*(near+.2),1-Math.exp(-dt*2));
        const g = geometry(plate,cz), power = plate.lit*loaded[layer];
        centre.push(...g.centre,layer); right.push(...g.right); up.push(...g.up);
        states.push(plate.half,power,plate.shown*loaded[layer],loaded[layer]);
        if (power>.01) lights.push({power,at:[...g.centre,layer],right:[...g.right,power]});
      }
      lights.sort((a,b)=>b.power-a.power);
      lights.splice(3);
      gl.uniform1i(u('uLights'),lights.length);
      if (lights.length) {
        gl.uniform4fv(u('uLit[0]'),lights.flatMap(v=>v.at));
        gl.uniform4fv(u('uLitRight[0]'),lights.flatMap(v=>v.right));
      }
      gl.uniform4fv(u('uCentre[0]'),centre);
      gl.uniform3fv(u('uRight[0]'),right);
      gl.uniform3fv(u('uUp[0]'),up);
      gl.uniform4fv(u('uState[0]'),states);
      gl.uniform2f(u('uRes'),pixelW,pixelH);
      gl.uniform2f(u('uTan'),tanX,tanY);
      gl.uniform3f(u('uCam'),cx,cy,cz);
      gl.uniform3f(u('uLamp'),pointer.x*dpr,pointer.y*dpr,pointer.active?.7:.15);
      shadeSide = mix(shadeSide,index > 0 && index < count && index % 2 === 0 ? 1 : 0,1-Math.exp(-dt*8));
      gl.uniform1f(u('uSide'),shadeSide);
      gl.uniform2f(u('uShade'),Math.min(.38,.1+260/w),.65);
      gl.uniform1f(u('uPitch'),Math.max(3.5,4*dpr));
      gl.uniform1f(u('uInk'),smooth((now-start)/1300));
      gl.uniform1f(u('uDpr'),dpr);
      if (index === count && !manualPause && !autoplayBlocked && film.paused && !playPending) {
        playPending = true;
        film.play().catch(() => { autoplayBlocked = true; filmToggle.textContent = 'Play film'; }).finally(() => { playPending = false; });
      } else if (index !== count && !film.paused) film.pause();
      if (film.readyState >= 2 && film.currentTime !== filmTime && end-cz<26) {
        filmTime = film.currentTime;
        gl.activeTexture(gl.TEXTURE0+3);
        gl.bindTexture(gl.TEXTURE_2D,tex[3]);
        gl.texImage2D(gl.TEXTURE_2D,0,gl.RGBA,gl.RGBA,gl.UNSIGNED_BYTE,film);
        gl.generateMipmap(gl.TEXTURE_2D);
      }
      gl.drawArrays(gl.TRIANGLES,0,3);
      stage.classList.add('rendered');
      frame = requestAnimationFrame(draw);
    }
    function resume() {
      if (!running && !failed && visible && !document.hidden) {
        running = true; last = performance.now(); frame = requestAnimationFrame(draw);
      }
    }
    new IntersectionObserver(([entry]) => {
      visible = entry.isIntersecting;
      if (!visible) film.pause();
      resume();
    }).observe(hall);
    document.addEventListener('visibilitychange',resume);
    resume();
  } catch (error) { fallback(error); }
}
init();
