import AppKit

/// Le vert de l'icône, par petites touches. Chaque teinte a sa version pour le mode sombre.
enum Theme {
    private static func rgb(_ h: Int, _ a: CGFloat) -> NSColor {
        NSColor(srgbRed: CGFloat(h >> 16 & 255) / 255, green: CGFloat(h >> 8 & 255) / 255, blue: CGFloat(h & 255) / 255, alpha: a)
    }
    private static func pair(_ light: Int, _ la: CGFloat = 1, dark: Int, _ da: CGFloat = 1) -> NSColor {
        NSColor(name: nil) { $0.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua ? rgb(dark, da) : rgb(light, la) }
    }
    static let green = pair(0x12A874, dark: 0x2FC48D)            // anneau, barres, symboles
    static let text = pair(0x0C7A54, dark: 0x5AD6A6)             // texte vert, assez contrasté pour être lu
    static let fill = pair(0x0C8058, dark: 0x0F8A60)             // fond des boutons, sous un texte blanc
    static let fillHover = pair(0x0A6E4C, dark: 0x129E6F)
    static let mint = pair(0xDDF7EA, dark: 0x12A874, 0.18)       // fond de l'icône
    static let veil = pair(0xDDF7EA, 0.75, dark: 0x12A874, 0.10) // voile en haut des fenêtres
    static let track = pair(0x0C8058, 0.12, dark: 0xFFFFFF, 0.12)
    static let card = pair(0xFFFFFF, 0.9, dark: 0xFFFFFF, 0.06)
    static let edge = pair(0x0C5038, 0.14, dark: 0xFFFFFF, 0.12)
    static let warn = pair(0xA85A00, dark: 0xFFB35C)
}

/// Case à cocher verte. Reste un bouton standard pour le clavier et VoiceOver.
final class Check: NSButton {
    override var intrinsicContentSize: NSSize {
        title.isEmpty ? super.intrinsicContentSize : NSSize(width: ceil((title as NSString).size(withAttributes: [.font: font ?? .systemFont(ofSize: 13)]).width) + 26, height: 18)
    }
    private var box: NSRect { NSRect(x: 1, y: (bounds.height - 15) / 2, width: 15, height: 15) }
    override func draw(_ dirtyRect: NSRect) {
        let p = NSBezierPath(roundedRect: box, xRadius: 4.5, yRadius: 4.5), on = state != .off
        NSGraphicsContext.current?.cgContext.setAlpha(isEnabled ? 1 : 0.4)
        if on { (isHighlighted ? Theme.fillHover : Theme.fill).setFill(); p.fill() }
        else {
            (isHighlighted ? Theme.mint : NSColor.controlBackgroundColor).setFill(); p.fill()
            NSColor.tertiaryLabelColor.setStroke(); p.lineWidth = 1.2; p.stroke()
        }
        if on {
            let m = NSBezierPath(); m.lineWidth = 1.9; m.lineCapStyle = .round; m.lineJoinStyle = .round
            func at(_ x: CGFloat, _ y: CGFloat) -> NSPoint { NSPoint(x: box.minX + x, y: isFlipped ? box.minY + y : box.maxY - y) }
            if state == .mixed { m.move(to: at(4.2, 7.5)); m.line(to: at(10.8, 7.5)) }
            else { m.move(to: at(3.9, 7.8)); m.line(to: at(6.5, 10.5)); m.line(to: at(11.2, 4.9)) }
            NSColor.white.setStroke(); m.stroke()
        }
        if !title.isEmpty {
            let s = NSAttributedString(string: title, attributes: [.font: font ?? .systemFont(ofSize: 13), .foregroundColor: NSColor.labelColor]), h = s.size().height
            s.draw(in: NSRect(x: 23, y: (bounds.height - h) / 2, width: bounds.width - 23, height: h))
        }
    }
    override var focusRingMaskBounds: NSRect { box }
    override func drawFocusRingMask() { NSBezierPath(roundedRect: box, xRadius: 4.5, yRadius: 4.5).fill() }
}

