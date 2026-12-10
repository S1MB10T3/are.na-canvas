import SwiftUI

struct ExportedImage: Identifiable {
    let id = UUID()
    let image: UIImage
    let url: URL
}

/// Floating chrome around the canvas. The left rail leaves the bottom edge to
/// PencilKit's tool picker, which docks there in Draw mode.
@MainActor
struct BoardScreen: View {
    @ObservedObject var model: BoardModel
    @State private var exported: ExportedImage?
    @State private var exportingSelection = false
    @State private var rendering = false
    @State private var sharedLink: SharedLink?

    var body: some View {
        ZStack {
            CanvasRepresentable(model: model)
                .ignoresSafeArea()

            VStack(spacing: 10) {
                HStack(alignment: .top) {
                    titleBar
                    Spacer(minLength: 12)
                    controls
                }
                if !model.selection.isEmpty {
                    SelectionBar(model: model)
                        .transition(.move(edge: .top).combined(with: .opacity))
                }
                Spacer()
            }
            .padding(12)

            HStack {
                toolRail
                Spacer()
            }
            .padding(.leading, 12)

            if let toast = model.toast {
                VStack {
                    Text(toast)
                        .font(.callout.weight(.medium))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 14).padding(.vertical, 10)
                        .background(.black, in: Capsule())
                        .padding(.top, 76)
                    Spacer()
                }
                .transition(.opacity)
            }

            if let error = model.errorMessage {
                VStack(alignment: .leading, spacing: 16) {
                    Text(error)
                    HStack {
                        Spacer()
                        Button("Back") { model.close() }
                        Button("Retry") { model.refresh() }.buttonStyle(.borderedProminent).tint(.black)
                    }
                }
                .padding(20)
                .frame(maxWidth: 420)
                .background(.white, in: RoundedRectangle(cornerRadius: 16))
                .shadow(color: .black.opacity(0.15), radius: 20, y: 8)
            }
        }
        .animation(.snappy(duration: 0.2), value: model.selection.isEmpty)
        .animation(.easeOut(duration: 0.2), value: model.toast)
        .inspector(isPresented: $model.trayOpen) {
            TrayView(model: model)
                .inspectorColumnWidth(min: 260, ideal: 320, max: 440)
        }
        .sheet(item: $model.detailBlock) { block in
            DetailView(block: block)
        }
        .sheet(item: $exported) { e in
            ExportView(exported: e)
        }
        .sheet(item: $sharedLink) { link in
            ShareLinkView(link: link)
        }
        .background { keyboardShortcuts }
    }

    // MARK: Top bars

    private var titleBar: some View {
        HStack(spacing: 4) {
            BarButton("chevron.left", "All Boards") { model.close() }
            VStack(alignment: .leading, spacing: 1) {
                Text(model.channel?.title ?? model.slug ?? "")
                    .font(.headline).lineLimit(1)
                Group {
                    if let l = model.loading {
                        Text("Loading \(l.loaded)\(l.total > 0 ? " / \(l.total)" : "")…")
                    } else if let c = model.channel {
                        Text([c.owner, "\(c.count) blocks"].compactMap { $0 }.joined(separator: " · "))
                    }
                }
                .font(.caption).foregroundStyle(.secondary).lineLimit(1)
            }
            .padding(.horizontal, 4)
            .frame(maxWidth: 300, alignment: .leading)
            BarButton("arrow.clockwise", "Pull New Blocks from Are.na") { model.refresh() }
                .disabled(model.loading != nil)
        }
        .padding(5)
        .glassPanel()
    }

    private var controls: some View {
        HStack(spacing: 2) {
            BarButton("arrow.uturn.backward", "Undo") { model.undo() }.disabled(!model.canUndo)
            BarButton("arrow.uturn.forward", "Redo") { model.redo() }.disabled(!model.canRedo)
            Divider().frame(height: 24).padding(.horizontal, 4)
            BarButton("minus.magnifyingglass", "Zoom Out") { model.canvas?.zoom(by: 1 / 1.5) }
            Button { model.canvas?.zoomTo100() } label: {
                Text("\(Int((model.zoom * 100).rounded()))%")
                    .font(.footnote.monospacedDigit())
                    .frame(minWidth: 52, minHeight: 44)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Zoom to 100%")
            BarButton("plus.magnifyingglass", "Zoom In") { model.canvas?.zoom(by: 1.5) }
            BarButton("arrow.up.left.and.arrow.down.right", "Zoom to Fit") { model.canvas?.fitAll(animated: true) }
            Divider().frame(height: 24).padding(.horizontal, 4)
            Menu {
                Button {
                    if let url = model.makeShareURL() {
                        sharedLink = SharedLink(url: url, isPrivateChannel: model.channel?.visibility == "private")
                    } else {
                        model.flash("Couldn't make a link")
                    }
                } label: {
                    Label("Share View-Only Link…", systemImage: "link")
                }
                Section("Export Image") {
                    Button("Whole Board") { export(selectionOnly: false) }
                    Button("Selection") { export(selectionOnly: true) }.disabled(model.selection.isEmpty)
                }
            } label: {
                Group {
                    if rendering { ProgressView() } else { Image(systemName: "square.and.arrow.up") }
                }
                .font(.system(size: 19))
                .frame(width: 44, height: 44)
            }
            .accessibilityLabel("Share")
        }
        .padding(5)
        .glassPanel()
    }

    // MARK: Left rail

    private var toolRail: some View {
        VStack(spacing: 4) {
            RailToggle(symbol: "pencil.tip", label: "Draw: Pencil inks", on: model.mode == .draw) {
                model.mode = .draw
            }
            RailToggle(symbol: "lasso", label: "Select: Pencil moves and selects", on: model.mode == .select) {
                model.mode = .select
            }
            Divider().frame(width: 28).padding(.vertical, 4)
            BarButton("note.text", "Add Sticky Note") { addNote(.yellow) }
                .foregroundStyle(Color(red: 0.7, green: 0.53, blue: 0))
            BarButton("textformat", "Add Text") { addNote(.plain) }
            Menu {
                Section(model.selection.count > 1 ? "Arrange Selection" : "Arrange Everything") {
                    ForEach(ArrangeStyle.allCases) { s in
                        Button(s.rawValue) { model.arrange(s) }
                    }
                }
            } label: {
                Image(systemName: "square.grid.2x2").font(.system(size: 19)).frame(width: 44, height: 44)
            }
            .accessibilityLabel("Arrange")
            Button { model.trayOpen.toggle() } label: {
                Image(systemName: "sidebar.right")
                    .font(.system(size: 19))
                    .frame(width: 44, height: 44)
                    .overlay(alignment: .topTrailing) {
                        let n = model.offBoardBlocks.count
                        if n > 0 {
                            Text("\(n)")
                                .font(.caption2.weight(.bold))
                                .foregroundStyle(.white)
                                .padding(.horizontal, 5).frame(minWidth: 18, minHeight: 18)
                                .background(.blue, in: Capsule())
                        }
                    }
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Blocks Off the Board")
        }
        .padding(5)
        .glassPanel()
    }

    // MARK: Actions

    private func addNote(_ color: NoteColor) {
        guard let c = model.canvas?.viewCenter() else { return }
        model.addNote(color: color, at: c)
    }

    private func export(selectionOnly: Bool) {
        guard let canvas = model.canvas, !rendering else { return }
        rendering = true
        Task { @MainActor in
            defer { rendering = false }
            guard let image = await canvas.renderImage(selectionOnly: selectionOnly),
                  let data = image.pngData() else {
                model.flash("Nothing to export")
                return
            }
            let name = (model.channel?.title ?? model.slug ?? "board")
                .components(separatedBy: CharacterSet.alphanumerics.inverted).filter { !$0.isEmpty }.joined(separator: "-")
            let url = FileManager.default.temporaryDirectory.appendingPathComponent("\(name).png")
            try? data.write(to: url)
            exported = ExportedImage(image: image, url: url)
        }
    }

    /// Magic Keyboard shortcuts.
    private var keyboardShortcuts: some View {
        Group {
            Button("Undo") { model.undo() }.keyboardShortcut("z", modifiers: .command)
            Button("Redo") { model.redo() }.keyboardShortcut("z", modifiers: [.command, .shift])
            Button("Select All") { model.selectAll() }.keyboardShortcut("a", modifiers: .command)
            Button("Duplicate") { model.duplicateSelection() }.keyboardShortcut("d", modifiers: .command)
            Button("Remove") { model.removeSelection() }.keyboardShortcut(.delete, modifiers: [])
            Button("Deselect") { model.select([]); model.editingNoteID = nil }.keyboardShortcut(.escape, modifiers: [])
            Button("Fit") { model.canvas?.fitAll(animated: true) }.keyboardShortcut("1", modifiers: .shift)
            Button("Zoom In") { model.canvas?.zoom(by: 1.5) }.keyboardShortcut("=", modifiers: .command)
            Button("Zoom Out") { model.canvas?.zoom(by: 1 / 1.5) }.keyboardShortcut("-", modifiers: .command)
            Button("Sticky") { addNote(.yellow) }.keyboardShortcut("n", modifiers: .command)
        }
        .opacity(0)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

// MARK: - Selection bar

@MainActor
struct SelectionBar: View {
    @ObservedObject var model: BoardModel

    var body: some View {
        let sel = model.selection.compactMap { model.items[$0] }
        let notes = sel.filter(\.isNote)
        let single = sel.count == 1 ? sel.first : nil
        let block = single?.blockId.flatMap { model.blocks[$0] }
        HStack(spacing: 2) {
            Text(sel.count > 1 ? "\(sel.count) selected" : single?.isNote == true ? "Note" : block?.type.rawValue ?? "Block")
                .font(.subheadline.weight(.semibold))
                .padding(.horizontal, 10)
            if !notes.isEmpty {
                HStack(spacing: 6) {
                    ForEach(NoteColor.allCases, id: \.self) { c in
                        Button { model.setColor(c) } label: {
                            Circle()
                                .fill(c == .plain ? Color.white : Color(uiColor: c.uiColor))
                                .overlay(Circle().stroke(Color.black.opacity(0.15)))
                                .overlay {
                                    if c == .plain { Image(systemName: "slash.circle").foregroundStyle(.red.opacity(0.7)) }
                                }
                                .frame(width: 28, height: 28)
                                .frame(width: 36, height: 44)
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(c == .plain ? "No background" : c.rawValue)
                    }
                }
                .padding(.horizontal, 4)
            }
            if let single, single.isNote, model.editingNoteID != single.id {
                BarButton("character.cursor.ibeam", "Edit Text") { model.editingNoteID = single.id }
            }
            if let block {
                BarButton("info.circle", "Details") { model.detailBlock = block }
            }
            BarButton("square.3.layers.3d.top.filled", "Bring to Front") { model.bringToFront() }
            BarButton("square.3.layers.3d.bottom.filled", "Send to Back") { model.sendToBack() }
            BarButton("rotate.right", "Tilt") { model.tilt() }
            if sel.contains(where: { !$0.isNote }) {
                BarButton("arrow.counterclockwise", "Reset Size") { model.resetSize() }
            }
            if !notes.isEmpty {
                BarButton("plus.square.on.square", "Duplicate") { model.duplicateSelection() }
            }
            BarButton("trash", "Remove from Board") { model.removeSelection() }
                .foregroundStyle(.red)
        }
        .padding(5)
        .glassPanel()
    }
}

// MARK: - Small components

struct BarButton: View {
    let symbol: String
    let label: String
    let action: () -> Void

    init(_ symbol: String, _ label: String, action: @escaping () -> Void) {
        self.symbol = symbol
        self.label = label
        self.action = action
    }

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 19))
                .frame(width: 44, height: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
        .hoverEffect(.highlight)
    }
}

struct RailToggle: View {
    let symbol: String
    let label: String
    let on: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 19))
                .foregroundStyle(on ? Color.white : Color.primary)
                .frame(width: 44, height: 44)
                .background(on ? Color.black : Color.clear, in: RoundedRectangle(cornerRadius: 10))
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
        .accessibilityAddTraits(on ? .isSelected : [])
    }
}

extension View {
    func glassPanel() -> some View {
        background(.regularMaterial, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            .shadow(color: .black.opacity(0.1), radius: 12, y: 4)
    }
}
