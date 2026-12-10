import UIKit
import PencilKit
import UniformTypeIdentifiers

/// PKCanvasView that lets cards (living in a container under the ink) take touches.
/// PencilKit's drawing recognizer sits on the canvas view itself, so Pencil
/// strokes that start on a card still reach it; finger gestures on a card go to the card.
final class BoardCanvasView: PKCanvasView {
    weak var itemsContainer: UIView?

    override func hitTest(_ point: CGPoint, with event: UIEvent?) -> UIView? {
        if let c = itemsContainer, c.isUserInteractionEnabled {
            let p = convert(point, to: c)
            if let hit = c.hitTest(p, with: event), hit !== c { return hit }
        }
        return super.hitTest(point, with: event)
    }
}

/// The board: PencilKit ink on top, Are.na cards and notes underneath.
///
/// Fingers:  pan / pinch the board · drag cards · tap select · long-press for the menu
///           · long-press empty space then drag to select · 2-finger tap undo · 3-finger tap redo
/// Pencil:   Draw mode → ink with the system tool picker (double-tap / squeeze handled by PencilKit)
///           Select mode → move cards, drag a selection box, Scribble into notes
@MainActor
final class CanvasViewController: UIViewController, PKCanvasViewDelegate, UIGestureRecognizerDelegate,
    UIContextMenuInteractionDelegate, UIDropInteractionDelegate {

    static let worldSize = CGSize(width: 24000, height: 24000)

    let model: BoardModel
    let canvas = BoardCanvasView()
    let container = UIView()
    private let dots = DotGridView()
    private let marqueeView = UIView()
    private let toolPicker = PKToolPicker()

    private var views: [String: ItemView] = [:]
    private var lastOrder: [String] = []
    private var didApplyCamera = false

    // Gesture state
    private var active: Set<String> = []          // cards whose geometry a gesture currently owns
    private var dragOrigins: [String: CGPoint] = [:]
    private var dragStart: CGPoint = .zero
    private weak var dragGesture: UIPanGestureRecognizer?
    private var edgeLink: CADisplayLink?
    private var resizeOrig: BoardItem?
    private var resizeStart: CGPoint = .zero
    private var resizeFrame: Layout.Frame?
    private var marqueeStart: CGPoint?
    private var lastVisibleUpdate: CFTimeInterval = 0

    private lazy var deselectTap = UITapGestureRecognizer(target: self, action: #selector(tapCanvas))
    private lazy var undoTap = UITapGestureRecognizer(target: self, action: #selector(twoFingerTap))
    private lazy var redoTap = UITapGestureRecognizer(target: self, action: #selector(threeFingerTap))
    private lazy var fingerMarquee = UILongPressGestureRecognizer(target: self, action: #selector(handleMarquee(_:)))
    private lazy var pencilMarquee = UIPanGestureRecognizer(target: self, action: #selector(handleMarquee(_:)))

    init(model: BoardModel) {
        self.model = model
        super.init(nibName: nil, bundle: nil)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    private var currentZoom: CGFloat { canvas.zoomScale }

    // MARK: - Setup

    override func viewDidLoad() {
        super.viewDidLoad()
        overrideUserInterfaceStyle = .light // keep black ink black
        view.backgroundColor = UIColor(red: 0.957, green: 0.957, blue: 0.949, alpha: 1)

        dots.frame = view.bounds
        dots.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        view.addSubview(dots)

        canvas.frame = view.bounds
        canvas.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        canvas.backgroundColor = .clear
        canvas.isOpaque = false
        canvas.drawingPolicy = .pencilOnly
        canvas.delegate = self
        canvas.minimumZoomScale = 0.05
        canvas.maximumZoomScale = 6
        canvas.bouncesZoom = true
        canvas.alwaysBounceVertical = true
        canvas.alwaysBounceHorizontal = true
        canvas.showsVerticalScrollIndicator = false
        canvas.showsHorizontalScrollIndicator = false
        canvas.contentInsetAdjustmentBehavior = .never
        canvas.tool = PKInkingTool(.pen, color: .black, width: 4)
        view.addSubview(canvas)

        // Cards live in a world-sized container *under* the ink, scaled with the canvas zoom.
        container.frame = CGRect(origin: .zero, size: Self.worldSize)
        container.layer.anchorPoint = .zero
        container.layer.position = .zero
        container.backgroundColor = .clear
        canvas.insertSubview(container, at: 0)
        canvas.itemsContainer = container
        canvas.zoomScale = 1
        canvas.contentSize = Self.worldSize

        if let data = model.drawingData, let drawing = try? PKDrawing(data: data) {
            canvas.drawing = drawing
        }

        marqueeView.isHidden = true
        marqueeView.isUserInteractionEnabled = false
        marqueeView.backgroundColor = UIColor.systemBlue.withAlphaComponent(0.08)
        marqueeView.layer.borderColor = UIColor.systemBlue.cgColor
        marqueeView.layer.borderWidth = 1
        view.addSubview(marqueeView)

        let fingerTypes = [NSNumber(value: UITouch.TouchType.direct.rawValue),
                           NSNumber(value: UITouch.TouchType.indirectPointer.rawValue)]
        deselectTap.allowedTouchTypes = fingerTypes
        deselectTap.delegate = self
        undoTap.numberOfTouchesRequired = 2
        undoTap.allowedTouchTypes = [NSNumber(value: UITouch.TouchType.direct.rawValue)]
        redoTap.numberOfTouchesRequired = 3
        redoTap.allowedTouchTypes = [NSNumber(value: UITouch.TouchType.direct.rawValue)]
        fingerMarquee.minimumPressDuration = 0.35
        fingerMarquee.allowedTouchTypes = [NSNumber(value: UITouch.TouchType.direct.rawValue)]
        fingerMarquee.delegate = self
        pencilMarquee.allowedTouchTypes = [NSNumber(value: UITouch.TouchType.pencil.rawValue)]
        pencilMarquee.maximumNumberOfTouches = 1
        pencilMarquee.delegate = self
        for g in [deselectTap, undoTap, redoTap, fingerMarquee, pencilMarquee] as [UIGestureRecognizer] {
            canvas.addGestureRecognizer(g)
        }

        view.addInteraction(UIDropInteraction(delegate: self))
        toolPicker.addObserver(canvas)
        sync()
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        model.undoManager = canvas.undoManager
        if !didApplyCamera {
            didApplyCamera = true
            applySavedCamera()
        }
        updateMode()
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        updateDots()
    }

    private func applySavedCamera() {
        if let c = model.camera {
            canvas.zoomScale = c.zoom
            canvas.contentOffset = CGPoint(x: c.offsetX, y: c.offsetY)
        } else if !model.items.isEmpty {
            fitAll(animated: false)
        } else {
            // Still loading: look at where the first layout will appear.
            canvas.zoomScale = 0.3
            canvas.contentOffset = CGPoint(x: Layout.origin.x * 0.3 - 80, y: Layout.origin.y * 0.3 - 120)
        }
        zoomChanged()
    }

    // MARK: - Model → views

    func sync() {
        guard isViewLoaded else { return }
        let items = model.items
        for (id, v) in views where items[id] == nil {
            if v.isEditingText { v.endEditingText() }
            v.removeFromSuperview()
            views[id] = nil
        }
        let soloID = model.selection.count == 1 ? model.selection.first : nil
        for id in model.order {
            guard let item = items[id] else { continue }
            let v = views[id] ?? makeItemView(id)
            v.configure(item: item, block: item.blockId.flatMap { model.blocks[$0] }, positionLocked: active.contains(id))
            v.isSelectedItem = model.selection.contains(id)
            v.showsHandle = soloID == id && model.editingNoteID != id
            if model.editingNoteID == id { v.beginEditingText() }
            else if v.isEditingText { v.endEditingText() }
        }
        // PencilKit adds its own views lazily; keep the cards under the ink.
        if canvas.subviews.first !== container { canvas.sendSubviewToBack(container) }
        if model.order != lastOrder {
            for id in model.order { if let v = views[id] { container.bringSubviewToFront(v) } }
            lastOrder = model.order
        }
        updateMode()
        updateVisible()
    }

    private func makeItemView(_ id: String) -> ItemView {
        let v = ItemView(id: id)
        v.setZoom(currentZoom)

        let pan = UIPanGestureRecognizer(target: self, action: #selector(handleItemPan(_:)))
        pan.maximumNumberOfTouches = 1
        pan.delegate = self
        v.addGestureRecognizer(pan)

        let tap = UITapGestureRecognizer(target: self, action: #selector(handleItemTap(_:)))
        tap.delegate = self
        v.addGestureRecognizer(tap)

        let doubleTap = UITapGestureRecognizer(target: self, action: #selector(handleItemDoubleTap(_:)))
        doubleTap.numberOfTapsRequired = 2
        doubleTap.delegate = self
        v.addGestureRecognizer(doubleTap)

        let resize = UIPanGestureRecognizer(target: self, action: #selector(handleResize(_:)))
        resize.maximumNumberOfTouches = 1
        resize.delegate = self
        v.handle.addGestureRecognizer(resize)

        v.addInteraction(UIContextMenuInteraction(delegate: self))

        v.onTextCommit = { [weak self] text in
            // Defer: this can fire while SwiftUI is updating the view.
            DispatchQueue.main.async { self?.model.setNoteText(id, text) }
        }
        v.onEditingEnded = { [weak self] in
            DispatchQueue.main.async {
                guard let self, self.model.editingNoteID == id else { return }
                self.model.editingNoteID = nil
            }
        }
        container.addSubview(v)
        views[id] = v
        applyTouchTypes(to: v)
        return v
    }

    /// Pencil drives cards only in Select mode; in Draw mode it always inks.
    private func applyTouchTypes(to v: ItemView) {
        var types = [NSNumber(value: UITouch.TouchType.direct.rawValue),
                     NSNumber(value: UITouch.TouchType.indirectPointer.rawValue)]
        if model.mode == .select { types.append(NSNumber(value: UITouch.TouchType.pencil.rawValue)) }
        for g in (v.gestureRecognizers ?? []) + (v.handle.gestureRecognizers ?? []) {
            g.allowedTouchTypes = types
        }
    }

    private var appliedMode: PencilMode?
    private var appliedEditing = false

    private func updateMode() {
        let editing = model.editingNoteID != nil
        guard appliedMode != model.mode || appliedEditing != editing else { return }
        appliedMode = model.mode
        appliedEditing = editing
        // While a note is being edited the Pencil Scribbles into it instead of inking.
        canvas.drawingGestureRecognizer.isEnabled = model.mode == .draw && !editing
        views.values.forEach(applyTouchTypes)
        let showPicker = model.mode == .draw && !editing
        toolPicker.setVisible(showPicker, forFirstResponder: canvas)
        if showPicker, view.window != nil { canvas.becomeFirstResponder() }
    }

    // MARK: - Camera

    func scrollViewDidZoom(_ scrollView: UIScrollView) { zoomChanged() }

    func scrollViewDidScroll(_ scrollView: UIScrollView) {
        updateDots()
        let now = CACurrentMediaTime()
        if now - lastVisibleUpdate > 0.15 { updateVisible() }
    }

    func scrollViewDidEndZooming(_ scrollView: UIScrollView, with view: UIView?, atScale scale: CGFloat) {
        cameraSettled()
    }

    func scrollViewDidEndDragging(_ scrollView: UIScrollView, willDecelerate decelerate: Bool) {
        if !decelerate { cameraSettled() }
    }

    func scrollViewDidEndDecelerating(_ scrollView: UIScrollView) { cameraSettled() }
    func scrollViewDidEndScrollingAnimation(_ scrollView: UIScrollView) { cameraSettled() }

    private func zoomChanged() {
        container.transform = CGAffineTransform(scaleX: currentZoom, y: currentZoom)
        // Only selected cards show zoom-dependent chrome; keep those crisp live.
        for id in model.selection { views[id]?.setZoom(currentZoom) }
        updateDots()
    }

    private func cameraSettled() {
        let z = currentZoom
        for v in views.values { v.setZoom(z) }
        let scale = min(max(1, (view.window?.screen.scale ?? 2) * z), 6)
        for v in visibleViews(margin: 0) { v.setTextScale(scale) }
        updateVisible()
        model.cameraChanged(Camera(offsetX: canvas.contentOffset.x, offsetY: canvas.contentOffset.y, zoom: z))
    }

    private func updateDots() {
        dots.update(offset: canvas.contentOffset, zoom: currentZoom)
    }

    /// World rect currently on screen.
    var visibleWorldRect: CGRect { canvas.convert(canvas.bounds, to: container) }

    func viewCenter() -> CGPoint {
        let r = visibleWorldRect
        return CGPoint(x: r.midX, y: r.midY)
    }

    private func visibleViews(margin: CGFloat) -> [ItemView] {
        let r = visibleWorldRect
        let m = max(r.width, r.height) * margin
        let area = r.insetBy(dx: -m, dy: -m)
        return views.values.filter { $0.frame.intersects(area) }
    }

    /// Load sharper images for what's on screen; release bitmaps far away.
    private func updateVisible() {
        lastVisibleUpdate = CACurrentMediaTime()
        let r = visibleWorldRect
        let near = r.insetBy(dx: -r.width * 0.5, dy: -r.height * 0.5)
        let far = r.insetBy(dx: -r.width * 3, dy: -r.height * 3)
        let px = Double(currentZoom * (view.window?.screen.scale ?? 2))
        for v in views.values {
            let f = v.frame
            if f.intersects(near) {
                v.loadImage(pixels: Double(v.bounds.width) * px)
            } else if !f.intersects(far) {
                v.unloadImage()
            }
        }
    }

    func fitAll(animated: Bool) {
        let ids = model.selection.isEmpty ? model.order : model.order.filter { model.selection.contains($0) }
        var rect = Layout.bounds(ids.compactMap { model.items[$0]?.frame }).map {
            CGRect(x: $0.x, y: $0.y, width: $0.w, height: $0.h)
        }
        if model.selection.isEmpty, !canvas.drawing.strokes.isEmpty {
            let ink = canvas.drawing.bounds
            rect = rect.map { $0.union(ink) } ?? ink
        }
        guard let r = rect else { return }
        zoom(to: Layout.Frame(x: r.minX, y: r.minY, w: r.width, h: r.height), animated: animated)
    }

    func zoom(to f: Layout.Frame, animated: Bool) {
        let vb = canvas.bounds.size
        guard vb.width > 0, vb.height > 0 else { return }
        // Leave room for the floating toolbars.
        let pad = UIEdgeInsets(top: 100, left: 96, bottom: 110, right: 48)
        let aw = vb.width - pad.left - pad.right
        let ah = vb.height - pad.top - pad.bottom
        let z = min(max(min(aw / CGFloat(max(f.w, 1)), ah / CGFloat(max(f.h, 1)), 1.5), canvas.minimumZoomScale), canvas.maximumZoomScale)
        let cx = CGFloat(f.x + f.w / 2) * z
        let cy = CGFloat(f.y + f.h / 2) * z
        let offset = CGPoint(x: cx - pad.left - aw / 2, y: cy - pad.top - ah / 2)
        let apply = {
            self.canvas.zoomScale = z
            self.canvas.contentOffset = offset
            self.zoomChanged()
        }
        if animated {
            UIView.animate(withDuration: 0.35, delay: 0, options: [.curveEaseOut, .allowUserInteraction], animations: apply) { _ in
                self.cameraSettled()
            }
        } else {
            apply()
            cameraSettled()
        }
    }

    func zoom(by factor: CGFloat) {
        let c = viewCenter()
        let z = min(max(currentZoom * factor, canvas.minimumZoomScale), canvas.maximumZoomScale)
        let vb = canvas.bounds.size
        UIView.animate(withDuration: 0.25, delay: 0, options: [.curveEaseOut], animations: {
            self.canvas.zoomScale = z
            self.canvas.contentOffset = CGPoint(x: c.x * z - vb.width / 2, y: c.y * z - vb.height / 2)
            self.zoomChanged()
        }) { _ in self.cameraSettled() }
    }

    func zoomTo100() { zoom(by: 1 / currentZoom) }

    // MARK: - Ink

    func canvasViewDrawingDidChange(_ canvasView: PKCanvasView) {
        if canvas.subviews.first !== container { canvas.sendSubviewToBack(container) }
        model.drawingChanged(canvasView.drawing.dataRepresentation())
    }

    // MARK: - Gesture routing

    private func itemView(for touch: UITouch) -> ItemView? {
        var v = touch.view
        while let cur = v, cur !== canvas {
            if let iv = cur as? ItemView { return iv }
            v = cur.superview
        }
        return nil
    }

    func gestureRecognizer(_ g: UIGestureRecognizer, shouldReceive touch: UITouch) -> Bool {
        let onItem = itemView(for: touch) != nil
        if g === deselectTap || g === fingerMarquee || g === pencilMarquee {
            if g === pencilMarquee && model.mode != .select { return false }
            return !onItem
        }
        // A card's own pan shouldn't start from its resize handle.
        if let iv = g.view as? ItemView, g is UIPanGestureRecognizer {
            var v = touch.view
            while let cur = v, cur !== iv {
                if cur === iv.handle { return false }
                v = cur.superview
            }
        }
        // While a note is being edited, let its text view handle touches.
        if let iv = g.view as? ItemView, iv.isEditingText { return false }
        return true
    }

    func gestureRecognizer(_ g: UIGestureRecognizer, shouldBeRequiredToFailBy other: UIGestureRecognizer) -> Bool {
        // A finger on a card moves the card, never the board.
        if g.view is ItemView || g.view?.superview is ItemView, g is UIPanGestureRecognizer {
            return other === canvas.panGestureRecognizer
        }
        if g === pencilMarquee { return other === canvas.panGestureRecognizer }
        return false
    }

    func gestureRecognizer(_ g: UIGestureRecognizer, shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer) -> Bool {
        // Pinch the board with the other hand while dragging a card.
        if g.view is ItemView || g.view?.superview is ItemView {
            return other === canvas.pinchGestureRecognizer
        }
        return false
    }

    // MARK: - Card gestures

    @objc private func handleItemTap(_ g: UITapGestureRecognizer) {
        guard let v = g.view as? ItemView, let item = model.items[v.id] else { return }
        let additive = g.modifierFlags.contains(.shift) || g.modifierFlags.contains(.command)
        if additive {
            var s = model.selection
            if s.contains(v.id) { s.remove(v.id) } else { s.insert(v.id) }
            model.select(s)
        } else if model.selection == [v.id], item.isNote {
            model.editingNoteID = v.id // tap a selected note to type, like FigJam
        } else {
            model.select([v.id])
        }
    }

    @objc private func handleItemDoubleTap(_ g: UITapGestureRecognizer) {
        guard let v = g.view as? ItemView, let item = model.items[v.id] else { return }
        if item.isNote {
            model.select([v.id])
            model.editingNoteID = v.id
        } else if let bid = item.blockId, let b = model.blocks[bid] {
            model.detailBlock = b
        }
    }

    @objc private func handleItemPan(_ g: UIPanGestureRecognizer) {
        guard let v = g.view as? ItemView else { return }
        let p = g.location(in: container)
        switch g.state {
        case .began:
            if let e = model.editingNoteID, e != v.id { model.editingNoteID = nil }
            var sel = model.selection
            if !sel.contains(v.id) {
                sel = g.modifierFlags.contains(.shift) ? sel.union([v.id]) : [v.id]
                model.select(sel)
            }
            dragOrigins = [:]
            for id in sel { if let iv = views[id] { dragOrigins[id] = iv.origin } }
            active = Set(dragOrigins.keys)
            dragStart = p
            dragGesture = g
            startEdgeScroll()
            UIImpactFeedbackGenerator(style: .light).impactOccurred(intensity: 0.5)
        case .changed:
            applyDrag(at: p)
        case .ended, .cancelled, .failed:
            stopEdgeScroll()
            applyDrag(at: p)
            var frames: [String: Layout.Frame] = [:]
            for id in dragOrigins.keys {
                guard let iv = views[id], let it = model.items[id] else { continue }
                frames[id] = Layout.Frame(x: Double(iv.origin.x), y: Double(iv.origin.y), w: it.w, h: it.h)
            }
            let moved = hypot(p.x - dragStart.x, p.y - dragStart.y) > 0.5
            dragOrigins = [:]
            active = []
            if moved { model.commitFrames(frames) }
        default:
            break
        }
    }

    private func applyDrag(at p: CGPoint) {
        let dx = p.x - dragStart.x
        let dy = p.y - dragStart.y
        for (id, o) in dragOrigins {
            guard let v = views[id] else { continue }
            v.center = CGPoint(x: o.x + dx + v.bounds.width / 2, y: o.y + dy + v.bounds.height / 2)
        }
    }

    /// While dragging near a screen edge, slide the board so cards can travel far.
    private func startEdgeScroll() {
        stopEdgeScroll()
        let link = CADisplayLink(target: self, selector: #selector(edgeTick))
        link.add(to: .main, forMode: .common)
        edgeLink = link
    }

    private func stopEdgeScroll() {
        edgeLink?.invalidate()
        edgeLink = nil
    }

    @objc private func edgeTick() {
        guard let g = dragGesture, !dragOrigins.isEmpty else { return }
        let p = g.location(in: view)
        let b = view.bounds
        let edge: CGFloat = 60
        let speed: CGFloat = 16
        var vx: CGFloat = 0
        var vy: CGFloat = 0
        if p.x < edge { vx = -speed * (1 - p.x / edge) }
        else if p.x > b.width - edge { vx = speed * (1 - (b.width - p.x) / edge) }
        if p.y < edge { vy = -speed * (1 - p.y / edge) }
        else if p.y > b.height - edge { vy = speed * (1 - (b.height - p.y) / edge) }
        guard vx != 0 || vy != 0 else { return }
        canvas.contentOffset = CGPoint(x: canvas.contentOffset.x + vx, y: canvas.contentOffset.y + vy)
        applyDrag(at: g.location(in: container))
    }

    @objc private func handleResize(_ g: UIPanGestureRecognizer) {
        guard let v = g.view?.superview as? ItemView else { return }
        let p = g.location(in: container)
        switch g.state {
        case .began:
            resizeOrig = model.items[v.id]
            resizeStart = p
            active = [v.id]
        case .changed:
            guard let o = resizeOrig else { return }
            var w = max(40, o.w + Double(p.x - resizeStart.x))
            var h = max(40, o.h + Double(p.y - resizeStart.y))
            if !o.isNote { // keep images in proportion
                let k = max(w / o.w, h / o.h)
                w = max(40, o.w * k)
                h = w * o.h / o.w
            }
            resizeFrame = Layout.Frame(x: o.x, y: o.y, w: w.rounded(), h: h.rounded())
            v.applyGeometry(x: o.x, y: o.y, w: w, h: h, rotation: o.rotation)
            v.setZoom(currentZoom)
        case .ended, .cancelled, .failed:
            active = []
            if let f = resizeFrame { model.commitFrames([v.id: f], name: "Resize") }
            resizeOrig = nil
            resizeFrame = nil
            v.loadImage(pixels: Double(v.bounds.width * currentZoom * (view.window?.screen.scale ?? 2)))
        default:
            break
        }
    }

    // MARK: - Canvas gestures

    @objc private func tapCanvas() {
        model.editingNoteID = nil
        model.select([])
    }

    @objc private func twoFingerTap() { model.undo() }
    @objc private func threeFingerTap() { model.redo() }

    @objc private func handleMarquee(_ g: UIGestureRecognizer) {
        let p = g.location(in: container)
        switch g.state {
        case .began:
            if let pan = g as? UIPanGestureRecognizer {
                let t = pan.translation(in: container)
                marqueeStart = CGPoint(x: p.x - t.x, y: p.y - t.y)
            } else {
                marqueeStart = p
                UIImpactFeedbackGenerator(style: .medium).impactOccurred()
            }
            model.editingNoteID = nil
            model.select([])
            updateMarquee(to: p)
            marqueeView.isHidden = false
        case .changed:
            updateMarquee(to: p)
        default:
            marqueeView.isHidden = true
            marqueeStart = nil
        }
    }

    private func updateMarquee(to p: CGPoint) {
        guard let s = marqueeStart else { return }
        let r = CGRect(x: min(s.x, p.x), y: min(s.y, p.y), width: abs(p.x - s.x), height: abs(p.y - s.y))
        marqueeView.frame = container.convert(r, to: view)
        let hits = model.order.filter { id in
            guard let it = model.items[id] else { return false }
            return CGRect(x: it.x, y: it.y, width: it.w, height: it.h).intersects(r)
        }
        model.select(Set(hits))
    }

    // MARK: - Context menu (long-press a card)

    func contextMenuInteraction(_ interaction: UIContextMenuInteraction,
                                configurationForMenuAtLocation location: CGPoint) -> UIContextMenuConfiguration? {
        guard let v = interaction.view as? ItemView, let item = model.items[v.id], !v.isEditingText else { return nil }
        if !model.selection.contains(v.id) { model.select([v.id]) }
        let block = item.blockId.flatMap { model.blocks[$0] }
        let m = model
        return UIContextMenuConfiguration(identifier: v.id as NSString, previewProvider: nil) { _ in
            var top: [UIMenuElement] = []
            if item.isNote {
                top.append(UIAction(title: "Edit Text", image: UIImage(systemName: "character.cursor.ibeam")) { _ in
                    m.select([item.id]); m.editingNoteID = item.id
                })
                let colors = NoteColor.allCases.map { c in
                    UIAction(title: c == .plain ? "No Background" : c.rawValue.capitalized,
                             state: item.color == c ? .on : .off) { _ in m.setColor(c) }
                }
                top.append(UIMenu(title: "Color", image: UIImage(systemName: "paintpalette"), children: colors))
            }
            if let block {
                top.append(UIAction(title: "Details", image: UIImage(systemName: "info.circle")) { _ in m.detailBlock = block })
                top.append(UIAction(title: "Open in Are.na", image: UIImage(systemName: "safari")) { _ in
                    UIApplication.shared.open(block.arenaURL)
                })
                if let src = block.sourceURL {
                    top.append(UIAction(title: "Open Source Link", image: UIImage(systemName: "link")) { _ in
                        UIApplication.shared.open(src)
                    })
                }
            }
            var arrange: [UIMenuElement] = [
                UIAction(title: "Bring to Front", image: UIImage(systemName: "square.3.layers.3d.top.filled")) { _ in m.bringToFront() },
                UIAction(title: "Send to Back", image: UIImage(systemName: "square.3.layers.3d.bottom.filled")) { _ in m.sendToBack() },
                UIAction(title: item.rotation == 0 ? "Tilt" : "Straighten", image: UIImage(systemName: "rotate.right")) { _ in m.tilt() },
            ]
            if item.isNote {
                arrange.append(UIAction(title: "Duplicate", image: UIImage(systemName: "plus.square.on.square")) { _ in m.duplicateSelection() })
            }
            let remove = UIAction(title: item.isNote ? "Delete" : "Remove from Board",
                                  image: UIImage(systemName: "trash"), attributes: .destructive) { _ in m.removeSelection() }
            return UIMenu(children: [
                UIMenu(options: .displayInline, children: top),
                UIMenu(options: .displayInline, children: arrange),
                UIMenu(options: .displayInline, children: [remove]),
            ])
        }
    }

    // MARK: - Drag & drop from the tray

    func dropInteraction(_ interaction: UIDropInteraction, canHandle session: UIDropSession) -> Bool {
        session.canLoadObjects(ofClass: NSString.self)
    }

    func dropInteraction(_ interaction: UIDropInteraction, sessionDidUpdate session: UIDropSession) -> UIDropProposal {
        UIDropProposal(operation: .copy)
    }

    func dropInteraction(_ interaction: UIDropInteraction, performDrop session: UIDropSession) {
        let point = session.location(in: container)
        _ = session.loadObjects(ofClass: NSString.self) { [weak self] objects in
            guard let s = objects.first as? String else { return }
            DispatchQueue.main.async {
                guard let self else { return }
                if let id = TrayPayload.blockID(from: s) {
                    self.model.place(blockId: id, at: point)
                }
            }
        }
    }

    // MARK: - Export

    /// Renders cards + ink to an image (selection only, or the whole board).
    func renderImage(selectionOnly: Bool) async -> UIImage? {
        let ids = selectionOnly && !model.selection.isEmpty
            ? model.order.filter { model.selection.contains($0) } : model.order
        var rect = Layout.bounds(ids.compactMap { model.items[$0]?.frame }).map {
            CGRect(x: $0.x, y: $0.y, width: $0.w, height: $0.h)
        }
        let drawing = canvas.drawing
        if !selectionOnly, !drawing.strokes.isEmpty {
            rect = rect.map { $0.union(drawing.bounds) } ?? drawing.bounds
        }
        guard let r0 = rect else { return nil }
        let r = r0.insetBy(dx: -48, dy: -48)
        // Stay under ~16M pixels so it renders reliably on iPad.
        let scale = min(3, (16_000_000 / max(1, r.width * r.height)).squareRoot())

        var images: [String: UIImage] = [:]
        for id in ids {
            guard let it = model.items[id], let bid = it.blockId, let img = model.blocks[bid]?.image,
                  let url = img.url(forPixels: it.w * Double(scale)) else { continue }
            images[id] = await ImageLoader.shared.image(for: url) ?? views[id]?.currentImage
        }

        var ink: UIImage?
        UITraitCollection(userInterfaceStyle: .light).performAsCurrent {
            ink = drawing.image(from: r, scale: scale)
        }

        let format = UIGraphicsImageRendererFormat()
        format.scale = scale
        format.opaque = true
        let renderer = UIGraphicsImageRenderer(size: r.size, format: format)
        return renderer.image { ctx in
            let cg = ctx.cgContext
            view.backgroundColor?.setFill()
            cg.fill(CGRect(origin: .zero, size: r.size))
            cg.translateBy(x: -r.minX, y: -r.minY)
            for id in ids {
                guard let it = model.items[id], let v = views[id] else { continue }
                cg.saveGState()
                cg.translateBy(x: it.x + it.w / 2, y: it.y + it.h / 2)
                cg.rotate(by: it.rotation * .pi / 180)
                cg.translateBy(x: -it.w / 2, y: -it.h / 2)
                let box = CGRect(x: 0, y: 0, width: it.w, height: it.h)
                if !(it.isNote && it.color == .plain) {
                    cg.setShadow(offset: CGSize(width: 0, height: 3), blur: 8, color: UIColor.black.withAlphaComponent(0.12).cgColor)
                    UIColor.white.setFill()
                    cg.fill(box)
                    cg.setShadow(offset: .zero, blur: 0, color: nil)
                }
                if let img = images[id] {
                    cg.clip(to: box)
                    let k = max(box.width / img.size.width, box.height / img.size.height)
                    let size = CGSize(width: img.size.width * k, height: img.size.height * k)
                    img.draw(in: CGRect(x: (box.width - size.width) / 2, y: (box.height - size.height) / 2,
                                        width: size.width, height: size.height))
                } else {
                    v.content.layer.render(in: cg)
                }
                cg.restoreGState()
            }
            ink?.draw(in: r)
        }
    }
}

/// What the tray puts on the drag pasteboard.
enum TrayPayload {
    static let prefix = "arena-canvas-block:"
    static func string(for blockID: Int) -> String { prefix + String(blockID) }
    static func blockID(from s: String) -> Int? {
        s.hasPrefix(prefix) ? Int(s.dropFirst(prefix.count)) : nil
    }
}
