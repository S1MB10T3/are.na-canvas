import { memo, useEffect, useRef, useState } from 'react';
import type { Block, Item, NoteItem } from './types';
import { updateItems, checkpoint } from './store';

/** Image resolution tiers, chosen from how many device pixels the card covers. */
const TIERS = ['small', 'small2x', 'medium', 'large'] as const;
export function tierFor(screenPx: number) {
  if (screenPx <= 400) return 0;
  if (screenPx <= 800) return 1;
  if (screenPx <= 1200) return 2;
  return 3;
}

function Img({ block, tier }: { block: Block; tier: number }) {
  // Never downgrade: once a sharper version is loaded, keep it.
  const best = useRef(0);
  best.current = Math.max(best.current, tier);
  const [loaded, setLoaded] = useState<Record<number, boolean>>({});
  const img = block.image!;
  const top = best.current;
  return (
    <div className="img-wrap">
      <img
        className={'img base' + (loaded[0] ? ' in' : '')}
        src={img.small}
        alt={img.alt ?? block.title ?? ''}
        draggable={false}
        decoding="async"
        onLoad={() => setLoaded((l) => ({ ...l, 0: true }))}
      />
      {top > 0 && (
        <img
          key={top}
          className={'img hi' + (loaded[top] ? ' in' : '')}
          src={img[TIERS[top]]}
          alt=""
          draggable={false}
          decoding="async"
          onLoad={() => setLoaded((l) => ({ ...l, [top]: true }))}
        />
      )}
    </div>
  );
}

function host(url: string | null) {
  if (!url) return null;
  try {
    return new URL(url).hostname.replace(/^www\./, '');
  } catch {
    return url;
  }
}

function BlockBody({ block, tier }: { block: Block; tier: number }) {
  switch (block.type) {
    case 'Image':
      return <Img block={block} tier={tier} />;
    case 'Text':
      return (
        <div className="text-card">
          <div className="text-inner">{block.text}</div>
        </div>
      );
    case 'Link':
    case 'Embed':
    case 'Attachment':
      return (
        <div className={'media-card ' + block.type.toLowerCase()}>
          {block.image ? (
            <Img block={block} tier={tier} />
          ) : (
            <div className="media-fallback">
              <div className="media-title">{block.title ?? block.attachment?.filename ?? 'Untitled'}</div>
            </div>
          )}
          {block.type === 'Embed' && <div className="badge play">▶</div>}
          {block.type === 'Attachment' && (
            <div className="badge">{(block.attachment?.ext ?? 'file').toUpperCase()}</div>
          )}
          {block.type === 'Link' && <div className="badge link">{host(block.sourceUrl) ?? 'link'}</div>}
        </div>
      );
    case 'Channel':
      return (
        <div className={'channel-card vis-' + (block.channelVisibility ?? 'public')}>
          <div className="channel-title">{block.title}</div>
          <div className="channel-meta">
            {block.user && <span>by {block.user}</span>}
            <span>{block.channelCount ?? 0} blocks</span>
          </div>
        </div>
      );
    default:
      return <div className="text-card">{block.title ?? 'Block'}</div>;
  }
}

function noteFont(text: string, w: number, h: number) {
  const len = Math.max(1, text.length);
  // Rough fit: shrink as the text gets longer relative to the note's area.
  const size = Math.sqrt((w * h * 0.45) / len);
  return Math.max(12, Math.min(40, size));
}

/** Mounted only while a sticky is being edited; commits on unmount. */
function NoteEditor({ item, onDraft }: { item: NoteItem; onDraft: (t: string) => void }) {
  const [draft, setDraft] = useState(item.text);
  const latest = useRef(draft);
  latest.current = draft;
  useEffect(
    () => () => {
      if (latest.current !== item.text) {
        checkpoint();
        updateItems({ [item.id]: { text: latest.current } });
      }
    },
    [], // eslint-disable-line react-hooks/exhaustive-deps
  );
  return (
    <textarea
      value={draft}
      placeholder="Type something…"
      onChange={(e) => {
        setDraft(e.target.value);
        onDraft(e.target.value);
      }}
      spellCheck
    />
  );
}

function NoteBody({ item, editing }: { item: NoteItem; editing: boolean }) {
  const [draft, setDraft] = useState<string | null>(null);
  useEffect(() => {
    if (!editing) setDraft(null);
  }, [editing]);
  const text = editing && draft !== null ? draft : item.text;
  const fs = noteFont(text || 'M', item.w - 32, item.h - 32);
  return (
    <div className={`note note-${item.color}`} style={{ fontSize: fs }}>
      {editing ? (
        <NoteEditor item={item} onDraft={setDraft} />
      ) : (
        <div className={'note-text' + (item.text ? '' : ' empty')}>{item.text || 'Double-tap to write'}</div>
      )}
    </div>
  );
}

interface Props {
  item: Item;
  block: Block | undefined;
  selected: boolean;
  solo: boolean; // the only selected item → show resize handle
  editing: boolean;
  tier: number;
}

export const Card = memo(function Card({ item, block, selected, solo, editing, tier }: Props) {
  const style: React.CSSProperties = {
    transform: `translate(${item.x}px, ${item.y}px)${item.rot ? ` rotate(${item.rot}deg)` : ''}`,
    width: item.w,
    height: item.h,
  };
  return (
    <div
      className={
        'item ' +
        (item.kind === 'note' ? `kind-note${item.color === 'none' ? ' plain' : ''}` : `kind-${block?.type.toLowerCase() ?? 'missing'}`) +
        (selected ? ' selected' : '') +
        (editing ? ' editing' : '')
      }
      data-item={item.id}
      style={style}
    >
      {item.kind === 'note' ? (
        <NoteBody item={item} editing={editing} />
      ) : block ? (
        <BlockBody block={block} tier={tier} />
      ) : (
        <div className="text-card missing">Removed from channel</div>
      )}
      {selected && <div className="sel-outline" />}
      {solo && !editing && <div className="handle" data-handle="se" />}
    </div>
  );
});
