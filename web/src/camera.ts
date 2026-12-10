import { store } from './store';
import type { Camera } from './types';
import { bounds } from './layout';

/**
 * The camera lives outside React while gestures run: every pointer move writes
 * straight to the DOM (one transform on the world layer), and React only hears
 * about it in a throttled way (for culling, image resolution and the zoom label).
 */
export const MIN_Z = 0.05;
export const MAX_Z = 8;

export const live: Camera = { x: 0, y: 0, z: 1 };
let worldEl: HTMLElement | null = null;
let rootEl: HTMLElement | null = null;
let syncTimer: number | undefined;
let lastSync = 0;
let animFrame = 0;

export function attach(root: HTMLElement, world: HTMLElement) {
  rootEl = root;
  worldEl = world;
  apply();
}

export const clampZ = (z: number) => Math.min(MAX_Z, Math.max(MIN_Z, z));

function apply() {
  if (!worldEl || !rootEl) return;
  worldEl.style.transform = `translate3d(${live.x}px, ${live.y}px, 0) scale(${live.z})`;
  // Dot grid follows the camera; fades out when zoomed far out.
  const step = 24 * live.z;
  const g = step < 8 ? step * 4 : step;
  rootEl.style.backgroundSize = `${g}px ${g}px`;
  rootEl.style.backgroundPosition = `${live.x}px ${live.y}px`;
  rootEl.style.setProperty('--iz', String(1 / live.z));
}

/** Set the camera. `sync` = 'now' | 'soon' (throttled during gestures). */
export function setCamera(c: Partial<Camera>, sync: 'now' | 'soon' = 'soon') {
  Object.assign(live, c);
  live.z = clampZ(live.z);
  apply();
  const push = () => {
    lastSync = performance.now();
    store.set({ camera: { ...live } });
  };
  clearTimeout(syncTimer);
  if (sync === 'now') push();
  else if (performance.now() - lastSync > 120) push();
  else syncTimer = window.setTimeout(push, 120);
}

/** Toggle the GPU-layer hint. Safari keeps a scaled layer blurry while
 *  `will-change` is set, so we only set it while the camera is moving. */
export function setMoving(moving: boolean) {
  if (worldEl) worldEl.style.willChange = moving ? 'transform' : 'auto';
}

export function viewport() {
  const r = rootEl?.getBoundingClientRect();
  return { w: r?.width ?? window.innerWidth, h: r?.height ?? window.innerHeight, left: r?.left ?? 0, top: r?.top ?? 0 };
}

export const screenToWorld = (sx: number, sy: number) => ({
  x: (sx - live.x) / live.z,
  y: (sy - live.y) / live.z,
});

export function zoomAt(sx: number, sy: number, z: number, sync: 'now' | 'soon' = 'soon') {
  const nz = clampZ(z);
  const w = screenToWorld(sx, sy);
  setCamera({ z: nz, x: sx - w.x * nz, y: sy - w.y * nz }, sync);
}

export function animateTo(target: Camera, ms = 320) {
  cancelAnimationFrame(animFrame);
  const from = { ...live };
  const t0 = performance.now();
  setMoving(true);
  const ease = (t: number) => 1 - Math.pow(1 - t, 3);
  const tick = () => {
    const t = Math.min(1, (performance.now() - t0) / ms);
    const k = ease(t);
    // Interpolate zoom in log space so it feels even.
    const z = Math.exp(Math.log(from.z) + (Math.log(target.z) - Math.log(from.z)) * k);
    // Keep the interpolation consistent: interpolate the world-center point.
    const vp = viewport();
    const fc = { x: (vp.w / 2 - from.x) / from.z, y: (vp.h / 2 - from.y) / from.z };
    const tc = { x: (vp.w / 2 - target.x) / target.z, y: (vp.h / 2 - target.y) / target.z };
    const cx = fc.x + (tc.x - fc.x) * k;
    const cy = fc.y + (tc.y - fc.y) * k;
    setCamera({ z, x: vp.w / 2 - cx * z, y: vp.h / 2 - cy * z }, t === 1 ? 'now' : 'soon');
    if (t < 1) animFrame = requestAnimationFrame(tick);
    else setMoving(false);
  };
  animFrame = requestAnimationFrame(tick);
}

export function cameraToFit(rect: { x: number; y: number; w: number; h: number }, maxZ = 1.5): Camera {
  const vp = viewport();
  // Leave room for the floating toolbars.
  const padX = 48;
  const padTop = 96;
  const padBottom = 120;
  const z = clampZ(
    Math.min((vp.w - padX * 2) / Math.max(rect.w, 1), (vp.h - padTop - padBottom) / Math.max(rect.h, 1), maxZ),
  );
  return {
    z,
    x: vp.w / 2 - (rect.x + rect.w / 2) * z,
    y: padTop + (vp.h - padTop - padBottom) / 2 - (rect.y + rect.h / 2) * z,
  };
}

export function inkBounds(ink: { pts: number[]; width: number }[]) {
  let x1 = Infinity, y1 = Infinity, x2 = -Infinity, y2 = -Infinity;
  for (const st of ink) {
    for (let i = 0; i + 1 < st.pts.length; i += 2) {
      x1 = Math.min(x1, st.pts[i] - st.width);
      y1 = Math.min(y1, st.pts[i + 1] - st.width);
      x2 = Math.max(x2, st.pts[i] + st.width);
      y2 = Math.max(y2, st.pts[i + 1] + st.width);
    }
  }
  return x1 === Infinity ? null : { x: x1, y: y1, w: x2 - x1, h: y2 - y1 };
}

export function fitAll(animate = true) {
  const s = store.get();
  const sel = s.selection.length ? s.selection : s.order;
  const rects: { x: number; y: number; w: number; h: number }[] = sel.map((id) => s.items[id]).filter(Boolean);
  const ib = s.selection.length ? null : inkBounds(s.ink);
  if (ib) rects.push(ib);
  const b = bounds(rects);
  if (!b) return;
  const c = cameraToFit(b);
  if (animate) animateTo(c);
  else setCamera(c, 'now');
}

export function zoomBy(factor: number) {
  const vp = viewport();
  const w = screenToWorld(vp.w / 2, vp.h / 2);
  const z = clampZ(live.z * factor);
  animateTo({ z, x: vp.w / 2 - w.x * z, y: vp.h / 2 - w.y * z }, 200);
}

/** World-space point at the centre of the screen. */
export function viewCenter() {
  const vp = viewport();
  return screenToWorld(vp.w / 2, vp.h / 2);
}
