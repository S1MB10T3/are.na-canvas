import Foundation

enum Layout {
    static let cardWidth: Double = 280
    static let gap: Double = 28
    /// Where the first layout of a channel starts on the (large, finite) canvas.
    static let origin = (x: 4000.0, y: 4000.0)

    struct Frame: Hashable { var x, y, w, h: Double }

    /// Natural card size for a block at the default width.
    static func size(for b: Block, width w: Double = cardWidth) -> (w: Double, h: Double) {
        switch b.type {
        case .image, .embed, .attachment, .link:
            if let img = b.image {
                let ratio = img.height / max(img.width, 1)
                return (w, (w * min(max(ratio, 0.35), 2.2)).rounded())
            }
            return (w, b.type == .attachment ? w : (w * 0.6).rounded())
        case .text: return (w, w)
        case .channel: return (w, (w * 0.7).rounded())
        case .unknown: return (w, w)
        }
    }

    /// Masonry columns, aiming for a roughly 3:2 board (the iPad in landscape).
    static func masonry(_ sizes: [(w: Double, h: Double)], origin: (x: Double, y: Double),
                        columns: Int? = nil, colWidth: Double = cardWidth, gap: Double = gap) -> [Frame] {
        let n = sizes.count
        guard n > 0 else { return [] }
        let avgH = sizes.reduce(0) { $0 + $1.h * colWidth / max($1.w, 1) } / Double(n)
        let auto = Int((1.5 * Double(n) * (avgH + gap) / (colWidth + gap)).squareRoot().rounded())
        let cols = max(1, min(n, columns ?? auto))
        var heights = Array(repeating: 0.0, count: cols)
        return sizes.map { s -> Frame in
            let h = (s.h * colWidth / max(s.w, 1)).rounded()
            let c = heights.indices.min { heights[$0] < heights[$1] }!
            let f = Frame(x: origin.x + Double(c) * (colWidth + gap), y: origin.y + heights[c], w: colWidth, h: h)
            heights[c] += h + gap
            return f
        }
    }

    /// Uniform grid; each item is fit (aspect preserved) into a square cell.
    static func grid(_ sizes: [(w: Double, h: Double)], origin: (x: Double, y: Double),
                     cell: Double = cardWidth, gap: Double = gap) -> [Frame] {
        let cols = max(1, Int((Double(sizes.count) * 1.5).squareRoot().rounded(.up)))
        return sizes.enumerated().map { i, s -> Frame in
            let r = i / cols, c = i % cols
            let k = min(cell / max(s.w, 1), cell / max(s.h, 1))
            let w = (s.w * k).rounded(), h = (s.h * k).rounded()
            return Frame(x: origin.x + Double(c) * (cell + gap) + (cell - w) / 2,
                         y: origin.y + Double(r) * (cell + gap) + (cell - h) / 2, w: w, h: h)
        }
    }

    /// Justified rows with a shared height.
    static func rows(_ sizes: [(w: Double, h: Double)], origin: (x: Double, y: Double),
                     rowHeight: Double = 220, gap: Double = 16) -> [Frame] {
        let total = sizes.reduce(0) { $0 + $1.w / max($1.h, 1) * rowHeight + gap }
        let maxW = max(rowHeight * 3, (total * rowHeight * 1.6).squareRoot())
        var x = 0.0, y = 0.0
        return sizes.map { s -> Frame in
            let w = (s.w / max(s.h, 1) * rowHeight).rounded()
            if x > 0 && x + w > maxW { x = 0; y += rowHeight + gap }
            defer { x += w + gap }
            return Frame(x: origin.x + x, y: origin.y + y, w: w, h: rowHeight)
        }
    }

    static func bounds<S: Sequence>(_ frames: S) -> Frame? where S.Element == Frame {
        var x1 = Double.infinity, y1 = Double.infinity, x2 = -Double.infinity, y2 = -Double.infinity
        for f in frames {
            x1 = min(x1, f.x); y1 = min(y1, f.y); x2 = max(x2, f.x + f.w); y2 = max(y2, f.y + f.h)
        }
        return x1.isFinite ? Frame(x: x1, y: y1, w: x2 - x1, h: y2 - y1) : nil
    }

    static func items(for blocks: [Block], origin: (x: Double, y: Double), columns: Int? = nil) -> [BoardItem] {
        let frames = masonry(blocks.map { size(for: $0) }, origin: origin, columns: columns)
        return zip(blocks, frames).map { b, f -> BoardItem in
            BoardItem(id: BoardItem.blockItemID(b.id), blockId: b.id, x: f.x, y: f.y, w: f.w, h: f.h)
        }
    }
}

extension BoardItem {
    var frame: Layout.Frame { Layout.Frame(x: x, y: y, w: w, h: h) }
}
