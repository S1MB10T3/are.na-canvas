import { useEffect, useMemo, useState } from 'react';
import { Canvas } from './Canvas';
import { redo, store, undo, useStore, type Tool } from './store';
import { fitAll, zoomBy } from './camera';
import {
  addNote,
  arrange,
  back,
  closeBoard,
  duplicateSelection,
  front,
  placeBlock,
  refresh,
  removeSelection,
  shareLink,
  resetSize,
  selectAll,
  setNoteColor,
  tilt,
  zoomTo100,
  type ArrangeMode,
} from './actions';
import { startExternalDrag, stopEditing, startEditing } from './gestures';
import { exportPng } from './exportPng';
import * as I from './icons';
import type { Block, NoteColor } from './types';

const COLORS: NoteColor[] = ['yellow', 'pink', 'blue', 'green', 'purple', 'white', 'none'];

/* ---------------- top bar ---------------- */

function TopBar({ onExport }: { onExport: () => void }) {
  const channel = useStore((s) => s.channel);
  const slug = useStore((s) => s.slug);
  const loading = useStore((s) => s.loading);
  const z = useStore((s) => s.camera.z);
  const canUndo = useStore((s) => s.canUndo);
  const canRedo = useStore((s) => s.canRedo);
  const [flash, setFlash] = useState<string | null>(null);

  return (
    <>
      <div className="bar top-left">
        <button className="icon" onClick={closeBoard} aria-label="All boards">
          <I.IconBack />
        </button>
        <div className="title">
          <div className="t1">{channel?.title ?? slug}</div>
          <div className="t2">
            {loading
              ? `Loading ${loading.loaded}${loading.total ? ` / ${loading.total}` : ''}…`
              : channel
                ? `${channel.owner ?? ''}${channel.owner ? ' · ' : ''}${channel.count} blocks`
                : ''}
          </div>
        </div>
        <button
          className="icon"
          aria-label="Pull new blocks from Are.na"
          disabled={!!loading}
          onClick={async () => {
            const n = await refresh();
            if (n !== undefined) {
              setFlash(n ? `${n} new block${n > 1 ? 's' : ''} added` : 'Up to date');
              setTimeout(() => setFlash(null), 1800);
            }
          }}
        >
          <I.IconRefresh className={loading ? 'spin' : ''} />
        </button>
      </div>
      {flash && <div className="toast">{flash}</div>}
      <div className="bar top-right">
        <button className="icon" onClick={undo} disabled={!canUndo} aria-label="Undo">
          <I.IconUndo />
        </button>
        <button className="icon" onClick={redo} disabled={!canRedo} aria-label="Redo">
          <I.IconRedo />
        </button>
        <span className="sep" />
        <button className="icon" onClick={() => zoomBy(1 / 1.5)} aria-label="Zoom out">
          <I.IconMinus />
        </button>
        <button className="zoom" onClick={zoomTo100} aria-label="Zoom to 100%">
          {Math.round(z * 100)}%
        </button>
        <button className="icon" onClick={() => zoomBy(1.5)} aria-label="Zoom in">
          <I.IconPlus />
        </button>
        <button className="icon" onClick={() => fitAll()} aria-label="Zoom to fit">
          <I.IconFit />
        </button>
        <span className="sep" />
        <button className="icon" onClick={onExport} aria-label="Export image">
          <I.IconShare />
        </button>
      </div>
    </>
  );
}

/* ---------------- bottom tools ---------------- */

