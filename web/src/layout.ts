import type { Block, Item, BlockItem } from './types';

export const CARD_W = 280;
export const GAP = 28;

/** Natural size of a block card at the default width. */
export function blockSize(b: Block, w = CARD_W): { w: number; h: number } {
  switch (b.type) {
    case 'Image':
    case 'Embed':
    case 'Attachment':
    case 'Link': {
      if (b.image) {
        const ratio = b.image.height / b.image.width || 0.75;
        const h = Math.round(w * Math.min(Math.max(ratio, 0.35), 2.2));
        return { w, h };
      }
      return { w, h: b.type === 'Attachment' ? w : Math.round(w * 0.6) };
    }
    case 'Text':
      return { w, h: w };
    case 'Channel':
      return { w, h: Math.round(w * 0.7) };
    default:
      return { w, h: w };
  }
}

/** Places sizes into a masonry layout. Returns positions in the same order. */
export function masonry(
  sizes: { w: number; h: number }[],
  opts: { origin?: { x: number; y: number }; cols?: number; colW?: number; gap?: number } = {},
) {
  const gap = opts.gap ?? GAP;
  const colW = opts.colW ?? CARD_W;
  const n = sizes.length;
  // Aim for a roughly 3:2 board — the iPad's landscape shape.
  const avgH = sizes.reduce((a, s) => a + (s.h * colW) / s.w, 0) / Math.max(1, n);
  const cols = opts.cols ?? Math.max(1, Math.min(n, Math.round(Math.sqrt((1.5 * n * (avgH + gap)) / (colW + gap)))));
  const heights = new Array(cols).fill(0);
  const o = opts.origin ?? { x: 0, y: 0 };
  return sizes.map((s) => {
    const h = Math.round((s.h * colW) / s.w);
    let c = 0;
    for (let i = 1; i < cols; i++) if (heights[i] < heights[c]) c = i;
    const pos = { x: o.x + c * (colW + gap), y: o.y + heights[c], w: colW, h };
    heights[c] += h + gap;
    return pos;
  });
}

/** Uniform grid: each item is fit (aspect preserved) into a square cell. */
export function grid(items: Item[], origin: { x: number; y: number }, cell = CARD_W, gap = GAP) {
  const cols = Math.max(1, Math.ceil(Math.sqrt(items.length * 1.5)));
  return items.map((it, i) => {
    const r = Math.floor(i / cols);
    const c = i % cols;
    const k = Math.min(cell / it.w, cell / it.h);
    const w = Math.round(it.w * k);
    const h = Math.round(it.h * k);
    return {
      id: it.id,
      x: origin.x + c * (cell + gap) + (cell - w) / 2,
      y: origin.y + r * (cell + gap) + (cell - h) / 2,
      w,
      h,
    };
  });
}

/** Horizontal strip with a shared height, wrapping into rows like a justified gallery. */
export function rows(items: Item[], origin: { x: number; y: number }, rowH = 220, gap = 16) {
  const totalW = items.reduce((a, it) => a + (it.w / it.h) * rowH + gap, 0);
  const maxW = Math.max(rowH * 3, Math.sqrt(totalW * rowH * 1.6));
  let x = 0;
  let y = 0;
  return items.map((it) => {
    const w = Math.round((it.w / it.h) * rowH);
    if (x > 0 && x + w > maxW) {
      x = 0;
      y += rowH + gap;
    }
    const pos = { id: it.id, x: origin.x + x, y: origin.y + y, w, h: rowH };
    x += w + gap;
    return pos;
  });
}

export function bounds(items: { x: number; y: number; w: number; h: number }[]) {
  if (!items.length) return null;
  let x1 = Infinity, y1 = Infinity, x2 = -Infinity, y2 = -Infinity;
  for (const i of items) {
    x1 = Math.min(x1, i.x);
    y1 = Math.min(y1, i.y);
    x2 = Math.max(x2, i.x + i.w);
    y2 = Math.max(y2, i.y + i.h);
  }
  return { x: x1, y: y1, w: x2 - x1, h: y2 - y1 };
}

export function makeBlockItems(blocks: Block[], origin = { x: 0, y: 0 }, cols?: number): BlockItem[] {
  const sizes = blocks.map((b) => blockSize(b));
  const pos = masonry(sizes, { origin, cols });
  return blocks.map((b, i) => ({
    id: `b${b.id}`,
    kind: 'block',
    blockId: b.id,
    ...pos[i],
  }));
}
