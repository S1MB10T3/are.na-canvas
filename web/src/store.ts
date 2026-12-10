import { useSyncExternalStore } from 'react';
import type { Block, BoardDoc, Camera, ChannelInfo, InkStroke, Item } from './types';

export type Tool = 'move' | 'select';

export interface State {
  slug: string | null;
  channel: ChannelInfo | null;
  blocks: Record<number, Block>;
  blockOrder: number[]; // channel order, for the tray
  items: Record<string, Item>;
  order: string[];
  known: number[];
  camera: Camera;
  selection: string[];
  tool: Tool;
  editingId: string | null;
  loading: { loaded: number; total: number } | null;
  error: string | null;
  trayOpen: boolean;
  detailId: string | null;
  menu: { id: string | null; x: number; y: number } | null;
  marquee: { x: number; y: number; w: number; h: number } | null; // screen coords
  canUndo: boolean;
  canRedo: boolean;
  /** Viewing a shared link: nothing can be edited or saved. */
  readOnly: boolean;
  sharedTitle: string | null;
  ink: InkStroke[];
}

const initial: State = {
  slug: null,
  channel: null,
  blocks: {},
  blockOrder: [],
  items: {},
  order: [],
  known: [],
  camera: { x: 0, y: 0, z: 1 },
  selection: [],
  tool: 'move',
  editingId: null,
  loading: null,
  error: null,
  trayOpen: false,
  detailId: null,
  menu: null,
  marquee: null,
  canUndo: false,
  canRedo: false,
  readOnly: false,
  sharedTitle: null,
  ink: [],
};

type Listener = () => void;
let state: State = initial;
const listeners = new Set<Listener>();

export const store = {
  get: () => state,
  set(patch: Partial<State> | ((s: State) => Partial<State>)) {
    const p = typeof patch === 'function' ? patch(state) : patch;
    state = { ...state, ...p };
    listeners.forEach((l) => l());
  },
  subscribe(l: Listener) {
    listeners.add(l);
    return () => listeners.delete(l);
  },
  reset() {
    undoStack.length = 0;
    redoStack.length = 0;
    state = { ...initial };
    listeners.forEach((l) => l());
  },
};

export function useStore<T>(sel: (s: State) => T): T {
  return useSyncExternalStore(store.subscribe, () => sel(state));
}

/* ---------------- undo / redo ---------------- */

interface Snapshot {
  items: Record<string, Item>;
  order: string[];
}
const undoStack: Snapshot[] = [];
const redoStack: Snapshot[] = [];
const MAX_HISTORY = 100;

/** Call once *before* a user-visible change to the board. */
export function checkpoint() {
  undoStack.push({ items: state.items, order: state.order });
  if (undoStack.length > MAX_HISTORY) undoStack.shift();
  redoStack.length = 0;
  store.set({ canUndo: true, canRedo: false });
}

export function undo() {
  const snap = undoStack.pop();
  if (!snap) return;
  redoStack.push({ items: state.items, order: state.order });
  applySnapshot(snap);
}
export function redo() {
  const snap = redoStack.pop();
  if (!snap) return;
  undoStack.push({ items: state.items, order: state.order });
  applySnapshot(snap);
}
function applySnapshot(s: Snapshot) {
  store.set((st) => ({
    items: s.items,
    order: s.order,
    selection: st.selection.filter((id) => s.items[id]),
    editingId: null,
    canUndo: undoStack.length > 0,
    canRedo: redoStack.length > 0,
  }));
}

/* ---------------- item mutations ---------------- */

export function updateItems(patches: Record<string, Partial<Item>>) {
  store.set((s) => {
    const items = { ...s.items };
    for (const id in patches) {
      if (items[id]) items[id] = { ...items[id], ...patches[id] } as Item;
    }
    return { items };
  });
}

export function addItems(newItems: Item[], select = true) {
  store.set((s) => {
    const items = { ...s.items };
    for (const it of newItems) items[it.id] = it;
    return {
      items,
      order: [...s.order, ...newItems.map((i) => i.id)],
      selection: select ? newItems.map((i) => i.id) : s.selection,
    };
  });
}

export function removeItems(ids: string[]) {
  const set = new Set(ids);
  store.set((s) => {
    const items = { ...s.items };
    for (const id of ids) delete items[id];
    return {
      items,
      order: s.order.filter((id) => !set.has(id)),
      selection: s.selection.filter((id) => !set.has(id)),
      editingId: s.editingId && set.has(s.editingId) ? null : s.editingId,
    };
  });
}

export function bringToFront(ids: string[]) {
  const set = new Set(ids);
  store.set((s) => ({ order: [...s.order.filter((i) => !set.has(i)), ...s.order.filter((i) => set.has(i))] }));
}
export function sendToBack(ids: string[]) {
  const set = new Set(ids);
  store.set((s) => ({ order: [...s.order.filter((i) => set.has(i)), ...s.order.filter((i) => !set.has(i))] }));
}

export const uid = () => Math.random().toString(36).slice(2, 10);

/* ---------------- persistence ---------------- */

const BOARD_KEY = (slug: string) => `arena-canvas:board:${slug}`;
const RECENTS_KEY = 'arena-canvas:recents';

export interface Recent {
  slug: string;
  title: string;
  count: number;
  owner: string | null;
  openedAt: number;
}

export function loadBoard(slug: string): BoardDoc | null {
  try {
    const raw = localStorage.getItem(BOARD_KEY(slug));
    return raw ? (JSON.parse(raw) as BoardDoc) : null;
  } catch {
    return null;
  }
}

export function saveBoard() {
  const s = state;
  if (!s.slug || !s.channel || s.readOnly) return;
  const doc: BoardDoc = {
    version: 1,
    slug: s.slug,
    items: s.items,
    order: s.order,
    known: s.known,
    camera: s.camera,
    updatedAt: Date.now(),
  };
  try {
    localStorage.setItem(BOARD_KEY(s.slug), JSON.stringify(doc));
  } catch (e) {
    console.warn('Could not save board', e);
  }
}

export function deleteBoard(slug: string) {
  localStorage.removeItem(BOARD_KEY(slug));
  setRecents(getRecents().filter((r) => r.slug !== slug));
}

export function getRecents(): Recent[] {
  try {
    return JSON.parse(localStorage.getItem(RECENTS_KEY) ?? '[]');
  } catch {
    return [];
  }
}
function setRecents(r: Recent[]) {
  localStorage.setItem(RECENTS_KEY, JSON.stringify(r.slice(0, 24)));
}
export function touchRecent(r: Omit<Recent, 'openedAt'>) {
  setRecents([{ ...r, openedAt: Date.now() }, ...getRecents().filter((x) => x.slug !== r.slug)]);
}

let saveTimer: number | undefined;
let lastSaved: { items: unknown; order: unknown; camera: unknown; known: unknown } | null = null;
store.subscribe(() => {
  const s = state;
  if (!s.slug || !s.channel || s.readOnly) return;
  if (
    lastSaved &&
    lastSaved.items === s.items &&
    lastSaved.order === s.order &&
    lastSaved.camera === s.camera &&
    lastSaved.known === s.known
  )
    return;
  lastSaved = { items: s.items, order: s.order, camera: s.camera, known: s.known };
  clearTimeout(saveTimer);
  saveTimer = window.setTimeout(saveBoard, 400);
});
window.addEventListener('pagehide', saveBoard);
document.addEventListener('visibilitychange', () => {
  if (document.visibilityState === 'hidden') saveBoard();
});