function Tools() {
  const tool = useStore((s) => s.tool);
  const trayOpen = useStore((s) => s.trayOpen);
  const trayCount = useStore((s) => s.blockOrder.filter((id) => !s.items[`b${id}`]).length);
  const [arrangeOpen, setArrangeOpen] = useState(false);
  const setTool = (t: Tool) => store.set({ tool: t });

  const arr = (m: ArrangeMode) => {
    arrange(m);
    setArrangeOpen(false);
  };

  return (
    <div className="bar bottom">
      <button className={'tool' + (tool === 'move' ? ' on' : '')} onClick={() => setTool('move')} aria-label="Hand: one finger pans">
        <I.IconHand />
      </button>
      <button className={'tool' + (tool === 'select' ? ' on' : '')} onClick={() => setTool('select')} aria-label="Select: one finger draws a selection box">
        <I.IconSelect />
      </button>
      <span className="sep" />
      <button className="tool note-tool" onClick={() => addNote('yellow')} aria-label="Add sticky note">
        <I.IconNote />
      </button>
      <button className="tool" onClick={() => addNote('none')} aria-label="Add text">
        <I.IconText />
      </button>
      <span className="sep" />
      <div className="pop-anchor">
        <button className={'tool' + (arrangeOpen ? ' on' : '')} onClick={() => setArrangeOpen((v) => !v)} aria-label="Arrange">
          <I.IconArrange />
        </button>
        {arrangeOpen && (
          <div className="popover up">
            <div className="pop-title">Arrange {store.get().selection.length > 1 ? 'selection' : 'everything'}</div>
            <button onClick={() => arr('masonry')}>Masonry</button>
            <button onClick={() => arr('grid')}>Grid</button>
            <button onClick={() => arr('rows')}>Rows</button>
          </div>
        )}
      </div>
      <button
        className={'tool' + (trayOpen ? ' on' : '')}
        onClick={() => store.set({ trayOpen: !trayOpen })}
        aria-label="Blocks not on the board"
      >
        <I.IconTray />
        {trayCount > 0 && <span className="count">{trayCount}</span>}
      </button>
    </div>
  );
}

/* ---------------- selection bar ---------------- */

function SelectionBar() {
  const selection = useStore((s) => s.selection);
  const items = useStore((s) => s.items);
  const blocks = useStore((s) => s.blocks);
  const editing = useStore((s) => s.editingId);
  if (!selection.length) return null;
  const sel = selection.map((id) => items[id]).filter(Boolean);
  const notes = sel.filter((i) => i.kind === 'note');
  const single = sel.length === 1 ? sel[0] : null;
  const block = single?.kind === 'block' ? blocks[single.blockId] : undefined;

  return (
    <div className="bar selbar" onPointerDown={(e) => e.preventDefault() /* keep the keyboard up while editing */}>
      <span className="selcount">{sel.length > 1 ? `${sel.length} selected` : single?.kind === 'note' ? 'Note' : block?.type ?? 'Block'}</span>
      {notes.length > 0 && (
        <div className="swatches">
          {COLORS.map((c) => (
            <button key={c} className={`swatch note-${c}`} aria-label={c} onClick={() => setNoteColor(c)} />
          ))}
        </div>
      )}
      {single?.kind === 'note' && !editing && (
        <button className="icon" onClick={() => startEditing(single.id)} aria-label="Edit text">
          <I.IconText />
        </button>
      )}
      {block && (
        <button className="icon" onClick={() => store.set({ detailId: single!.id })} aria-label="Details">
          <I.IconInfo />
        </button>
      )}
      <button className="icon" onClick={front} aria-label="Bring to front">
        <I.IconFront />
      </button>
      <button className="icon" onClick={back} aria-label="Send to back">
        <I.IconBackward />
      </button>
      <button className="icon" onClick={tilt} aria-label="Tilt">
        <I.IconTilt />
      </button>
      {sel.some((i) => i.kind === 'block') && (
        <button className="icon" onClick={resetSize} aria-label="Reset size">
          <I.IconReset />
        </button>
      )}
      {notes.length > 0 && (
        <button className="icon" onClick={duplicateSelection} aria-label="Duplicate">
          <I.IconDup />
        </button>
      )}
      <button className="icon danger" onClick={removeSelection} aria-label="Remove from board">
        <I.IconTrash />
      </button>
    </div>
  );
}

/* ---------------- long-press menu ---------------- */

