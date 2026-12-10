# Are.na Canvas

A FigJam/Freeform-style board for [Are.na](https://www.are.na) channels, built natively for
iPad and Apple Pencil. Paste a channel link and its blocks are laid out on an infinite canvas.
Arrange them with your fingers and draw over them with the Pencil. Good for mood boards.

```
ArenaCanvas.swiftpm/   native iPad app (SwiftUI + UIKit + PencilKit). Start here.
web/                   earlier browser prototype (React), kept for reference
```

## Run it on your iPad

The app is a **Swift Playgrounds app package**, so you don't need a Mac.

1. Install **Swift Playgrounds** (free) from the App Store on the iPad.
2. Get the `ArenaCanvas.swiftpm` folder onto the iPad, for example via iCloud Drive, Files or
   AirDrop (download the repo as a zip and unzip it in Files).
3. Tap `ArenaCanvas.swiftpm` to open it in Playgrounds, then press **▶ Run**.
   Use **App Settings → Install on This iPad** to get a Home Screen app.

On a Mac: open `ArenaCanvas.swiftpm` in Xcode 15+, choose your iPad (or an iPad simulator)
and Run. Requires iPadOS 17.

## How it works with the Pencil

| Input | Draw mode (default) | Select mode |
| --- | --- | --- |
| **Apple Pencil** | Ink with the system tool picker: pens, marker, eraser, lasso, ruler. Pencil double-tap, squeeze (Pencil Pro) and hover work as in Notes | Moves cards, drags a selection box, Scribbles into notes |
| **Finger, empty canvas** | Pan; pinch to zoom | same |
| **Finger, card** | Drag (moves the whole selection; pinch with the other hand while dragging) | same |
| **Tap / double-tap** | Select / open details (blocks) or type (notes) | same |
| **Long-press card** | Native context menu: details, open in Are.na, color, front/back, tilt, remove | same |
| **Long-press empty, then drag** | Selection box | same |
| **2-finger / 3-finger tap** | Undo / redo (ink and card moves share one history) | same |

While you type in a sticky note, the Pencil writes into it with Scribble instead of inking.

Magic Keyboard: ⌘Z / ⇧⌘Z, ⌘A, ⌘D, ⌫, Esc, ⌘N new sticky, ⇧1 fit, ⌘= / ⌘- zoom; trackpad
scroll and pinch work natively.

## Features

- Loads every block in a channel (paged): images, text, links, embeds, attachments, nested channels.
- First load is laid out as masonry. **Arrange** re-lays out the selection or everything as
  masonry, grid or rows.
- **Tray** (inspector panel): blocks not on the board. Tap to place, or drag onto the canvas.
- **Refresh** adds blocks that are new on Are.na beside your layout without moving anything.
- Sticky notes in 6 colours plus plain text; resize handle, tilt, z-order.
- Images load at the Are.na rendition the zoom needs and are released when far off-screen.
- **Export** renders cards + ink to a PNG and opens the share sheet (Photos, Files, AirDrop).
- Layout and ink are saved per channel in the app's Application Support folder. Nothing is
  written back to Are.na.
- Private channels: add a personal access token on the start screen.

## Sharing a view-only link

**Share → Share View-Only Link…** makes a link anyone can open in a browser (phone, laptop,
iPad). They see your layout, notes and Pencil drawing and can pan, zoom and double-tap blocks
for details, but can't change anything.

- The board is packed into the link itself (`…#view=<data>`, compressed). Nothing is uploaded,
  and the part after `#` is never sent to the web server.
- Block images and text load live from Are.na, so the channel must be public or closed.
  For a private channel, viewers only see your notes and drawing.
- A link is a snapshot: share a new one after you change the board.
- Typical size: a few thousand characters. Heavy drawings are sampled more coarsely to keep
  links short.

The viewer is the `web/` app. Host it once with GitHub Pages: merge to `main`, then set
**Settings → Pages → Source: GitHub Actions**. The iPad app points links at
`https://s1mb10t3.github.io/are.na-canvas/` by default; change it on the start screen under
**Settings** if you host it elsewhere. The web editor can make the same links (Export →
Copy view-only link).

## Code map (`ArenaCanvas.swiftpm`)

| File | What it does |
| --- | --- |
| `Core/ArenaAPI.swift` | Are.na v3 client and wire format (Foundation only) |
| `Core/Models.swift`, `Core/Layout.swift`, `Core/BoardStorage.swift` | Data model, layouts, persistence (Foundation only) |
| `Core/BoardLink.swift`, `Canvas/InkExport.swift` | View-only link format and PencilKit stroke flattening |
| `UI/BoardModel.swift` | App state, actions, undo shared with PencilKit, autosave |
| `Canvas/CanvasViewController.swift` | `PKCanvasView` with cards in a container under the ink; all gestures, context menus, drop, export |
| `Canvas/ItemView.swift` | Card / sticky-note view |
| `UI/BoardScreen.swift` | Floating toolbars, selection bar, keyboard shortcuts |
| `UI/PickerView.swift`, `TrayView.swift`, `DetailView.swift`, `ExportView.swift` | Other screens |

## Web prototype

`web/` is the browser version and the view-only link viewer (`web/src/share.ts`, `Viewer.tsx`).
`cd web && npm install && npm run dev`.
`.github/workflows/pages.yml` deploys it to GitHub Pages from `main`.
