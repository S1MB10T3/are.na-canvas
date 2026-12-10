import SwiftUI
import Combine

enum PencilMode: String {
    /// Pencil inks (PencilKit tool picker visible). Fingers pan, zoom and move blocks.
    case draw
    /// Pencil moves blocks, draws selection boxes and Scribbles into notes. Ink is locked.
    case select
}

enum ArrangeStyle: String, CaseIterable, Identifiable {
    case masonry = "Masonry", grid = "Grid", rows = "Rows"
    var id: String { rawValue }
}

@MainActor
final class BoardModel: ObservableObject {
    // Channel
    @Published var slug: String?
    @Published var channel: ChannelInfo?
    @Published var blocks: [Int: Block] = [:]
    @Published var blockOrder: [Int] = []

    // Board
    @Published var items: [String: BoardItem] = [:]
    @Published var order: [String] = []
    @Published var known: [Int] = []
    @Published var selection: Set<String> = []
    @Published var editingNoteID: String?
    var camera: Camera?
    /// Ink loaded from disk, handed to the canvas when it appears.
    var drawingData: Data?

    // UI
    @Published var mode: PencilMode = .draw
    @Published var loading: (loaded: Int, total: Int)?
    @Published var errorMessage: String?
    @Published var detailBlock: Block?
    @Published var trayOpen = false
    @Published var canUndo = false
    @Published var canRedo = false
    @Published var zoom: Double = 1
    @Published var toast: String?

    /// Personal access token for private channels; stays on this device.
    var token: String {
        get { UserDefaults.standard.string(forKey: "arenaToken") ?? "" }
        set { UserDefaults.standard.set(newValue, forKey: "arenaToken") }
    }

    /// Set by the canvas once it is in a window. Shared with PencilKit so
    /// ink strokes and block moves live in one undo history.
    weak var undoManager: UndoManager? {
        didSet { observeUndo() }
    }
    weak var canvas: CanvasViewController?

    private var loadTask: Task<Void, Never>?
    private var saveTask: Task<Void, Never>?
    private var undoObservers: [NSObjectProtocol] = []

    var offBoardBlocks: [Block] {
        blockOrder.filter { items[BoardItem.blockItemID($0)] == nil }.compactMap { blocks[$0] }
    }

    // MARK: - Open / close

    func open(_ slug: String) {
        loadTask?.cancel()
        reset()
        self.slug = slug
        if let doc = BoardStorage.loadDoc(slug) {
            items = doc.items
            order = doc.order.filter { doc.items[$0] != nil }
            known = doc.known
            camera = doc.camera
        }
        drawingData = BoardStorage.loadDrawing(slug)
        let firstTime = items.isEmpty && known.isEmpty
        loadTask = Task { await fetch(firstLoad: firstTime) }
    }

    func close() {
        save()
        loadTask?.cancel()
        reset()
    }

    private func reset() {
        slug = nil; channel = nil; blocks = [:]; blockOrder = []
        items = [:]; order = []; known = []; selection = []; editingNoteID = nil
        camera = nil; drawingData = nil; loading = nil; errorMessage = nil
        detailBlock = nil; trayOpen = false
        undoManager?.removeAllActions()
    }

    func refresh() {
        loadTask = Task { await fetch(firstLoad: false, announce: true) }
    }

    private func fetch(firstLoad: Bool, announce: Bool = false) async {
        guard let slug else { return }
        loading = (0, channel?.count ?? 0)
        errorMessage = nil
        do {
            let api = ArenaAPI(token: token.isEmpty ? nil : token)
            let (info, fetched) = try await api.fetchChannel(slug: slug) { loaded, total in
                Task { @MainActor in self.loading = (loaded, total) }
            }
            guard self.slug == slug, !Task.isCancelled else { return }
            channel = info
            let added = merge(fetched, firstLoad: firstLoad)
            loading = nil
            BoardStorage.touchRecent(info)
            if firstLoad { canvas?.fitAll(animated: false) }
            if announce { flash(added == 0 ? "Up to date" : "\(added) new block\(added == 1 ? "" : "s") added") }
            scheduleSave()
        } catch is CancellationError {
        } catch {
            guard self.slug == slug else { return }
            loading = nil
            errorMessage = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
        }
    }

