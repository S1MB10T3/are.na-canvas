import { useEffect, useMemo, useRef, useState } from 'react';
import { store, useStore } from './store';
import { attach, live } from './camera';
import { install } from './gestures';
import { Card, tierFor } from './Card';
import { Ink } from './Ink';

export function Canvas() {
  const rootRef = useRef<HTMLDivElement>(null);
  const worldRef = useRef<HTMLDivElement>(null);
  const items = useStore((s) => s.items);
  const order = useStore((s) => s.order);
  const blocks = useStore((s) => s.blocks);
  const selection = useStore((s) => s.selection);
  const editingId = useStore((s) => s.editingId);
  const camera = useStore((s) => s.camera);
  const marquee = useStore((s) => s.marquee);
  const ink = useStore((s) => s.ink);
  const [vp, setVp] = useState({ w: window.innerWidth, h: window.innerHeight });

  useEffect(() => {
    const root = rootRef.current!;
    Object.assign(live, store.get().camera);
    attach(root, worldRef.current!);
    const off = install(root);
    const ro = new ResizeObserver(() => setVp({ w: root.clientWidth, h: root.clientHeight }));
    ro.observe(root);
    return () => {
      off();
      ro.disconnect();
    };
  }, []);

  const selSet = useMemo(() => new Set(selection), [selection]);
  const dpr = Math.min(window.devicePixelRatio || 1, 3);

  // Only mount what's on (or near) screen — big channels stay smooth.
  const visible = useMemo(() => {
    const z = camera.z;
    const margin = Math.max(vp.w, vp.h) * 0.5;
    const x1 = (-camera.x - margin) / z;
    const y1 = (-camera.y - margin) / z;
    const x2 = (vp.w - camera.x + margin) / z;
    const y2 = (vp.h - camera.y + margin) / z;
    return order.filter((id) => {
      const it = items[id];
      if (!it) return false;
      if (selSet.has(id)) return true; // never unmount something being dragged
      return it.x < x2 && it.x + it.w > x1 && it.y < y2 && it.y + it.h > y1;
    });
  }, [order, items, camera, vp, selSet]);

  return (
    <div className="canvas-root" ref={rootRef}>
      <div className="world" ref={worldRef}>
        {visible.map((id) => {
          const it = items[id];
          const block = it.kind === 'block' ? blocks[it.blockId] : undefined;
          return (
            <Card
              key={id}
              item={it}
              block={block}
              selected={selSet.has(id)}
              solo={selection.length === 1 && selection[0] === id}
              editing={editingId === id}
              tier={tierFor(it.w * camera.z * dpr)}
            />
          );
        })}
        <Ink ink={ink} />
      </div>
      {marquee && (
        <div
          className="marquee"
          style={{ left: marquee.x, top: marquee.y, width: marquee.w, height: marquee.h }}
        />
      )}
    </div>
  );
}