function ContextMenu() {
  const menu = useStore((s) => s.menu);
  const items = useStore((s) => s.items);
  const blocks = useStore((s) => s.blocks);
  if (!menu?.id) return null;
  const it = items[menu.id];
  if (!it) return null;
  const block = it.kind === 'block' ? blocks[it.blockId] : undefined;
  const close = () => store.set({ menu: null });
  const run = (fn: () => void) => () => {
    fn();
    close();
  };
  const x = Math.min(menu.x, window.innerWidth - 220);
  const y = Math.min(menu.y, window.innerHeight - 320);
  return (
    <>
      <div className="scrim clear" onPointerDown={close} />
      <div className="menu" style={{ left: x, top: y }}>
        {it.kind === 'note' && <button onClick={run(() => startEditing(it.id))}>Edit text</button>}
        {block && <button onClick={run(() => store.set({ detailId: it.id }))}>Details</button>}
        {block && (
          <a href={block.arenaUrl} target="_blank" rel="noreferrer" onClick={close}>
            Open in Are.na
          </a>
        )}
        {block?.sourceUrl && (
          <a href={block.sourceUrl} target="_blank" rel="noreferrer" onClick={close}>
            Open source link
          </a>
        )}
        <hr />
        <button onClick={run(front)}>Bring to front</button>
        <button onClick={run(back)}>Send to back</button>
        <button onClick={run(selectAll)}>Select all</button>
        {it.kind === 'note' && <button onClick={run(duplicateSelection)}>Duplicate</button>}
        <hr />
        <button className="danger" onClick={run(removeSelection)}>
          {it.kind === 'block' ? 'Remove from board' : 'Delete'}
        </button>
      </div>
    </>
  );
}

/* ---------------- tray ---------------- */

function TrayThumb({ block }: { block: Block }) {
  const [start, setStart] = useState<{ x: number; y: number; id: number } | null>(null);
  return (
    <button
      className="tray-item"
      onClick={() => placeBlock(block.id)}
      onPointerDown={(e) => setStart({ x: e.clientX, y: e.clientY, id: e.pointerId })}
      onPointerMove={(e) => {
        if (!start || e.pointerId !== start.id) return;
        const dx = e.clientX - start.x;
        const dy = e.clientY - start.y;
        // A mostly-horizontal pull (toward the canvas) drags the block out;
        // vertical movement is left to the tray's native scroll.
        if (dx < -14 && Math.abs(dx) > Math.abs(dy) * 1.2) {
          setStart(null);
          (e.currentTarget as HTMLElement).releasePointerCapture?.(e.pointerId);
          startExternalDrag(block.id, e);
        }
      }}
      onPointerUp={() => setStart(null)}
      onPointerCancel={() => setStart(null)}
    >
      {block.image ? (
        <img src={block.image.small} alt="" draggable={false} />
      ) : (
        <span className={'tray-text t-' + block.type.toLowerCase()}>{block.text ?? block.title ?? block.type}</span>
      )}
    </button>
  );
}

function Tray() {
  const open = useStore((s) => s.trayOpen);
  const blocks = useStore((s) => s.blocks);
  const blockOrder = useStore((s) => s.blockOrder);
  const items = useStore((s) => s.items);
  const off = useMemo(() => blockOrder.filter((id) => !items[`b${id}`]).map((id) => blocks[id]), [blockOrder, items, blocks]);
  if (!open) return null;
  return (
    <aside className="tray">
      <header>
        <div>
          <div className="t1">Off the board</div>
          <div className="t2">Tap to place · drag left onto the canvas</div>
        </div>
        <button className="icon" onClick={() => store.set({ trayOpen: false })} aria-label="Close">
          <I.IconClose />
        </button>
      </header>
      {off.length === 0 ? (
        <div className="tray-empty">Every block from this channel is on the board. Removed blocks show up here.</div>
      ) : (
        <div className="tray-grid">
          {off.map((b) => (
            <TrayThumb key={b.id} block={b} />
          ))}
        </div>
      )}
    </aside>
  );
}