    /// New blocks get placed; blocks you removed stay in the tray.
    @discardableResult
    private func merge(_ fetched: [Block], firstLoad: Bool) -> Int {
        var map: [Int: Block] = [:]
        for b in fetched { map[b.id] = b }
        blocks = map
        blockOrder = fetched.map(\.id)
        let knownSet = Set(known)
        let fresh = fetched.filter { !knownSet.contains($0.id) }
        if !fresh.isEmpty {
            var origin = Layout.origin
            var columns: Int?
            if !firstLoad, let b = Layout.bounds(items.values.map(\.frame)) {
                origin = (b.x + b.w + Layout.gap * 4, b.y)
                columns = min(4, Int(Double(fresh.count).squareRoot().rounded(.up)))
            }
            let placed = Layout.items(for: fresh, origin: origin, columns: columns)
            for it in placed where items[it.id] == nil {
                items[it.id] = it
                order.append(it.id)
            }
        }
        known = Array(knownSet.union(fetched.map(\.id)))
        return fresh.count
    }

    // MARK: - Undo (shared with PencilKit)

    private func observeUndo() {
        for o in undoObservers { NotificationCenter.default.removeObserver(o) }
        undoObservers = []
        guard let um = undoManager else { return }
        let names: [Notification.Name] = [.NSUndoManagerDidCloseUndoGroup, .NSUndoManagerDidUndoChange, .NSUndoManagerDidRedoChange]
        for n in names {
            undoObservers.append(NotificationCenter.default.addObserver(forName: n, object: um, queue: .main) { [weak self] _ in
                Task { @MainActor in self?.refreshUndoState() }
            })
        }
        refreshUndoState()
    }

    func refreshUndoState() {
        canUndo = undoManager?.canUndo ?? false
        canRedo = undoManager?.canRedo ?? false
    }

    func undo() { undoManager?.undo(); refreshUndoState() }
    func redo() { undoManager?.redo(); refreshUndoState() }

    /// Wrap a board change so it can be undone/redone.
    func change(_ name: String, _ body: () -> Void) {
        let before = (items, order)
        body()
        registerUndo(name, restoring: before)
        scheduleSave()
    }

    private func registerUndo(_ name: String, restoring snap: ([String: BoardItem], [String])) {
        guard let um = undoManager else { return }
        um.registerUndo(withTarget: self) { model in
            let current = (model.items, model.order)
            model.items = snap.0
            model.order = snap.1
            model.selection = model.selection.filter { snap.0[$0] != nil }
            model.editingNoteID = nil
            model.registerUndo(name, restoring: current)
            model.scheduleSave()
        }
        um.setActionName(name)
        refreshUndoState()
    }

    // MARK: - Item actions

    func select(_ ids: Set<String>) {
        if selection != ids { selection = ids }
        if let e = editingNoteID, !ids.contains(e) { editingNoteID = nil }
    }

    func commitFrames(_ frames: [String: Layout.Frame], name: String = "Move") {
        change(name) {
            for (id, f) in frames {
                items[id]?.x = f.x.rounded(); items[id]?.y = f.y.rounded()
                items[id]?.w = f.w.rounded(); items[id]?.h = f.h.rounded()
            }
        }
    }

    func addNote(color: NoteColor, at center: CGPoint) {
        let size: (Double, Double) = color == .plain ? (320, 90) : (220, 220)
        let jitter = Double(order.count % 5) * 16
        let note = BoardItem(
            id: UUID().uuidString, blockId: nil, text: "", color: color,
            x: (center.x - size.0 / 2 + jitter).rounded(), y: (center.y - size.1 / 2 + jitter).rounded(),
            w: size.0, h: size.1
        )
        change(color == .plain ? "Add Text" : "Add Note") {
            items[note.id] = note
            order.append(note.id)
        }
        selection = [note.id]
        editingNoteID = note.id
    }

    func setNoteText(_ id: String, _ text: String) {
        guard items[id]?.text != text else { return }
        change("Typing") { items[id]?.text = text }
    }

    func place(blockId: Int, at center: CGPoint) {
        guard let b = blocks[blockId], items[BoardItem.blockItemID(blockId)] == nil else { return }
        let s = Layout.size(for: b)
        let it = BoardItem(id: BoardItem.blockItemID(blockId), blockId: blockId,
                           x: (center.x - s.w / 2).rounded(), y: (center.y - s.h / 2).rounded(), w: s.w, h: s.h)
        change("Place Block") {
            items[it.id] = it
            order.append(it.id)
        }
        selection = [it.id]
    }

