import { memo } from 'react';
import type { InkStroke } from './types';

/** Pencil ink from the iPad, drawn as SVG in world coordinates (above the cards). */
export const INK_OPACITY: Record<string, number> = { marker: 0.45, watercolor: 0.5, pencil: 0.75, crayon: 0.8 };

export function strokePath(pts: number[]) {
  if (pts.length < 2) return '';
  let d = `M${pts[0]} ${pts[1]}`;
  if (pts.length === 2) return d + 'h0.01'; // a dot
  for (let i = 2; i + 1 < pts.length; i += 2) d += `L${pts[i]} ${pts[i + 1]}`;
  return d;
}

export const Ink = memo(function Ink({ ink }: { ink: InkStroke[] }) {
  if (!ink.length) return null;
  return (
    <svg className="ink" width="1" height="1" aria-hidden>
      {ink.map((s, i) => (
        <path
          key={i}
          d={strokePath(s.pts)}
          stroke={s.color}
          strokeWidth={s.width}
          strokeOpacity={INK_OPACITY[s.kind] ?? 1}
          strokeLinecap={s.kind === 'marker' ? 'square' : 'round'}
          strokeLinejoin="round"
          fill="none"
        />
      ))}
    </svg>
  );
});
