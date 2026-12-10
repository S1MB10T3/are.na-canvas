# Are.na Canvas

A FigJam-style infinite canvas for [Are.na](https://www.are.na) channels, built for the iPad.
Paste a channel link and its blocks are laid out on a board: drag, pinch, resize, tilt, add sticky
notes, then export the board as a PNG. Good for mood boards.

It runs entirely in the browser against the public [Are.na v3 API](https://www.are.na/developers/explore).
Your layouts are stored on the device (localStorage). Nothing is written back to Are.na.

## Gestures (iPad)

| Gesture | Action |
| --- | --- |
| One finger on a block | Drag it (drags the whole selection) |
| One finger on empty canvas | Pan (with the **Select** tool: draw a selection box) |
| Two fingers | Pinch to zoom, pan |
| Two-finger tap / three-finger tap | Undo / redo |
| Tap | Select. Tap empty canvas to deselect |
| Double-tap a block | Details: large image, description, links |
| Double-tap a note (or tap a selected note) | Edit its text |
| Long-press a block | Menu: open in Are.na, front/back, remove… |
| Long-press empty canvas, then drag | Selection box |
| Apple Pencil on empty canvas | Selection box (fingers are ignored while the Pencil is down) |
| Blue corner handle | Resize (images keep their aspect ratio) |

**Magic Keyboard / trackpad:** two-finger scroll pans, pinch zooms, `⌘Z` / `⇧⌘Z` undo/redo,
`⌘A` select all, `⌫` remove, `⌘D` duplicate notes, `S` sticky, `T` text, `V`/`H` select/hand,
`⇧1` zoom to fit, `+`/`-` zoom.

## Features

- Loads every block in a channel (paged, 100 at a time), including images, text, links,
  embeds, attachments and nested channels.
- Places the first load as a masonry layout. **Arrange** re-lays out the selection or the whole
  board as masonry, grid or justified rows.
- **Tray:** blocks you remove from the board go here. Tap one to place it, or drag it left onto
  the canvas.
- **Refresh** pulls new blocks from Are.na and places them beside your layout without
  touching what you arranged.
- Sticky notes in 6 colours plus free text.
- Loads images at the resolution the zoom needs (Are.na's 400/800/1200/1800px renditions), and
  only mounts cards near the viewport, so large channels stay smooth.
- **Export:** renders the board or the selection to a PNG, then opens the iPad share sheet
  (Save Image / AirDrop / Files).
- Private channels: add a personal access token from the start screen. It stays on the device.
- Installable: in Safari, tap **Share → Add to Home Screen** to get a full-screen app.
  The open channel is kept in the URL (`#/channel-slug`).

## Run it

```bash
npm install
npm run dev        # serves on your LAN; open http://<your-computer-ip>:5173 on the iPad
npm run build      # static build in dist/
```

### Hosting

`.github/workflows/pages.yml` builds and deploys to GitHub Pages on every push to `main`
(and on manual runs). Enable it once under **Settings → Pages → Source: GitHub Actions**.
The build uses relative paths, so any static host works too.

## Code map

| File | What it does |
| --- | --- |
| `src/arena.ts` | Are.na v3 client: fetches and normalizes channels and blocks |
| `src/store.ts` | App state (tiny external store), undo/redo, localStorage persistence |
| `src/camera.ts` | Pan/zoom camera; writes straight to the DOM while gestures run |
| `src/gestures.ts` | Pointer state machine for touch, Pencil, trackpad and mouse |
| `src/Canvas.tsx`, `src/Card.tsx` | World layer, culling, block and note rendering |
| `src/Board.tsx` | Toolbars, selection bar, long-press menu, tray, details, export sheet |
| `src/layout.ts` | Masonry, grid and rows layouts |
| `src/exportPng.ts` | Draws the board to a `<canvas>` for export |
