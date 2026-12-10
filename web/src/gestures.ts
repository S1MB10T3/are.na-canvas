import { flushSync } from 'react-dom';
import { checkpoint, redo, store, undo, updateItems, addItems } from './store';
import { live, screenToWorld, setCamera, setMoving, viewport, zoomAt } from './camera';
import { blockSize } from './layout';
import type { Item } from './types';

/**
 * Pointer state machine for the canvas, built for iPad:
 *
 *   1 finger on an item ............ drag (moves the whole selection)
 *   1 finger on empty canvas ....... pan        (Select tool: marquee)
 *   long-press item ................ context menu
 *   long-press empty canvas ........ marquee select
 *   Apple Pencil on empty canvas ... marquee select (fingers ignored while the pencil is down)
 *   2 fingers ...................... pinch zoom + pan
 *   2-finger tap / 3-finger tap .... undo / redo
 *   double-tap ..................... edit note / open block details
 *   trackpad / mouse wheel ......... pan, pinch or ⌘-scroll zooms
 */

interface Ptr {
  id: number;
  type: string;
  x: number;
  y: number;
  sx: number;
  sy: number;
}

type Gesture =
  | { kind: 'none' }
  | { kind: 'ignore' } // wait for every pointer to lift
  | { kind: 'pan'; pid: number; cam: { x: number; y: number }; moved: boolean; lp: number; tapItem?: string }
  | {
      kind: 'drag';
      pid: number;
      itemId: string;
      start: { x: number; y: number };
      origins: Record<string, { x: number; y: number }>;
      moved: boolean;
      wasSelected: boolean;
      lp: number;
    }
  | {
      kind: 'resize';
      pid: number;
      id: string;
      start: { x: number; y: number };
      orig: Item;
      lockAspect: boolean;
      moved: boolean;
    }
  | { kind: 'marquee'; pid: number; start: { x: number; y: number }; base: string[] }
  | {
      kind: 'pinch';
      a: number;
      b: number;
      dist: number;
      mid: { x: number; y: number };
      cam: { x: number; y: number; z: number };
      t0: number;
      maxMove: number;
      fingers: number;
    };

const LONG_PRESS_MS = 480;
const DOUBLE_TAP_MS = 320;
const slop = (type: string) => (type === 'pen' || type === 'mouse' ? 3 : 8);

const ptrs = new Map<number, Ptr>();
let g: Gesture = { kind: 'none' };
let penActive = false;
let lastTap = { t: 0, id: '' as string, x: 0, y: 0 };
let rootEl: HTMLElement;
let edgeRaf = 0;

const local = (e: { clientX: number; clientY: number }) => {
  const vp = viewport();
  return { x: e.clientX - vp.left, y: e.clientY - vp.top };
};

/* ---------------- public helpers ---------------- */

export function startEditing(id: string) {
  flushSync(() => store.set({ editingId: id, selection: [id], menu: null }));
  // Focus synchronously inside the user gesture, otherwise iPadOS won't raise the keyboard.
  const ta = document.querySelector<HTMLTextAreaElement>(`[data-item="${id}"] textarea`);
  if (ta) {
    ta.focus();
    const n = ta.value.length;
    ta.setSelectionRange(n, n);
  }
}

export function stopEditing() {
  const s = store.get();
  if (!s.editingId) return;
  (document.activeElement as HTMLElement | null)?.blur?.();
  store.set({ editingId: null });
}

/** Drag a block out of the tray onto the canvas. Called from the tray's pointer handlers. */
export function startExternalDrag(blockId: number, e: PointerEvent | React.PointerEvent) {
  const s = store.get();
  const b = s.blocks[blockId];
  if (!b) return;
  const p = local(e);
  const w = screenToWorld(p.x, p.y);
  const size = blockSize(b);
  const id = `b${blockId}`;
  checkpoint();
  addItems([{ id, kind: 'block', blockId, x: w.x - size.w / 2, y: w.y - size.h / 2, ...size }]);
  ptrs.clear();
  ptrs.set(e.pointerId, { id: e.pointerId, type: e.pointerType, x: p.x, y: p.y, sx: p.x, sy: p.y });
  try {
    rootEl.setPointerCapture(e.pointerId);
  } catch {
    /* pointer may already be captured by the tray */
  }
  const it = store.get().items[id];
  g = {
    kind: 'drag',
    pid: e.pointerId,
    itemId: id,
    start: w,
    origins: { [id]: { x: it.x, y: it.y } },
    moved: true,
    wasSelected: true,
    lp: 0,
  };
  startEdgeLoop();
}

