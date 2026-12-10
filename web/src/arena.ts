import type { Block, BlockType, ChannelInfo } from './types';

const API = 'https://api.are.na/v3';
const TOKEN_KEY = 'arena-canvas:token';

export const getToken = () => localStorage.getItem(TOKEN_KEY) ?? '';
export const setToken = (t: string) =>
  t ? localStorage.setItem(TOKEN_KEY, t.trim()) : localStorage.removeItem(TOKEN_KEY);

export class ArenaError extends Error {
  constructor(message: string, public status: number) {
    super(message);
  }
}

/** Accepts a slug, `are.na/user/slug`, or a full URL and returns the slug. */
export function parseChannelInput(input: string): string | null {
  const s = input.trim();
  if (!s) return null;
  try {
    if (/^https?:\/\//i.test(s) || /^(www\.)?are\.na\//i.test(s)) {
      const url = new URL(/^https?:/i.test(s) ? s : `https://${s}`);
      const parts = url.pathname.split('/').filter(Boolean);
      if (parts[0] === 'channel' || parts[0] === 'channels') return parts[1] ?? null;
      return parts[parts.length - 1] ?? null;
    }
  } catch {
    return null;
  }
  return s.replace(/^\/+|\/+$/g, '').split('/').pop() || null;
}

async function get(path: string, signal?: AbortSignal): Promise<any> {
  const headers: Record<string, string> = { Accept: 'application/json' };
  const token = getToken();
  if (token) headers.Authorization = `Bearer ${token}`;
  const res = await fetch(`${API}${path}`, { headers, signal });
  if (!res.ok) {
    let msg = `Are.na returned ${res.status}`;
    if (res.status === 404) msg = 'Channel not found (or it is private — add a token in Settings).';
    if (res.status === 401 || res.status === 403)
      msg = 'Not allowed to view this channel. Check your access token.';
    if (res.status === 429) {
      const wait = res.headers.get('Retry-After');
      msg = `Rate limited by Are.na${wait ? ` — try again in ${wait}s` : ''}. A token raises the limit.`;
    }
    throw new ArenaError(msg, res.status);
  }
  return res.json();
}

const plain = (v: any): string | null =>
  v == null ? null : typeof v === 'string' ? v : (v.plain ?? v.markdown ?? null);

function normalizeImage(img: any) {
  if (!img || !img.src) return null;
  return {
    small: img.small?.src ?? img.src,
    small2x: img.small?.src_2x ?? img.medium?.src ?? img.src,
    medium: img.medium?.src ?? img.src,
    large: img.large?.src ?? img.medium?.src ?? img.src,
    original: img.src,
    width: img.width || img.medium?.width || 400,
    height: img.height || img.medium?.height || 300,
    alt: img.alt_text ?? null,
  };
}

const KNOWN: BlockType[] = ['Image', 'Text', 'Link', 'Embed', 'Attachment', 'Channel'];

export function normalizeBlock(b: any): Block {
  const type: BlockType = KNOWN.includes(b.type) ? b.type : 'Unknown';
  if (type === 'Channel') {
    return {
      id: b.id,
      type,
      title: b.title ?? b.slug,
      description: plain(b.description),
      text: null,
      image: null,
      sourceUrl: null,
      sourceProvider: null,
      attachment: null,
      channelSlug: b.slug,
      channelCount: b.counts?.contents ?? b.length ?? 0,
      channelVisibility: b.visibility ?? 'public',
      user: b.owner?.name ?? b.user?.name ?? null,
      arenaUrl: `https://www.are.na/channel/${b.slug}`,
    };
  }
  return {
    id: b.id,
    type,
    title: b.title || null,
    description: plain(b.description),
    text: type === 'Text' ? plain(b.content) : null,
    image: normalizeImage(b.image),
    sourceUrl: b.source?.url ?? null,
    sourceProvider: b.source?.provider?.name ?? null,
    attachment: b.attachment
      ? {
          url: b.attachment.url,
          ext: b.attachment.file_extension ?? null,
          filename: b.attachment.filename ?? null,
        }
      : null,
    user: b.user?.name ?? null,
    arenaUrl: `https://www.are.na/block/${b.id}`,
  };
}

export async function fetchChannel(
  slug: string,
  opts: { signal?: AbortSignal; onProgress?: (loaded: number, total: number) => void } = {},
): Promise<{ channel: ChannelInfo; blocks: Block[] }> {
  const c = await get(`/channels/${encodeURIComponent(slug)}`, opts.signal);
  const channel: ChannelInfo = {
    id: c.id,
    slug: c.slug,
    title: c.title,
    description: plain(c.description),
    owner: c.owner?.name ?? null,
    count: c.counts?.contents ?? 0,
    visibility: c.visibility,
  };
  const blocks: Block[] = [];
  let page = 1;
  // Are.na returns newest-first; we keep that order for the initial layout.
  for (;;) {
    const res = await get(
      `/channels/${encodeURIComponent(slug)}/contents?per=100&page=${page}`,
      opts.signal,
    );
    for (const b of res.data ?? []) blocks.push(normalizeBlock(b));
    opts.onProgress?.(blocks.length, res.meta?.total_count ?? channel.count);
    if (!res.meta?.has_more_pages || !res.meta?.next_page) break;
    page = res.meta.next_page;
    if (page > 100) break; // safety: 10k blocks
  }
  return { channel, blocks };
}
