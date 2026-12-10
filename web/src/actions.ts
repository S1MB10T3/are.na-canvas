import { fetchChannel } from './arena';
import {
  addItems,
  bringToFront,
  checkpoint,
  loadBoard,
  removeItems,
  sendToBack,
  store,
  touchRecent,
  uid,
  updateItems,
} from './store';
import { bounds, grid, makeBlockItems, masonry, rows, blockSize, GAP } from './layout';
import { animateTo, cameraToFit, fitAll, setCamera, viewCenter, viewport } from './camera';
import { startEditing } from './gestures';
import { decodeShare, encodeShare } from './share';
import type { Block, Item, NoteColor, NoteItem } from './types';

let abort: AbortController | null = null;

export async function openChannel(slug: string) {
  abort?.abort();
  abort = new AbortController();
  const saved = loadBoard(slug);
  store.reset();
  store.set({
    slug,
    loading: { loaded: 0, total: 0 },
    ...(saved
      ? { items: saved.items, order: saved.order, known: saved.known, camera: saved.camera ?? store.get().camera }
      : {}),
  });
  if (saved?.camera) setCamera(saved.camera, 'now');
  try {
    const { channel, blocks } = await fetchChannel(slug, {
      signal: abort.signal,
      onProgress: (loaded, total) => store.set({ loading: { loaded, total } }),
    });
    if (store.get().slug !== slug) return;
    mergeBlocks(blocks, !saved);
    store.set({ channel, loading: null, error: null });
    touchRecent({ slug, title: channel.title, count: channel.count, owner: channel.owner });
    if (!saved?.camera) requestAnimationFrame(() => fitAll(false));
  } catch (e: any) {
    if (e?.name === 'AbortError') return;
    store.set({ loading: null, error: e?.message ?? String(e) });
  }
}

/** Merge freshly fetched blocks into the board: new blocks get placed, removed ones stay as "missing". */
function mergeBlocks(blocks: Block[], firstLoad: boolean) {
  const s = store.get();
  const map: Record<number, Block> = {};
  for (const b of blocks) map[b.id] = b;
  const known = new Set(s.known);
  const fresh = blocks.filter((b) => !known.has(b.id));
  let items = s.items;
  let order = s.order;
  if (fresh.length) {
    let origin = { x: 0, y: 0 };
    const b = bounds(Object.values(s.items));
    // New arrivals go in a column block to the right of the existing board.
    if (b && !firstLoad) origin = { x: b.x + b.w + GAP * 4, y: b.y };
    const placed = makeBlockItems(fresh, origin, firstLoad ? undefined : Math.min(4, Math.ceil(Math.sqrt(fresh.length))));
    items = { ...items };
    for (const it of placed) items[it.id] = it;
    order = [...order, ...placed.map((p) => p.id)];
  }
  store.set({
    blocks: map,
    blockOrder: blocks.map((b) => b.id),
    items,
    order,
    known: [...new Set([...s.known, ...blocks.map((b) => b.id)])],
  });
  return fresh.length;
}

/** Open a read-only board from a share link. Block content comes live from Are.na. */
export async function openShared(data: string) {
  abort?.abort();
  abort = new AbortController();
  store.reset();
  store.set({ readOnly: true, loading: { loaded: 0, total: 0 } });
  let shared;
  try {
    shared = await decodeShare(data);
  } catch {
    store.set({ readOnly: true, slug: 'shared', error: 'This link is damaged or incomplete. Ask for a new one.' });
    return;
  }
  store.set({
    readOnly: true,
    slug: shared.slug,
    sharedTitle: shared.title,
    items: shared.items,
    order: shared.order,
    ink: shared.ink,
    loading: { loaded: 0, total: 0 },
  });
  requestAnimationFrame(() => fitAll(false));
  try {
    const { channel, blocks } = await fetchChannel(shared.slug, {
      signal: abort.signal,
      onProgress: (loaded, total) => store.set({ loading: { loaded, total } }),
    });
    const map: Record<number, Block> = {};
    for (const b of blocks) map[b.id] = b;
    store.set({ channel, blocks: map, blockOrder: blocks.map((b) => b.id), loading: null });
  } catch (e: any) {
    if (e?.name === 'AbortError') return;
    store.set({
      loading: null,
      error:
        e?.status === 404 || e?.status === 401 || e?.status === 403
          ? 'The Are.na channel behind this board is private or no longer exists, so its blocks can’t be shown.'
          : e?.message ?? String(e),
    });
  }
}

export async function refresh() {
  const s = store.get();
  if (!s.slug) return;
  store.set({ loading: { loaded: 0, total: s.channel?.count ?? 0 } });
  try {
    const { channel, blocks } = await fetchChannel(s.slug, {
      onProgress: (loaded, total) => store.set({ loading: { loaded, total } }),
    });
    const n = mergeBlocks(blocks, false);
    store.set({ channel, loading: null, error: null });
    return n;
  } catch (e: any) {
    store.set({ loading: null, error: e?.message ?? String(e) });
  }
}