/* ---------------- gesture starts ---------------- */

function startSingle(e: PointerEvent, p: Ptr) {
  const s = store.get();
  const target = e.target as HTMLElement;
  if (s.menu) store.set({ menu: null });

  const handle = target.closest<HTMLElement>('[data-handle]');
  const itemEl = target.closest<HTMLElement>('[data-item]');

  if (s.readOnly) {
    // Viewing a shared board: everything pans; double-tap a block for details.
    g = { kind: 'pan', pid: p.id, cam: { x: live.x, y: live.y }, moved: false, lp: 0, tapItem: itemEl?.dataset.item };
    setMoving(true);
    return;
  }

  if (handle && itemEl) {
    const id = itemEl.dataset.item!;
    const it = s.items[id];
    g = {
      kind: 'resize',
      pid: p.id,
      id,
      start: screenToWorld(p.x, p.y),
      orig: it,
      lockAspect: it.kind === 'block',
      moved: false,
    };
    return;
  }

  if (itemEl) {
    const id = itemEl.dataset.item!;
    let selection = s.selection;
    const wasSelected = selection.includes(id);
    if (e.shiftKey || e.metaKey) {
      selection = wasSelected ? selection.filter((x) => x !== id) : [...selection, id];
    } else if (!wasSelected) {
      selection = [id];
    }
    if (s.editingId && s.editingId !== id) stopEditing();
    store.set({ selection });
    const origins: Record<string, { x: number; y: number }> = {};
    for (const sid of selection) {
      const it = s.items[sid];
      if (it) origins[sid] = { x: it.x, y: it.y };
    }
    const lp = window.setTimeout(() => {
      if (g.kind === 'drag' && !g.moved) {
        navigator.vibrate?.(10);
        store.set({ menu: { id, x: p.x, y: p.y }, selection: selection.includes(id) ? selection : [id] });
        g = { kind: 'ignore' };
      }
    }, LONG_PRESS_MS);
    g = {
      kind: 'drag',
      pid: p.id,
      itemId: id,
      start: screenToWorld(p.x, p.y),
      origins,
      moved: false,
      wasSelected,
      lp,
    };
    return;
  }

  // Empty canvas
  if (s.editingId) stopEditing();
  const marquee = p.type === 'pen' || s.tool === 'select' || (p.type === 'mouse' && e.shiftKey);
  const middleMouse = p.type === 'mouse' && e.button === 1;
  if (marquee && !middleMouse) {
    startMarquee(p, e.shiftKey ? s.selection : []);
    return;
  }
  const lp = window.setTimeout(() => {
    if (g.kind === 'pan' && !g.moved) {
      navigator.vibrate?.(10);
      startMarquee(p, []);
      updateMarquee(p);
    }
  }, LONG_PRESS_MS);
  g = { kind: 'pan', pid: p.id, cam: { x: live.x, y: live.y }, moved: false, lp };
  setMoving(true);
}

function startMarquee(p: Ptr, base: string[]) {
  g = { kind: 'marquee', pid: p.id, start: screenToWorld(p.sx, p.sy), base };
  store.set({ selection: base, marquee: { x: p.sx, y: p.sy, w: 0, h: 0 } });
}

function startPinch() {
  const [a, b] = [...ptrs.values()];
  endSingle(false);
  g = {
    kind: 'pinch',
    a: a.id,
    b: b.id,
    dist: Math.hypot(a.x - b.x, a.y - b.y) || 1,
    mid: { x: (a.x + b.x) / 2, y: (a.y + b.y) / 2 },
    cam: { ...live },
    t0: performance.now(),
    maxMove: 0,
    fingers: 2,
  };
  setMoving(true);
}

/* ---------------- updates ---------------- */

