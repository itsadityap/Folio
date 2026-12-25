import AppKit

/// Folio's colours, each for light and dark.
enum Look {
    static let strip = pair(0xDEDEE3, 0x121214), surface = pair(0xFFFFFF, 0x232327), canvas = pair(0xECECF0, 0x18181B)
    static let line = pair(0xD9D9DE, 0x35353B), hover = pair(0xEDEDF1, 0x313137), pressed = pair(0xFFE9C2, 0x4A3A1C)
    static let accent = pair(0xB36B00, 0xFFB340), amber = rgb(0xFFB340)

    static func rgb(_ h: Int) -> NSColor {
        NSColor(srgbRed: CGFloat(h >> 16 & 255) / 255, green: CGFloat(h >> 8 & 255) / 255, blue: CGFloat(h & 255) / 255, alpha: 1)
    }
    private static func pair(_ light: Int, _ dark: Int) -> NSColor {
        NSColor(name: nil) { $0.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua ? rgb(dark) : rgb(light) }
    }

    static func symbol(_ name: String, _ size: CGFloat = 15, _ color: NSColor? = nil) -> NSImage {
        var c = NSImage.SymbolConfiguration(pointSize: size, weight: .regular)
        if let color { c = c.applying(.init(paletteColors: [color])) }
        return NSImage(systemSymbolName: name, accessibilityDescription: nil)?.withSymbolConfiguration(c) ?? NSImage()
    }

    /// A tool's icon on its own coloured tile.
    static func tile(_ name: String, _ color: Int) -> NSImage {
        NSImage(size: NSSize(width: 40, height: 30), flipped: false) { _ in
            let box = NSRect(x: 8, y: 1, width: 28, height: 28)
            rgb(color).setFill()
            NSBezierPath(roundedRect: box, xRadius: 7, yRadius: 7).fill()
            let s = symbol(name, 14, .white)
            s.draw(in: NSRect(x: box.midX - s.size.width / 2, y: box.midY - s.size.height / 2, width: s.size.width, height: s.size.height))
            return true
        }
    }
}

func label(_ s: String, size: CGFloat = 13, weight: NSFont.Weight = .regular, color: NSColor = .labelColor) -> NSTextField {
    let t = NSTextField(labelWithString: s)
    t.font = .systemFont(ofSize: size, weight: weight)
    t.textColor = color
    t.lineBreakMode = .byTruncatingTail
    t.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
    return t
}

/// A flat coloured area that follows light and dark mode.
class Fill: NSView {
    var color: NSColor { didSet { needsDisplay = true } }
    init(_ color: NSColor, radius: CGFloat = 0) {
        self.color = color
        super.init(frame: .zero)
        wantsLayer = true
        layer?.cornerRadius = radius
    }
    required init?(coder: NSCoder) { fatalError() }
    override var wantsUpdateLayer: Bool { true }
    override func updateLayer() { layer?.backgroundColor = color.cgColor }

    static func line(vertical: Bool = false) -> Fill {
        let f = Fill(Look.line)
        (vertical ? f.widthAnchor : f.heightAnchor).constraint(equalToConstant: 1).isActive = true
        return f
    }
}

/// Folio's one button: flat, lights up under the pointer, tinted while on.
final class Btn: NSButton {
    var run: () -> Void
    var on = false { didSet { paint(); setAccessibilityValue(on ? "on" : "off") } }
    private var inside = false

    init(_ image: NSImage?, _ title: String = "", tip: String, width: CGFloat? = 32, height: CGFloat = 32, _ run: @escaping () -> Void) {
        self.run = run
        super.init(frame: .zero)
        self.image = image; self.title = title
        isBordered = false; bezelStyle = .regularSquare; imageScaling = .scaleNone
        imagePosition = title.isEmpty ? .imageOnly : image == nil ? .noImage : .imageLeading
        imageHugsTitle = true
        font = .systemFont(ofSize: 13)
        contentTintColor = .labelColor
        toolTip = tip; setAccessibilityLabel(tip)
        wantsLayer = true; layer?.cornerRadius = 7
        target = self; action = #selector(fire)
        if let width { widthAnchor.constraint(equalToConstant: width).isActive = true }
        heightAnchor.constraint(equalToConstant: height).isActive = true
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseEnteredAndExited, .activeInKeyWindow, .inVisibleRect], owner: self))
    }
    required init?(coder: NSCoder) { fatalError() }

    /// A row in the tools panel: coloured icon, then its name.
    static func tool(_ icon: String, _ color: Int, _ title: String, tip: String? = nil, _ run: @escaping () -> Void) -> Btn {
        let b = Btn(Look.tile(icon, color), "  " + title, tip: tip ?? title, width: nil, height: 42, run)
        b.alignment = .left
        return b
    }

    @objc private func fire() { run() }
    override func mouseEntered(with event: NSEvent) { inside = true; paint() }
    override func mouseExited(with event: NSEvent) { inside = false; paint() }
    override func viewDidChangeEffectiveAppearance() { super.viewDidChangeEffectiveAppearance(); paint() }
    private func paint() {
        effectiveAppearance.performAsCurrentDrawingAppearance {
            layer?.backgroundColor = on ? Look.pressed.cgColor : inside && isEnabled ? Look.hover.cgColor : nil
        }
    }
}

extension NSView {
    /// Adds a subview pinned to the given edges; nil leaves that edge free.
    func pin(_ v: NSView, top: CGFloat? = 0, left: CGFloat? = 0, bottom: CGFloat? = 0, right: CGFloat? = 0) {
        v.translatesAutoresizingMaskIntoConstraints = false
        addSubview(v)
        if let top { v.topAnchor.constraint(equalTo: topAnchor, constant: top).isActive = true }
        if let left { v.leadingAnchor.constraint(equalTo: leadingAnchor, constant: left).isActive = true }
        if let bottom { v.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -bottom).isActive = true }
        if let right { v.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -right).isActive = true }
    }
}
