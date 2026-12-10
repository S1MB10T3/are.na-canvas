import { store } from './store';
import { bounds } from './layout';
import type { Block, Item, NoteColor } from './types';
import { INK_OPACITY } from './Ink';
import { inkBounds } from './camera';

const NOTE_BG: Record<NoteColor, string> = {
  yellow: '#ffe27a',
  pink: '#ffb3c7',
  blue: '#a9d8ff',
  green: '#b5eab0',
  purple: '#d7c2ff',
  white: '#ffffff',
  none: 'transparent',
};

function loadImage(src: string): Promise<HTMLImageElement | null> {
  return new Promise((resolve) => {
    const img = new Image();
    img.crossOrigin = 'anonymous';
    img.onload = () => resolve(img);
    img.onerror = () => resolve(null);
    img.src = src;
  });
}

function wrap(ctx: CanvasRenderingContext2D, text: string, x: number, y: number, maxW: number, maxH: number, lh: number) {
  let cy = y;
  for (const para of text.split('\n')) {
    let line = '';
    for (const word of para.split(/\s+/)) {
      const test = line ? `${line} ${word}` : word;
      if (ctx.measureText(test).width > maxW && line) {
        if (cy + lh > y + maxH) return;
        ctx.fillText(line, x, cy);
        cy += lh;
        line = word;
      } else line = test;
    }
    if (cy + lh > y + maxH) return;
    ctx.fillText(line, x, cy);
    cy += lh;
  }
}

function roundRect(ctx: CanvasRenderingContext2D, x: number, y: number, w: number, h: number, r: number) {
  ctx.beginPath();
  ctx.moveTo(x + r, y);
  ctx.arcTo(x + w, y, x + w, y + h, r);
  ctx.arcTo(x + w, y + h, x, y + h, r);
  ctx.arcTo(x, y + h, x, y, r);
  ctx.arcTo(x, y, x + w, y, r);
  ctx.closePath();
}

/** Render the selection (or the whole board) to a PNG blob. */
export async function exportPng(onlySelection: boolean): Promise<Blob | null> {
  const s = store.get();
  const ids = onlySelection && s.selection.length ? s.order.filter((id) => s.selection.includes(id)) : s.order;
  const items = ids.map((id) => s.items[id]).filter(Boolean) as Item[];
  const ib = onlySelection && s.selection.length ? null : inkBounds(s.ink);
  const b = bounds(ib ? [...items, ib] : items);
  if (!b) return null;
  const pad = 48;
  // Stay under iPadOS Safari's ~16.7M-pixel canvas limit.
  const W = b.w + pad * 2;
  const H = b.h + pad * 2;
  const scale = Math.min(3, Math.sqrt(16_000_000 / (W * H)), 8192 / W, 8192 / H);
  const canvas = document.createElement('canvas');
  canvas.width = Math.floor(W * scale);
  canvas.height = Math.floor(H * scale);
  const ctx = canvas.getContext('2d')!;
  ctx.scale(scale, scale);
  ctx.fillStyle = '#f4f4f2';
  ctx.fillRect(0, 0, W, H);
  ctx.translate(pad - b.x, pad - b.y);

  const imgs = await Promise.all(
    items.map((it) => {
      if (it.kind !== 'block') return null;
      const blk = s.blocks[it.blockId];
      if (!blk?.image) return null;
      const px = it.w * scale;
      return loadImage(px > 800 ? blk.image.large : px > 400 ? blk.image.medium : blk.image.small2x);
    }),
  );

  const font = '-apple-system, BlinkMacSystemFont, "Helvetica Neue", Arial, sans-serif';
  items.forEach((it, i) => {
    ctx.save();
    if (it.rot) {
      ctx.translate(it.x + it.w / 2, it.y + it.h / 2);
      ctx.rotate((it.rot * Math.PI) / 180);
      ctx.translate(-(it.x + it.w / 2), -(it.y + it.h / 2));
    }
    if (it.kind === 'note') {
      if (it.color !== 'none') {
        ctx.shadowColor = 'rgba(0,0,0,0.12)';
        ctx.shadowBlur = 12;
        ctx.shadowOffsetY = 4;
        ctx.fillStyle = NOTE_BG[it.color];
        roundRect(ctx, it.x, it.y, it.w, it.h, 4);
        ctx.fill();
        ctx.shadowColor = 'transparent';
      }
      const fs = Math.max(12, Math.min(40, Math.sqrt(((it.w - 32) * (it.h - 32) * 0.45) / Math.max(1, it.text.length))));
      ctx.fillStyle = '#1a1a1a';
      ctx.font = `500 ${fs}px ${font}`;
      ctx.textBaseline = 'top';
      wrap(ctx, it.text, it.x + 16, it.y + 16, it.w - 32, it.h - 32, fs * 1.25);
    } else {
      const blk: Block | undefined = s.blocks[it.blockId];
      const img = imgs[i];
      ctx.shadowColor = 'rgba(0,0,0,0.10)';
      ctx.shadowBlur = 10;
      ctx.shadowOffsetY = 3;
      if (img) {
        // object-fit: cover
        const k = Math.max(it.w / img.width, it.h / img.height);
        const sw = it.w / k;
        const sh = it.h / k;
        ctx.fillStyle = '#fff';
        ctx.fillRect(it.x, it.y, it.w, it.h);
        ctx.shadowColor = 'transparent';
        ctx.drawImage(img, (img.width - sw) / 2, (img.height - sh) / 2, sw, sh, it.x, it.y, it.w, it.h);
      } else {
        ctx.fillStyle = '#fff';
        ctx.fillRect(it.x, it.y, it.w, it.h);
        ctx.shadowColor = 'transparent';
        ctx.strokeStyle = blk?.type === 'Channel' ? '#4b9b4b' : '#e2e2e2';
        ctx.lineWidth = 1;
        ctx.strokeRect(it.x + 0.5, it.y + 0.5, it.w - 1, it.h - 1);
        ctx.fillStyle = blk?.type === 'Channel' ? '#2f7d32' : '#1a1a1a';
        const fs = blk?.type === 'Text' ? 15 : 18;
        ctx.font = `${blk?.type === 'Channel' ? 600 : 400} ${fs}px ${font}`;
        ctx.textBaseline = 'top';
        wrap(ctx, blk?.text ?? blk?.title ?? '', it.x + 18, it.y + 18, it.w - 36, it.h - 36, fs * 1.4);
      }
    }
    ctx.restore();
  });

  for (const st of s.ink) {
    if (st.pts.length < 2) continue;
    ctx.save();
    ctx.globalAlpha = INK_OPACITY[st.kind] ?? 1;
    ctx.strokeStyle = st.color;
    ctx.lineWidth = st.width;
    ctx.lineCap = st.kind === 'marker' ? 'square' : 'round';
    ctx.lineJoin = 'round';
    ctx.beginPath();
    ctx.moveTo(st.pts[0], st.pts[1]);
    if (st.pts.length === 2) ctx.lineTo(st.pts[0] + 0.01, st.pts[1]);
    for (let i = 2; i + 1 < st.pts.length; i += 2) ctx.lineTo(st.pts[i], st.pts[i + 1]);
    ctx.stroke();
    ctx.restore();
  }

  return new Promise((resolve) => {
    try {
      canvas.toBlob((blob) => resolve(blob), 'image/png');
    } catch {
      resolve(null); // tainted canvas — an image host without CORS
    }
  });
}
