/** A normalized Are.na block (or nested channel) — only what the canvas needs. */
export interface ArenaImage {
  small: string; // ~400px
  small2x: string; // ~800px
  medium: string; // ~1200px
  large: string; // ~1800px
  original: string;
  width: number;
  height: number;
  alt: string | null;
}

export type BlockType = 'Image' | 'Text' | 'Link' | 'Embed' | 'Attachment' | 'Channel' | 'Unknown';

export interface Block {
  id: number;
  type: BlockType;
  title: string | null;
  description: string | null;
  text: string | null; // Text blocks
  image: ArenaImage | null;
  sourceUrl: string | null;
  sourceProvider: string | null;
  attachment: { url: string; ext: string | null; filename: string | null } | null;
  /** Channel-only fields */
  channelSlug?: string;
  channelCount?: number;
  channelVisibility?: string;
  user: string | null;
  arenaUrl: string;
}

export interface ChannelInfo {
  id: number;
  slug: string;
  title: string;
  description: string | null;
  owner: string | null;
  count: number;
  visibility: string;
}

/** Things placed on the canvas. Positions/sizes are in world units. */
export type NoteColor = 'yellow' | 'pink' | 'blue' | 'green' | 'purple' | 'white' | 'none';

export interface BaseItem {
  id: string;
  x: number;
  y: number;
  w: number;
  h: number;
  rot?: number; // degrees
}
export interface BlockItem extends BaseItem {
  kind: 'block';
  blockId: number;
}
export interface NoteItem extends BaseItem {
  kind: 'note';
  color: NoteColor;
  text: string;
}
export type Item = BlockItem | NoteItem;

export interface Camera {
  x: number; // screen offset of world origin
  y: number;
  z: number; // zoom
}

/** What gets persisted per channel. */
export interface BoardDoc {
  version: 1;
  slug: string;
  items: Record<string, Item>;
  order: string[]; // z-order, last = top
  /** Every block id we have ever seen in this channel — lets a refresh tell
   *  "new in Are.na" (auto-place) apart from "removed by the user" (keep in tray). */
  known: number[];
  camera: Camera | null;
  updatedAt: number;
}

/** A pen stroke drawn on the iPad (PencilKit), flattened to a polyline in world units. */
export interface InkStroke {
  color: string; // #rrggbb
  width: number;
  kind: string; // pen | pencil | marker | monoline | fountainPen | watercolor | crayon
  pts: number[]; // x0, y0, x1, y1, …
}
