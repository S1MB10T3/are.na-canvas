const P = (d: string) => (props: React.SVGProps<SVGSVGElement>) => (
  <svg viewBox="0 0 24 24" width="22" height="22" fill="none" stroke="currentColor" strokeWidth="1.8"
    strokeLinecap="round" strokeLinejoin="round" aria-hidden {...props}>
    <path d={d} />
  </svg>
);

export const IconHand = P('M8 13V5.5a1.5 1.5 0 0 1 3 0V12m0-6.5V4a1.5 1.5 0 0 1 3 0v8m0-6.5a1.5 1.5 0 0 1 3 0V12m0-4.5a1.5 1.5 0 0 1 3 0V15a6 6 0 0 1-6 6h-1.6a6 6 0 0 1-4.7-2.3L4.1 14.6a1.6 1.6 0 0 1 2.4-2.1L8 14');
export const IconSelect = P('M5 3l14 7-6 1.6L10 18z');
export const IconNote = P('M5 4h14v10l-6 6H5zM13 20v-6h6');
export const IconText = P('M5 6V4h14v2M12 4v16M9 20h6');
export const IconTray = P('M4 5h16v14H4zM9 5v14');
export const IconUndo = P('M9 14L4 9l5-5M4 9h10a6 6 0 0 1 0 12h-3');
export const IconRedo = P('M15 14l5-5-5-5M20 9H10a6 6 0 0 0 0 12h3');
export const IconBack = P('M15 18l-6-6 6-6');
export const IconRefresh = P('M20 11a8 8 0 1 0-2.3 5.7M20 4v7h-7');
export const IconShare = P('M12 3v12M8 7l4-4 4 4M5 13v6a2 2 0 0 0 2 2h10a2 2 0 0 0 2-2v-6');
export const IconArrange = P('M4 4h7v9H4zM13 4h7v5h-7zM13 11h7v9h-7zM4 15h7v5H4z');
export const IconFront = P('M8 8h12v12H8zM4 16V4h12');
export const IconBackward = P('M4 4h12v12H4zM8 20h12V8');
export const IconTrash = P('M4 7h16M10 11v6M14 11v6M6 7l1 13h10l1-13M9 7V4h6v3');
export const IconDup = P('M8 8h12v12H8zM16 8V4H4v12h4');
export const IconInfo = P('M12 8h.01M11 12h1v5h1M12 21a9 9 0 1 0 0-18 9 9 0 0 0 0 18z');
export const IconExternal = P('M14 4h6v6M20 4l-9 9M18 14v5a1 1 0 0 1-1 1H5a1 1 0 0 1-1-1V7a1 1 0 0 1 1-1h5');
export const IconClose = P('M6 6l12 12M18 6L6 18');
export const IconFit = P('M4 9V4h5M15 4h5v5M20 15v5h-5M9 20H4v-5');
export const IconPlus = P('M12 5v14M5 12h14');
export const IconMinus = P('M5 12h14');
export const IconTilt = P('M7 4l13 3-3 13L4 17z');
export const IconReset = P('M4 4h16v16H4zM4 4l16 16');
export const IconSettings = P('M12 15a3 3 0 1 0 0-6 3 3 0 0 0 0 6zM19.4 15a1.7 1.7 0 0 0 .3 1.8l.1.1a2 2 0 1 1-2.8 2.8l-.1-.1a1.7 1.7 0 0 0-1.8-.3 1.7 1.7 0 0 0-1 1.5V21a2 2 0 1 1-4 0v-.1a1.7 1.7 0 0 0-1.1-1.5 1.7 1.7 0 0 0-1.8.3l-.1.1a2 2 0 1 1-2.8-2.8l.1-.1a1.7 1.7 0 0 0 .3-1.8 1.7 1.7 0 0 0-1.5-1H3a2 2 0 1 1 0-4h.1a1.7 1.7 0 0 0 1.5-1.1 1.7 1.7 0 0 0-.3-1.8l-.1-.1a2 2 0 1 1 2.8-2.8l.1.1a1.7 1.7 0 0 0 1.8.3H9a1.7 1.7 0 0 0 1-1.5V3a2 2 0 1 1 4 0v.1a1.7 1.7 0 0 0 1 1.5 1.7 1.7 0 0 0 1.8-.3l.1-.1a2 2 0 1 1 2.8 2.8l-.1.1a1.7 1.7 0 0 0-.3 1.8V9a1.7 1.7 0 0 0 1.5 1H21a2 2 0 1 1 0 4h-.1a1.7 1.7 0 0 0-1.5 1z');