/// Bouton qui réagit au survol.
class HoverButton: NSButton {
    private(set) var hover = false { didSet { needsDisplay = true } }
    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        trackingAreas.forEach(removeTrackingArea)
        addTrackingArea(NSTrackingArea(rect: bounds, options: [.mouseEnteredAndExited, .activeInKeyWindow, .inVisibleRect], owner: self))
    }
    override func mouseEntered(with e: NSEvent) { hover = isEnabled }
    override func mouseExited(with e: NSEvent) { hover = false }
}

/// L'action principale de l'écran : une seule à la fois.
final class PrimaryButton: HoverButton {
    private var big = false
    convenience init(_ t: String, big: Bool = false) {
        self.init(frame: .zero)
        title = t; self.big = big; isBordered = false; bezelStyle = .regularSquare
        font = .systemFont(ofSize: big ? 15 : 13, weight: .semibold)
        setContentHuggingPriority(.required, for: .horizontal); setContentCompressionResistancePriority(.required, for: .horizontal)
    }
    private var label: NSAttributedString {
        NSAttributedString(string: title, attributes: [.font: font!, .foregroundColor: isEnabled ? NSColor.white : NSColor.tertiaryLabelColor])
    }
    override var title: String { didSet { invalidateIntrinsicContentSize(); needsDisplay = true } }
    override var isEnabled: Bool { didSet { needsDisplay = true } }
    override var intrinsicContentSize: NSSize { NSSize(width: ceil(label.size().width) + (big ? 56 : 32), height: big ? 42 : 28) }
    private var shape: NSBezierPath { NSBezierPath(roundedRect: bounds, xRadius: bounds.height / 2, yRadius: bounds.height / 2) }
    override func draw(_ dirtyRect: NSRect) {
        (!isEnabled ? Theme.track : hover || isHighlighted ? Theme.fillHover : Theme.fill).setFill(); shape.fill()
        let s = label.size()
        label.draw(at: NSPoint(x: (bounds.width - s.width) / 2, y: (bounds.height - s.height) / 2))
    }
    override var focusRingMaskBounds: NSRect { bounds }
    override func drawFocusRingMask() { shape.fill() }
}

/// Une tâche de l'accueil : symbole, nom, et ce qu'elle fait en quelques mots.
final class CardButton: HoverButton {
    init(_ symbol: String, _ name: String, _ about: String) {
        super.init(frame: .zero)
        title = ""; isBordered = false; bezelStyle = .regularSquare
        setAccessibilityLabel(name + ". " + about); toolTip = nil
        let icon = NSImageView(image: NSImage(systemSymbolName: symbol, accessibilityDescription: nil)!.withSymbolConfiguration(.init(pointSize: 19, weight: .medium))!)
        icon.contentTintColor = Theme.green
        let t = NSTextField(labelWithString: name), d = NSTextField(wrappingLabelWithString: about)
        t.font = .systemFont(ofSize: 14, weight: .semibold); d.font = .systemFont(ofSize: 12); d.textColor = .secondaryLabelColor; d.isSelectable = false
        let text = NSStackView(views: [t, d]); text.orientation = .vertical; text.alignment = .leading; text.spacing = 2
        for v in [icon, text] as [NSView] { v.translatesAutoresizingMaskIntoConstraints = false; addSubview(v); v.setAccessibilityElement(false) }
        [t, d].forEach { $0.setAccessibilityElement(false) }
        NSLayoutConstraint.activate([
            icon.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 16), icon.centerYAnchor.constraint(equalTo: centerYAnchor), icon.widthAnchor.constraint(equalToConstant: 28),
            text.leadingAnchor.constraint(equalTo: icon.trailingAnchor, constant: 12), text.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -14),
            text.centerYAnchor.constraint(equalTo: centerYAnchor), heightAnchor.constraint(equalToConstant: 76),
        ])
    }
    required init?(coder: NSCoder) { fatalError() }
    override func hitTest(_ p: NSPoint) -> NSView? { super.hitTest(p) == nil ? nil : self }
    private var shape: NSBezierPath { NSBezierPath(roundedRect: bounds.insetBy(dx: 0.5, dy: 0.5), xRadius: 14, yRadius: 14) }
    override func draw(_ dirtyRect: NSRect) {
        Theme.card.setFill(); shape.fill()
        if hover || isHighlighted { Theme.mint.setFill(); shape.fill() }
        (hover ? Theme.green : Theme.edge).setStroke(); shape.lineWidth = 1; shape.stroke()
    }
    override var focusRingMaskBounds: NSRect { bounds }
    override func drawFocusRingMask() { shape.fill() }
}

