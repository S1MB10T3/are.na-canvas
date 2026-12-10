import { useEffect, useState } from 'react';
import { Canvas } from './Canvas';
import { useStore } from './store';
import { fitAll, zoomBy } from './camera';
import { zoomTo100 } from './actions';
import { Detail } from './Board';
import { exportPng } from './exportPng';
import * as I from './icons';

/** Read-only presentation of a board shared from the iPad (or web) app. */
export function Viewer() {
  const channel = useStore((s) => s.channel);
  const slug = useStore((s) => s.slug);
  const title = useStore((s) => s.sharedTitle ?? s.channel?.title ?? s.slug);
  const loading = useStore((s) => s.loading);
  const error = useStore((s) => s.error);
  const z = useStore((s) => s.camera.z);
  const [saving, setSaving] = useState(false);

  useEffect(() => {
    document.title = `${title ?? 'Board'} · Are.na Canvas`;
  }, [title]);

  useEffect(() => {
    const onKey = (e: KeyboardEvent) => {
      if (e.key === '=' || e.key === '+') zoomBy(1.5);
      else if (e.key === '-') zoomBy(1 / 1.5);
      else if (e.key === '!' || (e.shiftKey && e.key === '1')) fitAll();
      else if (e.key === '0' && e.shiftKey) zoomTo100();
    };
    window.addEventListener('keydown', onKey);
    return () => window.removeEventListener('keydown', onKey);
  }, []);

  const save = async () => {
    setSaving(true);
    const blob = await exportPng(false);
    setSaving(false);
    if (!blob) return;
    const a = document.createElement('a');
    a.href = URL.createObjectURL(blob);
    a.download = `${(title ?? 'board').replace(/[^\w-]+/g, '-').toLowerCase()}.png`;
    a.click();
    setTimeout(() => URL.revokeObjectURL(a.href), 5000);
  };

  return (
    <div className="board viewer">
      <Canvas />
      <div className="bar top-left">
        <div className="title">
          <div className="t1">{title}</div>
          <div className="t2">
            {loading
              ? `Loading blocks${loading.total ? ` ${loading.loaded} / ${loading.total}` : '…'}`
              : `View only${channel?.owner ? ` · ${channel.owner}` : ''}`}
          </div>
        </div>
        {slug && slug !== 'shared' && (
          <a className="icon" href={`https://www.are.na/channel/${slug}`} target="_blank" rel="noreferrer" aria-label="Open channel on Are.na">
            <I.IconExternal />
          </a>
        )}
      </div>
      <div className="bar top-right">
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
        <button className="icon" onClick={save} disabled={saving} aria-label="Download image">
          <I.IconShare />
        </button>
      </div>
      <div className="viewer-hint">Double-tap a block for details</div>
      <Detail />
      {error && (
        <div className="error-card">
          <div>{error}</div>
        </div>
      )}
    </div>
  );
}