function updateMarquee(p: Ptr) {
  if (g.kind !== 'marquee') return;
  const a = g.start;
  const b = screenToWorld(p.x, p.y);
  const r = { x: Math.min(a.x, b.x), y: Math.min(a.y, b.y), w: Math.abs(a.x - b.x), h: Math.abs(a.y - b.y) };
  const s = store.get();
  const hit = s.order.filter((id) => {
    const it = s.items[id];
    return it.x < r.x + r.w && it.x + it.w > r.x && it.y < r.y + r.h && it.y + it.h > r.y;
  });
  const sel = [...new Set([...g.base, ...hit])];
  store.set({
    selection: sel.length === s.selection.length && sel.every((x, i) => x === s.selection[i]) ? s.selection : sel,
    marquee: {
      x: r.x * live.z + live.x,
      y: r.y * live.z + live.y,
      w: r.w * live.z,
      h: r.h * live.z,
    },
  });
}

function applyDrag(p: Ptr) {
  if (g.kind !== 'drag') return;
  const w = screenToWorld(p.x, p.y);
  const dx = w.x - g.start.x;
  const dy = w.y - g.start.y;
  const patch: Record<string, Partial<Item>> = {};
  for (const id in g.origins) patch[id] = { x: Math.round(g.origins[id].x + dx), y: Math.round(g.origins[id].y + dy) };
  updateItems(patch);
}

function applyResize(p: Ptr) {
  if (g.kind !== 'resize') return;
  const w = screenToWorld(p.x, p.y);
  const o = g.orig;
  const min = 40;
  let nw = Math.max(min, o.w + (w.x - g.start.x));
  let nh = Math.max(min, o.h + (w.y - g.start.y));
  if (g.lockAspect) {
    const ratio = o.h / o.w;
    // Follow whichever axis the finger moved further along.
    const k = Math.max(nw / o.w, nh / o.h);
    nw = Math.max(min, o.w * k);
    nh = nw * ratio;
  }
  updateItems({ [g.id]: { w: Math.round(nw), h: Math.round(nh) } });
}

/** While dragging near a screen edge, slide the camera so you can drag far. */
function startEdgeLoop() {
  cancelAnimationFrame(edgeRaf);
  const tick = () => {
    if (g.kind !== 'drag' || !g.moved) return;
    const p = ptrs.get(g.pid);
    if (!p) return;
    const vp = viewport();
    const edge = 56;
    const speed = 14;
    let vx = 0;
    let vy = 0;
    if (p.x < edge) vx = speed * (1 - p.x / edge);
    else if (p.x > vp.w - edge) vx = -speed * (1 - (vp.w - p.x) / edge);
    if (p.y < edge) vy = speed * (1 - p.y / edge);
    else if (p.y > vp.h - edge) vy = -speed * (1 - (vp.h - p.y) / edge);
    if (vx || vy) {
      setCamera({ x: live.x + vx, y: live.y + vy });
      applyDrag(p);
    }
    edgeRaf = requestAnimationFrame(tick);
  };
  edgeRaf = requestAnimationFrame(tick);
}

/* ---------------- ends ---------------- */

/** Finish whatever single-pointer gesture is running. `asTap` = it ended as a tap. */
function endSingle(asTap: boolean, e?: PointerEvent) {
  const s = store.get();
  switch (g.kind) {
    case 'pan':
      clearTimeout(g.lp);
      setMoving(false);
      setCamera({}, 'now');
      if (asTap && !g.moved && s.readOnly) {
        const now = performance.now();
        const id = g.tapItem ?? '';
        const it = id ? s.items[id] : undefined;
        if (it?.kind === 'block' && lastTap.id === id && now - lastTap.t < DOUBLE_TAP_MS) {
          store.set({ detailId: id });
          lastTap = { t: 0, id: '', x: 0, y: 0 };
        } else lastTap = { t: now, id, x: 0, y: 0 };
      } else if (asTap && !g.moved) store.set({ selection: [], menu: null });
      break;
    case 'drag': {
      clearTimeout(g.lp);
      cancelAnimationFrame(edgeRaf);
      if (asTap && !g.moved) {
        const id = g.itemId;
        const now = performance.now();
        const p = e ? local(e) : { x: 0, y: 0 };
        const isDouble =
          lastTap.id === id && now - lastTap.t < DOUBLE_TAP_MS && Math.hypot(p.x - lastTap.x, p.y - lastTap.y) < 30;
        lastTap = { t: isDouble ? 0 : now, id, x: p.x, y: p.y };
        const it = s.items[id];
        if (isDouble && it) {
          if (it.kind === 'note') startEditing(id);
          else store.set({ detailId: id, selection: [id] });
        } else if (g.wasSelected && !(e?.shiftKey || e?.metaKey) && s.selection.length > 1) {
          store.set({ selection: [id] });
        } else if (g.wasSelected && it?.kind === 'note' && s.selection.length === 1 && !isDouble) {
          // A second tap on an already-selected sticky starts typing, like FigJam.
          startEditing(id);
        }
      }
      break;
    }
    case 'marquee':
      store.set({ marquee: null });
      break;
  }
  if (g.kind !== 'pinch') g = { kind: 'none' };
}