/// L'anneau de l'icône devenu jauge : l'arc est la part occupée, le point marque la place libre.
final class Ring: NSView {
    private let big = NSTextField(labelWithString: ""), small = NSTextField(labelWithString: "")
    var value: CGFloat = 0 { didSet { needsDisplay = true; setAccessibilityValue("\(Int(value * 100)) %") } }
    var showsDot = true
    init() {
        super.init(frame: .zero)
        big.font = .monospacedDigitSystemFont(ofSize: 23, weight: .semibold); small.font = .systemFont(ofSize: 12); small.textColor = .secondaryLabelColor
        let s = NSStackView(views: [big, small]); s.orientation = .vertical; s.spacing = 1; s.translatesAutoresizingMaskIntoConstraints = false; addSubview(s)
        NSLayoutConstraint.activate([widthAnchor.constraint(equalToConstant: 184), heightAnchor.constraint(equalToConstant: 184),
                                     s.centerXAnchor.constraint(equalTo: centerXAnchor), s.centerYAnchor.constraint(equalTo: centerYAnchor)])
        setAccessibilityElement(true); setAccessibilityRole(.levelIndicator)
    }
    required init?(coder: NSCoder) { fatalError() }
    func set(_ v: CGFloat, _ a: String, _ b: String) { value = min(1, max(0, v)); big.stringValue = a; small.stringValue = b; setAccessibilityLabel(a + " " + b) }
    override func draw(_ dirtyRect: NSRect) {
        let w: CGFloat = 15, r = min(bounds.width, bounds.height) / 2 - w / 2 - 1, c = NSPoint(x: bounds.midX, y: bounds.midY)
        let track = NSBezierPath(); track.appendArc(withCenter: c, radius: r, startAngle: 0, endAngle: 360); track.lineWidth = w; Theme.track.setStroke(); track.stroke()
        guard value > 0.005 else { return }
        let a = NSBezierPath(); a.lineWidth = w; a.lineCapStyle = .round
        // Comme sur l'icône : l'arc part du haut et tourne vers la gauche.
        a.appendArc(withCenter: c, radius: r, startAngle: 90, endAngle: 90 + min(value, 0.999) * 360)
        Theme.green.setStroke(); a.stroke()
        let gap = (1 - value) * 360, cap = w / r * 180 / .pi
        if showsDot && gap > cap * 2.6 {
            let t = (90 - gap / 2) * .pi / 180, p = NSPoint(x: c.x + cos(t) * r, y: c.y + sin(t) * r)
            Theme.green.setFill(); NSBezierPath(ovalIn: NSRect(x: p.x - w / 2, y: p.y - w / 2, width: w, height: w)).fill()
        }
    }
}

/// Barre fine : occupé, puis la part cochée en plus soutenu.
final class Bar: NSView {
    var doubleValue = 0.0 { didSet { needsDisplay = true; setAccessibilityValue("\(Int(doubleValue * 100)) %") } }
    var selected = 0.0 { didSet { needsDisplay = true } }
    override init(frame: NSRect) { super.init(frame: frame); setAccessibilityElement(true); setAccessibilityRole(.progressIndicator) }
    required init?(coder: NSCoder) { fatalError() }
    override var intrinsicContentSize: NSSize { NSSize(width: NSView.noIntrinsicMetric, height: 8) }
    override func draw(_ dirtyRect: NSRect) {
        NSBezierPath(roundedRect: bounds, xRadius: 4, yRadius: 4).addClip()
        Theme.track.setFill(); bounds.fill()
        func part(_ from: Double, _ to: Double, _ c: NSColor) { c.setFill(); NSRect(x: bounds.width * from, y: 0, width: bounds.width * (to - from), height: bounds.height).fill() }
        let v = min(1, max(0, doubleValue)), s = min(selected, v)
        part(0, v - s, selected > 0 ? Theme.green.withAlphaComponent(0.35) : Theme.green)
        if s > 0 { part(v - s, v, Theme.fill) }
    }
}

