import type { BlockItem, InkStroke, Item, NoteColor, NoteItem } from './types';

/**
 * Read-only share links. The whole board travels in the URL fragment
 * (`#view=<data>`), so no server stores it and the fragment is never sent to
 * one. Block content is fetched live from Are.na by the viewer.
 *
 * <data> = base64url( deflate-raw( JSON ) ), JSON shape (v1):
 *   { v: 1, s: channel slug, t: title,
 *     i: [ [blockId, x, y, w, h, rot]                       // Are.na block
 *        | [0, x, y, w, h, rot, colorIndex, text] ],         // sticky note / text
 *     k: [ [ "#rrggbb", width, kind, [x0, y0, dx1, dy1, …] ] ] }   // ink, delta-encoded
 * Array order is z-order (last on top). The iPad app writes the same format.
 */

export const NOTE_COLORS: NoteColor[] = ['yellow', 'pink', 'blue', 'green', 'purple', 'white', 'none'];

type ItemRow = [number, number, number, number, number, number, number?, string?];
type InkRow = [string, number, string, number[]];
interface Payload {
  v: 1;
  s: string;
  t?: string;
  i: ItemRow[];
  k?: InkRow[];
}

export interface SharedBoard {
  slug: string;
  title: string | null;
  items: Record<string, Item>;
  order: string[];
  ink: InkStroke[];
}

function b64urlToBytes(s: string): Uint8Array {
  const b64 = s.replace(/-/g, '+').replace(/_/g, '/') + '==='.slice((s.length + 3) % 4);
  const bin = atob(b64);
  const out = new Uint8Array(bin.length);
  for (let i = 0; i < bin.length; i++) out[i] = bin.charCodeAt(i);
  return out;
}

function bytesToB64url(bytes: Uint8Array): string {
  let bin = '';
  for (let i = 0; i < bytes.length; i += 0x8000) bin += String.fromCharCode(...bytes.subarray(i, i + 0x8000));
  return btoa(bin).replace(/\+/g, '-').replace(/\//g, '_').replace(/=+$/, '');
}

async function pipe(bytes: Uint8Array, stream: CompressionStream | DecompressionStream) {
  const out = new Blob([bytes as BlobPart]).stream().pipeThrough(stream);
  return new Uint8Array(await new Response(out).arrayBuffer());
}

export async function decodeShare(data: string): Promise<SharedBoard> {
  const raw = await pipe(b64urlToBytes(data), new DecompressionStream('deflate-raw'));
  const p = JSON.parse(new TextDecoder().decode(raw)) as Payload;
  if (p.v !== 1 || typeof p.s !== 'string' || !Array.isArray(p.i)) throw new Error('Unsupported link');
  const items: Record<string, Item> = {};
  const order: string[] = [];
  p.i.forEach((row, n) => {
    const [bid, x, y, w, h, rot] = row;
    let it: Item;
    if (bid > 0) {
      it = { id: `b${bid}`, kind: 'block', blockId: bid, x, y, w, h, rot: rot || undefined } as BlockItem;
    } else {
      it = {
        id: `n${n}`,
        kind: 'note',
        color: NOTE_COLORS[row[6] ?? 0] ?? 'yellow',
        text: String(row[7] ?? ''),
        x, y, w, h,
        rot: rot || undefined,
      } as NoteItem;
    }
    if (items[it.id]) return;
    items[it.id] = it;
    order.push(it.id);
  });
  const ink: InkStroke[] = (p.k ?? []).map(([color, width, kind, d]) => {
    const pts: number[] = [];
    let x = 0, y = 0;
    for (let j = 0; j + 1 < d.length; j += 2) {
      x += d[j];
      y += d[j + 1];
      pts.push(x, y);
    }
    return { color, width, kind, pts };
  });
  return { slug: p.s, title: p.t ?? null, items, order, ink };
}

export async function encodeShare(b: SharedBoard): Promise<string> {
  const r = Math.round;
  const p: Payload = {
    v: 1,
    s: b.slug,
    t: b.title ?? undefined,
    i: b.order.map((id) => b.items[id]).filter(Boolean).map((it): ItemRow =>
      it.kind === 'block'
        ? [it.blockId, r(it.x), r(it.y), r(it.w), r(it.h), it.rot ?? 0]
        : [0, r(it.x), r(it.y), r(it.w), r(it.h), it.rot ?? 0, Math.max(0, NOTE_COLORS.indexOf(it.color)), it.text],
    ),
    k: b.ink.map((s): InkRow => {
      const d: number[] = [];
      let px = 0, py = 0;
      for (let j = 0; j + 1 < s.pts.length; j += 2) {
        const x = r(s.pts[j]), y = r(s.pts[j + 1]);
        d.push(x - px, y - py);
        px = x;
        py = y;
      }
      return [s.color, s.width, s.kind, d];
    }),
  };
  const bytes = await pipe(new TextEncoder().encode(JSON.stringify(p)), new CompressionStream('deflate-raw'));
  return bytesToB64url(bytes);
}

/** Read the `view=` payload out of a location hash, if present. */
export function shareDataFromHash(hash: string): string | null {
  const m = /^#\/?view=([A-Za-z0-9_-]+)/.exec(hash);
  return m ? m[1] : null;
}