/* ---------------- DOM wiring ---------------- */

function onDown(e: PointerEvent) {
  const s = store.get();
  // Let taps inside the sticky being edited behave like a normal text field.
  if (s.editingId && (e.target as HTMLElement).closest('textarea')) return;
  if (e.pointerType === 'touch' && penActive) return; // palm rejection
  if (e.pointerType === 'mouse' && e.button !== 0 && e.button !== 1) return;
  e.preventDefault();

  const p0 = local(e);
  const p: Ptr = { id: e.pointerId, type: e.pointerType, x: p0.x, y: p0.y, sx: p0.x, sy: p0.y };
  if (e.pointerType === 'pen') {
    // Pencil takes over: drop any finger gestures in progress.
    if (ptrs.size) {
      endSingle(false);
      ptrs.clear();
    }
    penActive = true;
  }
  ptrs.set(e.pointerId, p);
  try {
    rootEl.setPointerCapture(e.pointerId);
  } catch {
    /* ignore */
  }

  if (g.kind === 'ignore') return;
  if (ptrs.size === 1) startSingle(e, p);
  else if (ptrs.size === 2 && e.pointerType === 'touch') {
    if (g.kind === 'drag' && g.moved) {
      // Already dragging something: the second finger zooms the camera,
      // the item stays where it was dropped.
    }
    startPinch();
  } else if (ptrs.size === 3 && g.kind === 'pinch') g.fingers = 3;
}

function onMove(e: PointerEvent) {
  const p = ptrs.get(e.pointerId);
  if (!p) return;
  const q = local(e);
  p.x = q.x;
  p.y = q.y;

  switch (g.kind) {
    case 'pan': {
      if (!g.moved && Math.hypot(p.x - p.sx, p.y - p.sy) < slop(p.type)) return;
      if (!g.moved) clearTimeout(g.lp);
      g.moved = true;
      setCamera({ x: g.cam.x + (p.x - p.sx), y: g.cam.y + (p.y - p.sy) });
      break;
    }
    case 'drag': {
      if (!g.moved) {
        if (Math.hypot(p.x - p.sx, p.y - p.sy) < slop(p.type)) return;
        clearTimeout(g.lp);
        g.moved = true;
        checkpoint();
        startEdgeLoop();
      }
      applyDrag(p);
      break;
    }
    case 'resize':
      if (!g.moved) {
        g.moved = true;
        checkpoint();
      }
      applyResize(p);
      break;
    case 'marquee':
      updateMarquee(p);
      break;
    case 'pinch': {
      const a = ptrs.get(g.a);
      const b = ptrs.get(g.b);
      if (!a || !b) return;
      for (const pt of ptrs.values()) g.maxMove = Math.max(g.maxMove, Math.hypot(pt.x - pt.sx, pt.y - pt.sy));
      const dist = Math.hypot(a.x - b.x, a.y - b.y) || 1;
      const mid = { x: (a.x + b.x) / 2, y: (a.y + b.y) / 2 };
      const z = Math.min(8, Math.max(0.05, (g.cam.z * dist) / g.dist));
      // Keep the world point that was under the fingers' midpoint under it.
      const wx = (g.mid.x - g.cam.x) / g.cam.z;
      const wy = (g.mid.y - g.cam.y) / g.cam.z;
      setCamera({ z, x: mid.x - wx * z, y: mid.y - wy * z });
      break;
    }
  }
}

