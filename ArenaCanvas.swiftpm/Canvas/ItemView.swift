import UIKit

private final class PaddedLabel: UILabel {
    var insets = UIEdgeInsets(top: 3, left: 7, bottom: 3, right: 7)
    override func drawText(in rect: CGRect) { super.drawText(in: rect.inset(by: insets)) }
    override var intrinsicContentSize: CGSize {
        let s = super.intrinsicContentSize
        return CGSize(width: s.width + insets.left + insets.right, height: s.height + insets.top + insets.bottom)
    }
}

extension NoteColor {
    var uiColor: UIColor {
        switch self {
        case .yellow: return UIColor(red: 1.00, green: 0.886, blue: 0.478, alpha: 1)
        case .pink: return UIColor(red: 1.00, green: 0.702, blue: 0.780, alpha: 1)
        case .blue: return UIColor(red: 0.663, green: 0.847, blue: 1.00, alpha: 1)
        case .green: return UIColor(red: 0.710, green: 0.918, blue: 0.690, alpha: 1)
        case .purple: return UIColor(red: 0.843, green: 0.761, blue: 1.00, alpha: 1)
        case .white: return .white
        case .plain: return .clear
        }
    }
}

/// One card on the board: an Are.na block or a sticky note.
/// Positioned with bounds + center + transform (so rotation works).
final class ItemView: UIView, UITextViewDelegate {
    let id: String
    private(set) var item: BoardItem?
    private(set) var block: Block?

    /// Clips the card's contents; the selection outline and handle sit outside it.
    let content = UIView()
    private let imageView = UIImageView()
    private let textLabel = UILabel()
    private let metaLabel = UILabel()
    private let badge = PaddedLabel()
    let textView = UITextView()
    private let outline = UIView()
    /// Resize handle (bottom-right). Its pan gesture is attached by the canvas.
    let handle = UIView()
    private let handleDot = UIView()

    private var zoom: CGFloat = 1
    private var imageURL: URL?
    private var imagePixels: Double = 0
    private(set) var isEditingText = false

    var onTextCommit: ((String) -> Void)?
    var onEditingEnded: (() -> Void)?

    var isSelectedItem = false {
        didSet { if oldValue != isSelectedItem { outline.isHidden = !isSelectedItem } }
    }
    var showsHandle = false {
        didSet { handle.isHidden = !showsHandle }
    }

