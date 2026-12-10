import UIKit

/// Screen-space dot grid that follows the canvas camera (cheaper than
/// painting a world-sized pattern that would be scaled with the content).
final class DotGridView: UIView {
    var contentOffset: CGPoint = .zero
    var zoom: CGFloat = 1

    override init(frame: CGRect) {
        super.init(frame: frame)
        isOpaque = false
        backgroundColor = .clear
        contentMode = .redraw
        isUserInteractionEnabled = false
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    func update(offset: CGPoint, zoom: CGFloat) {
        contentOffset = offset
        self.zoom = zoom
        setNeedsDisplay()
    }

    override func draw(_ rect: CGRect) {
        guard let ctx = UIGraphicsGetCurrentContext() else { return }
        var step = 24 * zoom
        while step < 14 { step *= 4 }
        let r: CGFloat = 1.1
        var x0 = (-contentOffset.x).truncatingRemainder(dividingBy: step)
        if x0 < 0 { x0 += step }
        var y0 = (-contentOffset.y).truncatingRemainder(dividingBy: step)
        if y0 < 0 { y0 += step }
        let path = CGMutablePath()
        var y = y0
        while y < bounds.height {
            var x = x0
            while x < bounds.width {
                path.addEllipse(in: CGRect(x: x - r, y: y - r, width: r * 2, height: r * 2))
                x += step
            }
            y += step
        }
        ctx.addPath(path)
        ctx.setFillColor(UIColor(white: 0, alpha: 0.14).cgColor)
        ctx.fillPath()
    }
}
