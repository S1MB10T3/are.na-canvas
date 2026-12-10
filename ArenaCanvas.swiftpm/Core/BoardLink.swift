import Foundation

/// Read-only share links, viewed in the web app (`web/`, e.g. on GitHub Pages).
///
/// The board travels inside the URL fragment: `<viewer>#view=<data>`, where
/// <data> = base64url( raw DEFLATE( JSON ) ). Nothing is uploaded anywhere, and
/// browsers never send the fragment to the server. The viewer fetches block
/// content live from Are.na, so the channel must be public (or closed), not private.
///
/// JSON (v1), must match web/src/share.ts:
///   { "v": 1, "s": slug, "t": title,
///     "i": [ [blockId, x, y, w, h, rot] | [0, x, y, w, h, rot, colorIndex, text] ],   // z-order
///     "k": [ ["#rrggbb", width, kind, [x0, y0, dx1, dy1, …]] ] }                         // ink
enum BoardLink {
    static let defaultViewerURL = "https://s1mb10t3.github.io/are.na-canvas/"

    static var viewerURL: String {
        get { UserDefaults.standard.string(forKey: "shareViewerURL") ?? defaultViewerURL }
        set { UserDefaults.standard.set(newValue, forKey: "shareViewerURL") }
    }

    /// Must match NOTE_COLORS in web/src/share.ts.
    static let noteColors: [NoteColor] = [.yellow, .pink, .blue, .green, .purple, .white, .plain]

    struct InkStroke {
        var color: String   // "#rrggbb"
        var width: Double
        var kind: String    // pen | pencil | marker | monoline | fountainPen | watercolor | crayon
        var points: [Double] // x0, y0, x1, y1, … in canvas coordinates
    }

    static func payload(slug: String, title: String?, items: [String: BoardItem], order: [String],
                        ink: [InkStroke]) -> [String: Any] {
        let r: (Double) -> Int = { Int($0.rounded()) }
        let rot: (Double) -> Double = { ($0 * 10).rounded() / 10 }
        let rows: [[Any]] = order.compactMap { items[$0] }.map { it in
            if let bid = it.blockId {
                return [bid, r(it.x), r(it.y), r(it.w), r(it.h), rot(it.rotation)]
            }
            return [0, r(it.x), r(it.y), r(it.w), r(it.h), rot(it.rotation),
                    noteColors.firstIndex(of: it.color) ?? 0, it.text]
        }
        let strokes: [[Any]] = ink.map { s in
            var deltas: [Int] = []
            deltas.reserveCapacity(s.points.count)
            var px = 0, py = 0
            var i = 0
            while i + 1 < s.points.count {
                let x = r(s.points[i]), y = r(s.points[i + 1])
                deltas.append(x - px)
                deltas.append(y - py)
                px = x
                py = y
                i += 2
            }
            return [s.color, (s.width * 10).rounded() / 10, s.kind, deltas]
        }
        var p: [String: Any] = ["v": 1, "s": slug, "i": rows, "k": strokes]
        if let title { p["t"] = title }
        return p
    }

    static func base64url(_ data: Data) -> String {
        data.base64EncodedString()
            .replacingOccurrences(of: "+", with: "-")
            .replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "=", with: "")
    }

    static func encode(_ payload: [String: Any]) -> String? {
        guard let json = try? JSONSerialization.data(withJSONObject: payload, options: [.withoutEscapingSlashes]) else {
            return nil
        }
        #if canImport(Darwin)
        // Apple's .zlib is raw DEFLATE (RFC 1951) — what the browser's 'deflate-raw' reads.
        guard let packed = try? (json as NSData).compressed(using: .zlib) as Data else { return nil }
        return base64url(packed)
        #else
        return nil
        #endif
    }

    static func url(data: String) -> URL? {
        var base = viewerURL.trimmingCharacters(in: .whitespacesAndNewlines)
        if let hash = base.firstIndex(of: "#") { base = String(base[..<hash]) }
        return URL(string: base + "#view=" + data)
    }
}