/* ---------------- detail sheet ---------------- */

export function Detail() {
  const id = useStore((s) => s.detailId);
  const items = useStore((s) => s.items);
  const blocks = useStore((s) => s.blocks);
  const it = id ? items[id] : null;
  const block = it?.kind === 'block' ? blocks[it.blockId] : null;
  if (!block) return null;
  const close = () => store.set({ detailId: null });
  return (
    <div className="scrim" onPointerDown={(e) => e.target === e.currentTarget && close()}>
      <div className="detail">
        <button className="icon close" onClick={close} aria-label="Close">
          <I.IconClose />
        </button>
        <div className="detail-media">
          {block.image ? (
            <img src={block.image.large} alt={block.image.alt ?? ''} />
          ) : block.type === 'Text' ? (
            <div className="detail-text">{block.text}</div>
          ) : (
            <div className="detail-text">{block.title}</div>
          )}
        </div>
        <div className="detail-meta">
          <div className="d-type">{block.type}</div>
          {block.title && <h3>{block.title}</h3>}
          {block.user && <div className="d-user">Added by {block.user}</div>}
          {block.description && <p className="d-desc">{block.description}</p>}
          <div className="d-links">
            <a href={block.arenaUrl} target="_blank" rel="noreferrer">
              Open in Are.na <I.IconExternal width={16} height={16} />
            </a>
            {block.sourceUrl && (
              <a href={block.sourceUrl} target="_blank" rel="noreferrer">
                Source <I.IconExternal width={16} height={16} />
              </a>
            )}
            {block.attachment && (
              <a href={block.attachment.url} target="_blank" rel="noreferrer">
                {block.attachment.filename ?? 'Attachment'} <I.IconExternal width={16} height={16} />
              </a>
            )}
          </div>
        </div>
      </div>
    </div>
  );
}

/* ---------------- export sheet ---------------- */

function ExportSheet({ onClose }: { onClose: () => void }) {
  const hasSel = useStore((s) => s.selection.length > 0);
  const title = useStore((s) => s.channel?.title ?? s.slug ?? 'board');
  const [onlySel, setOnlySel] = useState(hasSel);
  const [busy, setBusy] = useState(false);
  const [result, setResult] = useState<{ url: string; blob: Blob } | null>(null);
  const [err, setErr] = useState<string | null>(null);

  useEffect(() => () => {
    if (result) URL.revokeObjectURL(result.url);
  }, [result]);

  const render = async () => {
    setBusy(true);
    setErr(null);
    const blob = await exportPng(onlySel);
    setBusy(false);
    if (!blob) return setErr('Could not render the image.');
    setResult({ blob, url: URL.createObjectURL(blob) });
  };

  const [linkMsg, setLinkMsg] = useState<string | null>(null);
  const copyLink = async () => {
    const url = await shareLink();
    if (!url) return;
    try {
      if (navigator.share && /iPad|iPhone|Macintosh/.test(navigator.userAgent) && 'ontouchend' in document) {
        await navigator.share({ url, title });
        return;
      }
      await navigator.clipboard.writeText(url);
      setLinkMsg('View-only link copied');
    } catch {
      setLinkMsg(url);
    }
  };

  const filename = `${title.replace(/[^\w-]+/g, '-').toLowerCase()}.png`;
  const share = async () => {
    if (!result) return;
    const file = new File([result.blob], filename, { type: 'image/png' });
    if (navigator.canShare?.({ files: [file] })) {
      try {
        await navigator.share({ files: [file], title });
      } catch {
        /* user cancelled */
      }
    } else {
      const a = document.createElement('a');
      a.href = result.url;
      a.download = filename;
      a.click();
    }
  };

  return (
    <div className="scrim" onPointerDown={(e) => e.target === e.currentTarget && onClose()}>
      <div className="sheet">
        <header>
          <h3>Export image</h3>
          <button className="icon" onClick={onClose} aria-label="Close">
            <I.IconClose />
          </button>
        </header>
        {!result ? (
          <>
            {hasSel && (
              <div className="seg">
                <button className={onlySel ? 'on' : ''} onClick={() => setOnlySel(true)}>
                  Selection
                </button>
                <button className={!onlySel ? 'on' : ''} onClick={() => setOnlySel(false)}>
                  Whole board
                </button>
              </div>
            )}
            <button className="primary wide" onClick={render} disabled={busy}>
              {busy ? 'Rendering…' : 'Render PNG'}
            </button>
            {err && <div className="err">{err}</div>}
            <button className="wide secondary" onClick={copyLink}>
              Copy view-only link
            </button>
            {linkMsg && <p className="hint link-msg">{linkMsg}</p>}
          </>
        ) : (
          <>
            <img className="preview" src={result.url} alt="Export preview" />
            <button className="primary wide" onClick={share}>
              Share / Save to Photos
            </button>
            <p className="hint">You can also long-press the preview to save it.</p>
          </>
        )}
      </div>
    </div>
  );
}