/// Ligne sélectionnée en menthe, au lieu du bleu du système.
final class MintRow: NSTableRowView {
    override var isEmphasized: Bool { get { false } set {} }
    override func drawSelection(in dirtyRect: NSRect) { Theme.mint.setFill(); NSBezierPath(roundedRect: bounds.insetBy(dx: 10, dy: 0), xRadius: 6, yRadius: 6).fill() }
}

/// Voile menthe qui se fond dans le haut de la fenêtre.
final class Veil: NSView {
    override func draw(_ dirtyRect: NSRect) { NSGradient(starting: Theme.veil.withAlphaComponent(0), ending: Theme.veil)?.draw(in: bounds, angle: 90) }
    override func hitTest(_ p: NSPoint) -> NSView? { nil }
}

/// Encadré menthe : un conseil et le bouton qui va avec.
final class Tip: NSView {
    init(_ text: String, _ button: NSButton) {
        super.init(frame: .zero)
        let icon = NSImageView(image: NSImage(systemSymbolName: "lock.open", accessibilityDescription: nil)!); icon.contentTintColor = Theme.green
        let l = NSTextField(wrappingLabelWithString: text); l.font = .systemFont(ofSize: 12); l.isSelectable = false
        let s = NSStackView(views: [icon, l, button]); s.spacing = 12; s.translatesAutoresizingMaskIntoConstraints = false; addSubview(s)
        button.setContentCompressionResistancePriority(.required, for: .horizontal); button.setContentHuggingPriority(.required, for: .horizontal)
        l.setContentCompressionResistancePriority(.init(400), for: .horizontal)
        NSLayoutConstraint.activate([s.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 16), s.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -14),
                                     s.topAnchor.constraint(equalTo: topAnchor, constant: 11), s.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -11), icon.widthAnchor.constraint(equalToConstant: 18)])
    }
    required init?(coder: NSCoder) { fatalError() }
    override func draw(_ dirtyRect: NSRect) { Theme.mint.setFill(); NSBezierPath(roundedRect: bounds, xRadius: 12, yRadius: 12).fill() }
}

extension NSWindow {
    /// Titre et sous-titre centrés sous le voile, communs à toutes les fenêtres.
    func dress(_ headline: NSTextField, _ subtitle: NSTextField, side: CGFloat = 28) {
        let c = contentView!, veil = Veil()
        titleVisibility = .hidden; titlebarAppearsTransparent = true; isReleasedWhenClosed = false
        headline.font = .systemFont(ofSize: 26, weight: .semibold); subtitle.font = .systemFont(ofSize: 13); subtitle.textColor = .secondaryLabelColor
        for f in [headline, subtitle] {
            f.alignment = .center; f.lineBreakMode = .byTruncatingMiddle; f.setContentCompressionResistancePriority(.init(1), for: .horizontal)
        }
        for v in [veil, headline, subtitle] as [NSView] { v.translatesAutoresizingMaskIntoConstraints = false; c.addSubview(v) }
        NSLayoutConstraint.activate([
            veil.topAnchor.constraint(equalTo: c.topAnchor), veil.leadingAnchor.constraint(equalTo: c.leadingAnchor), veil.trailingAnchor.constraint(equalTo: c.trailingAnchor), veil.heightAnchor.constraint(equalToConstant: 170),
            headline.topAnchor.constraint(equalTo: c.topAnchor, constant: 38), headline.leadingAnchor.constraint(equalTo: c.leadingAnchor, constant: side), headline.trailingAnchor.constraint(equalTo: c.trailingAnchor, constant: -side),
            subtitle.topAnchor.constraint(equalTo: headline.bottomAnchor, constant: 4), subtitle.leadingAnchor.constraint(equalTo: c.leadingAnchor, constant: 28), subtitle.trailingAnchor.constraint(equalTo: c.trailingAnchor, constant: -28),
        ])
    }
}

/// Bas de fenêtre : l'état de la sélection, puis les boutons, le tout centré.
func footer(_ label: NSTextField?, _ buttons: [NSView]) -> NSStackView {
    let row = NSStackView(views: buttons); row.spacing = 10
    let s = NSStackView(views: (label.map { [$0] } ?? []) + [row]); s.orientation = .vertical; s.alignment = .centerX; s.spacing = 10
    if let l = label { l.alignment = .center; l.font = .monospacedDigitSystemFont(ofSize: 13, weight: .medium); l.lineBreakMode = .byTruncatingTail }
    return s
}