export function closeBoard() {
  abort?.abort();
  store.reset();
}

/* ---------------- creation ---------------- */

export function addNote(color: NoteColor = 'yellow') {
  const c = viewCenter();
  const size = color === 'none' ? { w: 320, h: 80 } : { w: 220, h: 220 };
  // Nudge so repeated taps don't stack exactly on top of each other.
  const jitter = (store.get().order.length % 5) * 16;
  const note: NoteItem = {
    id: uid(),
    kind: 'note',
    color,
    text: '',
    x: Math.round(c.x - size.w / 2 + jitter),
    y: Math.round(c.y - size.h / 2 + jitter),
    ...size,
  };
  checkpoint();
  addItems([note]);
  startEditing(note.id);
}

export function placeBlock(blockId: number) {
  const s = store.get();
  const b = s.blocks[blockId];
  if (!b || s.items[`b${blockId}`]) return;
  const c = viewCenter();
  const size = blockSize(b);
  checkpoint();
  addItems([{ id: `b${blockId}`, kind: 'block', blockId, x: c.x - size.w / 2, y: c.y - size.h / 2, ...size }]);
}

/* ---------------- selection actions ---------------- */

const sel = () => store.get().selection;

export function removeSelection() {
  const ids = sel();
  if (!ids.length) return;
  checkpoint();
  removeItems(ids); // blocks return to the tray
}

export function duplicateSelection() {
  const s = store.get();
  // Are.na blocks can only appear once (they map to one block); duplicate notes.
  const notes = s.selection.map((id) => s.items[id]).filter((i): i is NoteItem => i?.kind === 'note');
  if (!notes.length) return;
  checkpoint();
  addItems(notes.map((n) => ({ ...n, id: uid(), x: n.x + 24, y: n.y + 24 })));
}

export function front() {
  checkpoint();
  bringToFront(sel());
}
export function back() {
  checkpoint();
  sendToBack(sel());
}

export function setNoteColor(color: NoteColor) {
  const s = store.get();
  const patch: Record<string, Partial<Item>> = {};
  for (const id of s.selection) if (s.items[id]?.kind === 'note') patch[id] = { color } as Partial<NoteItem>;
  if (!Object.keys(patch).length) return;
  checkpoint();
  updateItems(patch);
}

export function resetSize() {
  const s = store.get();
  const patch: Record<string, Partial<Item>> = {};
  for (const id of s.selection) {
    const it = s.items[id];
    if (it?.kind === 'block' && s.blocks[it.blockId]) patch[id] = blockSize(s.blocks[it.blockId]);
  }
  checkpoint();
  updateItems(patch);
}

export function tilt() {
  const s = store.get();
  const patch: Record<string, Partial<Item>> = {};
  for (const id of s.selection) {
    const it = s.items[id];
    patch[id] = { rot: it.rot ? 0 : Math.round((Math.random() * 2 - 1) * 4 * 10) / 10 || 2 };
  }
  checkpoint();
  updateItems(patch);
}

export type ArrangeMode = 'masonry' | 'grid' | 'rows';

/** Arrange the selection (or everything) in place, keeping its top-left corner. */
export function arrange(mode: ArrangeMode) {
  const s = store.get();
  const ids = s.selection.length > 1 ? s.selection : s.order;
  const its = ids.map((id) => s.items[id]).filter(Boolean);
  const b = bounds(its);
  if (!b) return;
  const origin = { x: b.x, y: b.y };
  let next: { id: string; x: number; y: number; w: number; h: number }[];
  if (mode === 'masonry') {
    const pos = masonry(its.map((i) => ({ w: i.w, h: i.h })), { origin });
    next = its.map((it, i) => ({ id: it.id, ...pos[i] }));
  } else if (mode === 'grid') next = grid(its, origin);
  else next = rows(its, origin);
  const patch: Record<string, Partial<Item>> = {};
  for (const n of next) patch[n.id] = { x: Math.round(n.x), y: Math.round(n.y), w: Math.round(n.w), h: Math.round(n.h), rot: 0 };
  checkpoint();
  updateItems(patch);
  const nb = bounds(next);
  if (nb && s.selection.length <= 1) animateTo(cameraToFit(nb));
}

export function selectAll() {
  store.set((s) => ({ selection: [...s.order] }));
}

export function zoomTo100() {
  const c = viewCenter();
  const vp = viewport();
  animateTo({ z: 1, x: vp.w / 2 - c.x, y: vp.h / 2 - c.y }, 240);
}

/** Build a read-only link for the current board (layout + notes + ink travel in the URL). */
export async function shareLink(): Promise<string | null> {
  const s = store.get();
  if (!s.slug) return null;
  const data = await encodeShare({
    slug: s.slug,
    title: s.channel?.title ?? null,
    items: s.items,
    order: s.order,
    ink: s.ink,
  });
  return `${location.origin}${location.pathname}#view=${data}`;
}