/* ---------------- keyboard (Magic Keyboard / Smart Keyboard) ---------------- */

function useKeys() {
  useEffect(() => {
    const onKey = (e: KeyboardEvent) => {
      const s = store.get();
      const typing = (e.target as HTMLElement)?.closest?.('input, textarea');
      if (typing) {
        if (e.key === 'Escape') stopEditing();
        return;
      }
      const mod = e.metaKey || e.ctrlKey;
      if (mod && e.key.toLowerCase() === 'z') {
        e.preventDefault();
        if (e.shiftKey) redo();
        else undo();
      } else if (mod && e.key.toLowerCase() === 'a') {
        e.preventDefault();
        selectAll();
      } else if (mod && e.key.toLowerCase() === 'd') {
        e.preventDefault();
        duplicateSelection();
      } else if (e.key === 'Backspace' || e.key === 'Delete') {
        removeSelection();
      } else if (e.key === 'Escape') {
        store.set({ selection: [], menu: null, detailId: null });
      } else if (e.key === 'Enter' && s.selection.length === 1 && s.items[s.selection[0]]?.kind === 'note') {
        e.preventDefault();
        startEditing(s.selection[0]);
      } else if (e.key === '!' || (e.shiftKey && e.key === '1')) {
        fitAll();
      } else if (e.key === '=' || e.key === '+') zoomBy(1.5);
      else if (e.key === '-') zoomBy(1 / 1.5);
      else if (e.key === '0' && e.shiftKey) zoomTo100();
      else if (e.key === 'v') store.set({ tool: 'select' });
      else if (e.key === 'h') store.set({ tool: 'move' });
      else if (e.key === 's') addNote('yellow');
      else if (e.key === 't') addNote('none');
    };
    window.addEventListener('keydown', onKey);
    return () => window.removeEventListener('keydown', onKey);
  }, []);
}

/* ---------------- board ---------------- */

export function Board() {
  const error = useStore((s) => s.error);
  const empty = useStore((s) => s.order.length === 0 && !s.loading && !!s.channel);
  const [exporting, setExporting] = useState(false);
  useKeys();

  return (
    <div className="board">
      <Canvas />
      <TopBar onExport={() => setExporting(true)} />
      <SelectionBar />
      <Tools />
      <Tray />
      <ContextMenu />
      <Detail />
      {exporting && <ExportSheet onClose={() => setExporting(false)} />}
      {error && (
        <div className="error-card">
          <div>{error}</div>
          <div className="row">
            <button onClick={closeBoard}>Back</button>
            <button className="primary" onClick={() => refresh()}>
              Retry
            </button>
          </div>
        </div>
      )}
      {empty && <div className="empty-hint">This channel is empty. Add sticky notes, or add blocks on Are.na and tap refresh.</div>}
    </div>
  );
}