function onUp(e: PointerEvent, cancelled = false) {
  if (!ptrs.has(e.pointerId)) return;
  ptrs.delete(e.pointerId);
  if (e.pointerType === 'pen') penActive = false;

  if (g.kind === 'pinch') {
    if (ptrs.size === 0) {
      const quick = performance.now() - g.t0 < 300 && g.maxMove < 14;
      setMoving(false);
      setCamera({}, 'now');
      if (quick && !cancelled) {
        if (g.fingers >= 3) redo();
        else undo();
      }
      g = { kind: 'none' };
    } else if (g.a === e.pointerId || g.b === e.pointerId) {
      // Lifting one finger of a pinch: wait for the rest so the camera doesn't jump.
      const fingers = g.fingers;
      const keep = g;
      if (ptrs.size >= 2) {
        // three-finger case — keep tracking the remaining two
        const [a, b] = [...ptrs.values()];
        g = { ...keep, a: a.id, b: b.id, fingers };
      } else {
        // Remember the gesture for tap detection, but stop moving the camera.
        g = { ...keep, a: -1, b: -1 };
      }
    }
    return;
  }

  if (ptrs.size === 0) {
    endSingle(!cancelled, e);
  }
  if (ptrs.size === 0 && g.kind === 'ignore') g = { kind: 'none' };
}

export function install(root: HTMLElement) {
  rootEl = root;
  const down = (e: PointerEvent) => onDown(e);
  const move = (e: PointerEvent) => onMove(e);
  const up = (e: PointerEvent) => onUp(e);
  const cancel = (e: PointerEvent) => onUp(e, true);

  const wheel = (e: WheelEvent) => {
    e.preventDefault();
    const p = local(e);
    if (e.ctrlKey || e.metaKey) {
      // Trackpad pinch (reported as ctrl+wheel) or ⌘+scroll
      const delta = e.deltaMode === 1 ? e.deltaY * 16 : e.deltaY;
      zoomAt(p.x, p.y, live.z * Math.exp(-delta * 0.01));
    } else {
      const k = e.deltaMode === 1 ? 16 : 1;
      setCamera({ x: live.x - e.deltaX * k, y: live.y - e.deltaY * k });
    }
  };

  // Safari's own pinch events (iPad + Magic Keyboard trackpad, macOS Safari).
  // Touchscreen pinches already arrive as pointers, so only use these when
  // no finger is down; always preventDefault so the page never zooms.
  let gz = 1;
  let gp = { x: 0, y: 0 };
  const gStart = (e: any) => {
    e.preventDefault();
    gz = live.z;
    gp = local(e);
  };
  const gChange = (e: any) => {
    e.preventDefault();
    if ([...ptrs.values()].some((p) => p.type === 'touch')) return;
    zoomAt(gp.x, gp.y, gz * e.scale);
  };
  const gEnd = (e: any) => e.preventDefault();

  root.addEventListener('pointerdown', down);
  window.addEventListener('pointermove', move, { passive: true });
  window.addEventListener('pointerup', up);
  window.addEventListener('pointercancel', cancel);
  root.addEventListener('wheel', wheel, { passive: false });
  root.addEventListener('gesturestart', gStart as any);
  root.addEventListener('gesturechange', gChange as any);
  root.addEventListener('gestureend', gEnd as any);
  // Stop iOS from showing the image/link callout and text selection loupe.
  const ctx = (e: Event) => e.preventDefault();
  root.addEventListener('contextmenu', ctx);

  return () => {
    root.removeEventListener('pointerdown', down);
    window.removeEventListener('pointermove', move);
    window.removeEventListener('pointerup', up);
    window.removeEventListener('pointercancel', cancel);
    root.removeEventListener('wheel', wheel);
    root.removeEventListener('gesturestart', gStart as any);
    root.removeEventListener('gesturechange', gChange as any);
    root.removeEventListener('gestureend', gEnd as any);
    root.removeEventListener('contextmenu', ctx);
  };
}