    init(id: String) {
        self.id = id
        super.init(frame: .zero)
        clipsToBounds = false
        layer.shadowColor = UIColor.black.cgColor
        layer.shadowOpacity = 0.12
        layer.shadowRadius = 8
        layer.shadowOffset = CGSize(width: 0, height: 3)

        content.clipsToBounds = true
        addSubview(content)

        imageView.contentMode = .scaleAspectFill
        imageView.clipsToBounds = true
        imageView.backgroundColor = UIColor(white: 0.91, alpha: 1)
        imageView.accessibilityIgnoresInvertColors = true
        content.addSubview(imageView)

        textLabel.numberOfLines = 0
        textLabel.lineBreakMode = .byWordWrapping
        content.addSubview(textLabel)

        metaLabel.numberOfLines = 2
        metaLabel.font = .systemFont(ofSize: 12)
        metaLabel.textAlignment = .center
        content.addSubview(metaLabel)

        badge.font = .systemFont(ofSize: 11, weight: .semibold)
        badge.textColor = UIColor(white: 0.2, alpha: 1)
        badge.backgroundColor = UIColor.white.withAlphaComponent(0.92)
        badge.layer.cornerRadius = 6
        badge.layer.masksToBounds = true
        content.addSubview(badge)

        textView.backgroundColor = .clear
        textView.textContainerInset = .zero
        textView.textContainer.lineFragmentPadding = 0
        textView.isScrollEnabled = false
        textView.isUserInteractionEnabled = false
        textView.delegate = self
        textView.textColor = UIColor(white: 0.1, alpha: 1)
        textView.tintColor = .systemBlue
        content.addSubview(textView)

        outline.isUserInteractionEnabled = false
        outline.layer.borderColor = UIColor.systemBlue.cgColor
        outline.isHidden = true
        addSubview(outline)

        handle.isHidden = true
        handleDot.backgroundColor = .white
        handleDot.layer.borderColor = UIColor.systemBlue.cgColor
        handleDot.layer.borderWidth = 2
        handleDot.layer.shadowColor = UIColor.black.cgColor
        handleDot.layer.shadowOpacity = 0.2
        handleDot.layer.shadowRadius = 2
        handleDot.isUserInteractionEnabled = false
        handle.addSubview(handleDot)
        addSubview(handle)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    // MARK: Configuration

    /// Applies the item's model state. `positionLocked` skips geometry while a gesture owns it.
    func configure(item: BoardItem, block: Block?, positionLocked: Bool) {
        let old = self.item
        let oldBlock = self.block
        self.item = item
        self.block = block

        if !positionLocked, old?.frame != item.frame || old?.rotation != item.rotation {
            applyGeometry(x: item.x, y: item.y, w: item.w, h: item.h, rotation: item.rotation)
        }
        if old?.text != item.text || old?.color != item.color || oldBlock != block || old == nil
            || old?.w != item.w || old?.h != item.h {
            applyContent()
        }
    }

    func applyGeometry(x: Double, y: Double, w: Double, h: Double, rotation: Double) {
        transform = .identity
        bounds = CGRect(x: 0, y: 0, width: w, height: h)
        center = CGPoint(x: x + w / 2, y: y + h / 2)
        transform = CGAffineTransform(rotationAngle: rotation * .pi / 180)
        layer.shadowPath = UIBezierPath(rect: bounds).cgPath
        setNeedsLayout()
    }

    /// Top-left corner in container coordinates (ignoring rotation).
    var origin: CGPoint { CGPoint(x: center.x - bounds.width / 2, y: center.y - bounds.height / 2) }

    private func applyContent() {
        guard let item else { return }
        imageView.isHidden = true
        textLabel.isHidden = true
        metaLabel.isHidden = true
        badge.isHidden = true
        textView.isHidden = true
        content.layer.borderWidth = 0
        content.layer.cornerRadius = 0
        content.backgroundColor = .clear
        layer.shadowOpacity = 0.12

        if item.isNote {
            textView.isHidden = false
            content.backgroundColor = item.color.uiColor
            content.layer.cornerRadius = item.color == .plain ? 0 : 4
            layer.shadowOpacity = item.color == .plain ? 0 : 0.14
            if !isEditingText { textView.text = item.text }
            refitNoteFont()
            return
        }

        guard let block else {
            textLabel.isHidden = false
            textLabel.text = "Removed from channel"
            textLabel.textColor = .secondaryLabel
            textLabel.font = .systemFont(ofSize: 15)
            content.backgroundColor = .white
            content.layer.borderWidth = 1
            content.layer.borderColor = UIColor(white: 0.85, alpha: 1).cgColor
            return
        }

        switch block.type {
        case .image:
            imageView.isHidden = false
        case .text:
            textLabel.isHidden = false
            textLabel.text = block.text ?? ""
            textLabel.font = .systemFont(ofSize: 15)
            textLabel.textColor = UIColor(white: 0.1, alpha: 1)
            content.backgroundColor = .white
            content.layer.borderWidth = 1
            content.layer.borderColor = UIColor(white: 0.89, alpha: 1).cgColor
            layer.shadowOpacity = 0.05
        case .link, .embed, .attachment:
            if block.image != nil {
                imageView.isHidden = false
            } else {
                textLabel.isHidden = false
                textLabel.text = block.displayTitle
                textLabel.font = .systemFont(ofSize: 17, weight: .medium)
                textLabel.textColor = UIColor(white: 0.1, alpha: 1)
                content.backgroundColor = .white
                content.layer.borderWidth = 1
                content.layer.borderColor = UIColor(white: 0.89, alpha: 1).cgColor
            }
            badge.isHidden = false
            switch block.type {
            case .embed: badge.text = "▶ " + (block.sourceProvider ?? "Video")
            case .attachment: badge.text = (block.attachmentExtension ?? "file").uppercased()
            default: badge.text = block.sourceURL?.host?.replacingOccurrences(of: "www.", with: "") ?? "Link"
            }
        case .channel:
            let color: UIColor
            switch block.channelVisibility {
            case "private": color = UIColor(red: 0.77, green: 0.27, blue: 0.17, alpha: 1)
            case "closed": color = UIColor(white: 0.25, alpha: 1)
            default: color = UIColor(red: 0.18, green: 0.49, blue: 0.20, alpha: 1)
            }
            content.backgroundColor = .white
            content.layer.borderWidth = 2
            content.layer.borderColor = color.cgColor
            textLabel.isHidden = false
            textLabel.text = block.title
            textLabel.textAlignment = .center
            textLabel.font = .systemFont(ofSize: 20, weight: .semibold)
            textLabel.textColor = color
            metaLabel.isHidden = false
            metaLabel.textColor = color
            metaLabel.text = [block.user.map { "by \($0)" }, "\(block.channelCount ?? 0) blocks"]
                .compactMap { $0 }.joined(separator: "\n")
        case .unknown:
            textLabel.isHidden = false
            textLabel.text = block.displayTitle
            content.backgroundColor = .white
        }
        if block.type != .channel { textLabel.textAlignment = .natural }
        setNeedsLayout()
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        content.frame = bounds
        imageView.frame = content.bounds
        let pad: CGFloat = 18
        let inner = content.bounds.insetBy(dx: pad, dy: pad)
        if block?.type == .channel {
            let ts = textLabel.sizeThatFits(CGSize(width: inner.width, height: .greatestFiniteMagnitude))
            let ms = metaLabel.sizeThatFits(CGSize(width: inner.width, height: .greatestFiniteMagnitude))
            let total = ts.height + 8 + ms.height
            textLabel.frame = CGRect(x: inner.minX, y: inner.midY - total / 2, width: inner.width, height: ts.height)
            metaLabel.frame = CGRect(x: inner.minX, y: textLabel.frame.maxY + 8, width: inner.width, height: ms.height)
        } else if block?.image == nil && (block?.type == .link || block?.type == .attachment || block?.type == .embed) {
            // Title sits at the bottom of a text-only link card, above the badge.
            let ts = textLabel.sizeThatFits(CGSize(width: inner.width, height: .greatestFiniteMagnitude))
            let h = min(ts.height, inner.height - 28)
            textLabel.frame = CGRect(x: inner.minX, y: inner.maxY - 28 - h, width: inner.width, height: h)
        } else {
            // Top-aligned text, cut off at the bottom of the card.
            let ts = textLabel.sizeThatFits(CGSize(width: inner.width, height: .greatestFiniteMagnitude))
            textLabel.frame = CGRect(x: inner.minX, y: inner.minY, width: inner.width, height: min(ts.height, inner.height))
        }
        let bs = badge.intrinsicContentSize
        badge.frame = CGRect(x: 8, y: bounds.height - bs.height - 8, width: min(bs.width, bounds.width - 16), height: bs.height)
        let notePad: CGFloat = item?.color == NoteColor.plain ? 4 : 16
        textView.frame = content.bounds.insetBy(dx: notePad, dy: notePad)
        layoutChrome()
    }

    private func layoutChrome() {
        let k = 1 / max(zoom, 0.01)
        outline.frame = bounds.insetBy(dx: -3 * k, dy: -3 * k)
        outline.layer.borderWidth = 2 * k
        outline.layer.cornerRadius = 4 * k
        // A 44pt touch target at any zoom level.
        handle.transform = .identity
        handle.bounds = CGRect(x: 0, y: 0, width: 44, height: 44)
        handle.center = CGPoint(x: bounds.width, y: bounds.height)
        handle.transform = CGAffineTransform(scaleX: k, y: k)
        handleDot.frame = CGRect(x: 14, y: 14, width: 16, height: 16)
        handleDot.layer.cornerRadius = 8
    }

    /// Called as the canvas zoom changes: keeps chrome a constant on-screen size.
    func setZoom(_ z: CGFloat) {
        zoom = z
        layoutChrome()
    }

    /// Re-rasterize text for the current zoom so it stays sharp when zoomed in.
    func setTextScale(_ scale: CGFloat) {
        for v in [textLabel, metaLabel, badge] as [UIView] where v.contentScaleFactor != scale {
            v.contentScaleFactor = scale
            v.setNeedsDisplay()
        }
        func apply(_ v: UIView) {
            v.contentScaleFactor = scale
            v.setNeedsDisplay()
            v.subviews.forEach(apply)
        }
        if textView.contentScaleFactor != scale { apply(textView) }
    }

    // Let the handle (which hangs outside the card) receive touches.
    override func point(inside point: CGPoint, with event: UIEvent?) -> Bool {
        if super.point(inside: point, with: event) { return true }
        return !handle.isHidden && handle.frame.contains(point)
    }

    // MARK: Images

    /// Loads (or upgrades to) the rendition that suits `pixels` on-screen device pixels. Never downgrades.
    func loadImage(pixels: Double) {
        guard let img = block?.image, !imageView.isHidden, let url = img.url(forPixels: pixels) else { return }
        if url == imageURL || (imageView.image != nil && pixels <= imagePixels) { return }
        imageURL = url
        imagePixels = pixels
        if let hit = ImageLoader.shared.cached(url) {
            imageView.image = hit
            return
        }
        Task { @MainActor [weak self] in
            guard let image = await ImageLoader.shared.image(for: url), let self, self.imageURL == url else { return }
            let first = self.imageView.image == nil
            self.imageView.image = image
            if first {
                self.imageView.alpha = 0
                UIView.animate(withDuration: 0.2) { self.imageView.alpha = 1 }
            }
        }
    }

    /// Frees the bitmap when the card is far off-screen (the loader cache may keep it).
    func unloadImage() {
        guard imageView.image != nil else { return }
        imageView.image = nil
        imageURL = nil
        imagePixels = 0
    }

    var currentImage: UIImage? { imageView.image }

    // MARK: Notes

    private func refitNoteFont() {
        guard let item, item.isNote else { return }
        let current: String = textView.text ?? ""
        let text = current.isEmpty ? "M" : current
        let pad: Double = item.color == NoteColor.plain ? 8 : 32
        let area = max(1, (item.w - pad) * (item.h - pad))
        let size = min(40, max(12, (area * 0.45 / Double(max(1, text.count))).squareRoot()))
        textView.font = .systemFont(ofSize: size, weight: .medium)
    }

    func beginEditingText() {
        guard item?.isNote == true, !isEditingText else { return }
        isEditingText = true
        textView.isUserInteractionEnabled = true
        textView.isEditable = true
        textView.becomeFirstResponder()
        let end = textView.endOfDocument
        textView.selectedTextRange = textView.textRange(from: end, to: end)
    }

    func endEditingText() {
        guard isEditingText else { return }
        isEditingText = false
        textView.resignFirstResponder()
        textView.isUserInteractionEnabled = false
        onTextCommit?(textView.text ?? "")
    }

    func textViewDidChange(_ textView: UITextView) { refitNoteFont() }

    func textViewDidEndEditing(_ textView: UITextView) {
        // Keyboard dismissed by the user (or focus moved): finish editing.
        if isEditingText {
            isEditingText = false
            textView.isUserInteractionEnabled = false
            onTextCommit?(textView.text ?? "")
            onEditingEnded?()
        }
    }
}
