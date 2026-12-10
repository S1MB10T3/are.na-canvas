import UIKit
import PencilKit

extension PKDrawing {
    /// Flattens PencilKit strokes to polylines for share links.
    /// `spacing` is the distance between sampled points, in canvas points.
    func shareStrokes(spacing: CGFloat) -> [BoardLink.InkStroke] {
        let light = UITraitCollection(userInterfaceStyle: .light)
        return strokes.compactMap { stroke in
            var points: [Double] = []
            var widthSum = 0.0
            var n = 0
            for p in stroke.path.interpolatedPoints(by: .distance(spacing)) {
                let loc = p.location.applying(stroke.transform)
                points.append(Double(loc.x))
                points.append(Double(loc.y))
                widthSum += Double(p.size.width)
                n += 1
            }
            guard n > 0 else { return nil }
            return BoardLink.InkStroke(
                color: stroke.ink.color.resolvedColor(with: light).hexString,
                width: max(1, widthSum / Double(n)),
                kind: stroke.ink.inkType.shareName,
                points: points
            )
        }
    }
}

extension PKInk.InkType {
    var shareName: String {
        switch self {
        case .pen: return "pen"
        case .pencil: return "pencil"
        case .marker: return "marker"
        case .monoline: return "monoline"
        case .fountainPen: return "fountainPen"
        case .watercolor: return "watercolor"
        case .crayon: return "crayon"
        @unknown default: return "pen"
        }
    }
}

extension UIColor {
    var hexString: String {
        var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        getRed(&r, green: &g, blue: &b, alpha: &a)
        let c = { (v: CGFloat) in Int((min(max(v, 0), 1) * 255).rounded()) }
        return String(format: "#%02lx%02lx%02lx", c(r), c(g), c(b))
    }
}