    func removeSelection() {
        let ids = selection
        guard !ids.isEmpty else { return }
        change("Remove") {
            for id in ids { items[id] = nil }
            order.removeAll { ids.contains($0) }
        }
        selection = []
        editingNoteID = nil
    }

    func duplicateSelection() {
        let notes = selection.compactMap { items[$0] }.filter(\.isNote)
        guard !notes.isEmpty else { return }
        var copies: [BoardItem] = []
        change("Duplicate") {
            for n in notes {
                var c = n
                c.id = UUID().uuidString
                c.x += 24; c.y += 24
                items[c.id] = c
                order.append(c.id)
                copies.append(c)
            }
        }
        selection = Set(copies.map(\.id))
    }

    func bringToFront() {
        change("Bring to Front") { order = order.filter { !selection.contains($0) } + order.filter { selection.contains($0) } }
    }

    func sendToBack() {
        change("Send to Back") { order = order.filter { selection.contains($0) } + order.filter { !selection.contains($0) } }
    }

    func setColor(_ color: NoteColor) {
        change("Color") { for id in selection where items[id]?.isNote == true { items[id]?.color = color } }
    }

    func tilt() {
        change("Tilt") {
            for id in selection {
                guard let it = items[id] else { continue }
                items[id]?.rotation = it.rotation != 0 ? 0 : (Double.random(in: -4...4) * 10).rounded() / 10
            }
        }
    }

    func resetSize() {
        change("Reset Size") {
            for id in selection {
                guard let it = items[id], let bid = it.blockId, let b = blocks[bid] else { continue }
                let s = Layout.size(for: b)
                items[id]?.w = s.w; items[id]?.h = s.h
            }
        }
    }

    func arrange(_ style: ArrangeStyle) {
        let ids = selection.count > 1 ? order.filter { selection.contains($0) } : order
        let its = ids.compactMap { items[$0] }
        guard let b = Layout.bounds(its.map(\.frame)) else { return }
        let sizes = its.map { (w: $0.w, h: $0.h) }
        let origin = (x: b.x, y: b.y)
        let frames: [Layout.Frame]
        switch style {
        case .masonry: frames = Layout.masonry(sizes, origin: origin)
        case .grid: frames = Layout.grid(sizes, origin: origin)
        case .rows: frames = Layout.rows(sizes, origin: origin)
        }
        change("Arrange") {
            for (it, f) in zip(its, frames) {
                items[it.id]?.x = f.x.rounded(); items[it.id]?.y = f.y.rounded()
                items[it.id]?.w = f.w.rounded(); items[it.id]?.h = f.h.rounded()
                items[it.id]?.rotation = 0
            }
        }
        if selection.count <= 1, let nb = Layout.bounds(frames) { canvas?.zoom(to: nb, animated: true) }
    }

    func selectAll() { selection = Set(order) }

    func flash(_ text: String) {
        toast = text
        Task {
            try? await Task.sleep(nanoseconds: 1_800_000_000)
            if toast == text { toast = nil }
        }
    }

    // MARK: - Share link

    /// Builds a read-only link to this board. Ink is sampled more coarsely if the link would get very long.
    func makeShareURL() -> URL? {
        guard let slug else { return nil }
        let drawing = canvas?.canvas.drawing
        var result: URL?
        for spacing in [5.0, 10.0, 20.0] {
            let ink = drawing?.shareStrokes(spacing: spacing) ?? []
            let payload = BoardLink.payload(slug: slug, title: channel?.title, items: items, order: order, ink: ink)
            guard let data = BoardLink.encode(payload) else { return nil }
            result = BoardLink.url(data: data)
            if data.count < 30_000 { break }
        }
        return result
    }

    // MARK: - Persistence

    func drawingChanged(_ data: Data) {
        drawingData = data
        scheduleSave()
    }

    func cameraChanged(_ c: Camera) {
        camera = c
        zoom = c.zoom
        scheduleSave()
    }

    func scheduleSave() {
        saveTask?.cancel()
        saveTask = Task {
            try? await Task.sleep(nanoseconds: 500_000_000)
            guard !Task.isCancelled else { return }
            save()
        }
    }

    func save() {
        guard let slug, channel != nil || !items.isEmpty else { return }
        BoardStorage.save(BoardDoc(slug: slug, items: items, order: order, known: known, camera: camera, updatedAt: Date()))
        if let d = drawingData { BoardStorage.saveDrawing(d, slug: slug) }
    }
}
