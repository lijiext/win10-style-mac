import AppKit

class FlippedView: NSView {
    // Since the macOS 14 SDK a view no longer clips its drawing to its bounds and may get a dirtyRect larger
    // than itself. Every view here fills its dirtyRect with its background, so without clipping a view
    // painted over the siblings drawn before it: the ribbon body erased the title bar and the tab strip.
    override init(frame: NSRect) {
        super.init(frame: frame)
        clipsToBounds = true
    }
    required init?(coder: NSCoder) {
        super.init(coder: coder)
        clipsToBounds = true
    }

    override var isFlipped: Bool { true }
    var bg: NSColor? { didSet { needsDisplay = true } }
    override func draw(_ dirtyRect: NSRect) {
        if let bg { fillRect(dirtyRect, bg) }
    }
}

/// View tracking hover / pressed state. Subclasses draw themselves.
class HoverView: FlippedView {
    var isHovered = false { didSet { if oldValue != isHovered { needsDisplay = true; hoverChanged() } } }
    var isPressed = false { didSet { if oldValue != isPressed { needsDisplay = true } } }
    var onClick: ((HoverView) -> Void)?
    var fireOnMouseDown = false
    var isEnabledCheck: () -> Bool = { true }
    var enabled: Bool { isEnabledCheck() }
    private var area: NSTrackingArea?

    func hoverChanged() {}

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let a = area { removeTrackingArea(a) }
        let a = NSTrackingArea(rect: .zero, options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect], owner: self, userInfo: nil)
        addTrackingArea(a)
        area = a
    }

    override func mouseEntered(with event: NSEvent) { isHovered = true }
    override func mouseExited(with event: NSEvent) { isHovered = false }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func mouseDown(with event: NSEvent) {
        guard enabled else { return }
        if fireOnMouseDown {
            isPressed = true
            onClick?(self)
            isPressed = false
            return
        }
        isPressed = true
        var inside = true
        while let e = window?.nextEvent(matching: [.leftMouseDragged, .leftMouseUp]) {
            let pt = convert(e.locationInWindow, from: nil)
            inside = bounds.contains(pt)
            isPressed = inside
            if e.type == .leftMouseUp { break }
        }
        isPressed = false
        if inside { onClick?(self) }
    }
}

/// Icon-only toolbar button (nav arrows, refresh, ribbon chevron...).
final class GlyphButton: HoverView {
    enum Style { case flat, boxed, caption, captionClose }
    var style: Style = .boxed
    var drawGlyph: (NSRect, NSColor) -> Void = { _, _ in }
    var useHoverGlyphColor = true

    override func draw(_ dirtyRect: NSRect) {
        let en = enabled
        switch style {
        case .boxed:
            if en && isPressed { drawHighlight(bounds, fill: W10.selFill, border: W10.selBorder) }
            else if en && isHovered { drawHighlight(bounds, fill: W10.hoverFill, border: W10.hoverBorder) }
        case .flat:
            break
        case .caption:
            if isPressed { fillRect(bounds, W10.captionPressed) } else if isHovered { fillRect(bounds, W10.captionHover) }
        case .captionClose:
            if isPressed { fillRect(bounds, W10.closeRedPressed) } else if isHovered { fillRect(bounds, W10.closeRed) }
        }
        var color = en ? W10.glyph : W10.glyphDisabled
        if en && isHovered && useHoverGlyphColor && style == .flat { color = W10.glyphHover }
        if style == .captionClose && (isHovered || isPressed) { color = .white }
        drawGlyph(bounds, color)
    }
}

/// Win10 push button used in dialogs.
final class PushButton: HoverView {
    var title: String { didSet { needsDisplay = true } }
    var isDefault = false { didSet { needsDisplay = true } }

    init(_ title: String, isDefault: Bool = false, action: @escaping () -> Void) {
        self.title = title
        self.isDefault = isDefault
        super.init(frame: NSRect(x: 0, y: 0, width: max(75, title.width() + 20), height: 23))
        onClick = { _ in action() }
    }
    required init?(coder: NSCoder) { fatalError() }

    override func draw(_ dirtyRect: NSRect) {
        let en = enabled
        var fill = W10.buttonFill, border = W10.buttonBorder
        if !en { fill = W10.buttonDisabledFill; border = W10.buttonDisabledBorder }
        else if isPressed { fill = W10.buttonPressFill; border = W10.buttonPressBorder }
        else if isHovered { fill = W10.buttonHoverFill; border = W10.accent }
        else if isDefault { border = W10.accent }
        fillRect(bounds, fill)
        strokeRect(bounds, border)
        if isDefault && en && !isPressed && !isHovered { strokeRect(bounds.insetBy(dx: 1, dy: 1), W10.accent) }
        title.draw(in: bounds, color: en ? W10.text : W10.textDisabled, align: .center)
    }
}

/// Win10 checkbox (13px box + label).
final class CheckBox: HoverView {
    var title: String
    var getValue: () -> Bool
    var setValue: (Bool) -> Void
    var font = W10.ui

    init(_ title: String, get: @escaping () -> Bool, set: @escaping (Bool) -> Void) {
        self.title = title
        self.getValue = get
        self.setValue = set
        super.init(frame: NSRect(x: 0, y: 0, width: 13 + 6 + title.width() + 4, height: 20))
        onClick = { [weak self] _ in
            guard let self else { return }
            self.setValue(!self.getValue())
            self.needsDisplay = true
        }
    }
    required init?(coder: NSCoder) { fatalError() }

    override func draw(_ dirtyRect: NSRect) {
        let en = enabled
        let box = NSRect(x: 1, y: round(bounds.midY - 6.5), width: 13, height: 13)
        fillRect(box, isPressed ? W10.controlPressed : W10.controlBox)
        strokeRect(box, !en ? W10.controlDisabled : (isHovered || isPressed ? W10.accent : W10.control))
        if getValue() { Glyph.check(box.insetBy(dx: 1.5, dy: 1.5), color: en ? (isHovered ? W10.accent : W10.control) : W10.textDisabled, width: 1.6) }
        title.draw(in: NSRect(x: 20, y: 0, width: bounds.width - 20, height: bounds.height), font: font, color: en ? W10.text : W10.textDisabled)
    }
}

/// Win10 radio button.
final class RadioButton: HoverView {
    var title: String
    var isOn: () -> Bool

    init(_ title: String, isOn: @escaping () -> Bool, action: @escaping () -> Void) {
        self.title = title
        self.isOn = isOn
        super.init(frame: NSRect(x: 0, y: 0, width: 20 + title.width() + 4, height: 20))
        onClick = { v in action(); v.superview?.subviews.forEach { $0.needsDisplay = true } }
    }
    required init?(coder: NSCoder) { fatalError() }

    override func draw(_ dirtyRect: NSRect) {
        let r = NSRect(x: 1, y: round(bounds.midY - 6.5), width: 13, height: 13)
        let c = NSBezierPath(ovalIn: r.insetBy(dx: 0.5, dy: 0.5))
        W10.controlBox.setFill(); c.fill()
        (isHovered ? W10.accent : W10.control).setStroke(); c.lineWidth = 1; c.stroke()
        if isOn() {
            let d = NSBezierPath(ovalIn: r.insetBy(dx: 3.5, dy: 3.5))
            (isHovered ? W10.accent : W10.control).setFill(); d.fill()
        }
        title.draw(in: NSRect(x: 20, y: 0, width: bounds.width - 20, height: bounds.height))
    }
}

/// Text field wrapped in a Win10 border.
final class TextBox: FlippedView, NSTextFieldDelegate {
    let field = NSTextField()
    var focused = false { didSet { needsDisplay = true } }
    var borderColor = W10.fieldBorder
    var onCommit: ((String) -> Void)?
    var onChange: ((String) -> Void)?
    var onCancel: (() -> Void)?
    var onFocusLost: (() -> Void)?

    override init(frame: NSRect) {
        super.init(frame: frame)
        field.isBordered = false
        field.drawsBackground = false
        field.focusRingType = .none
        field.font = W10.ui
        field.delegate = self
        field.cell?.isScrollable = true
        field.cell?.wraps = false
        field.cell?.usesSingleLineMode = true
        addSubview(field)
    }
    required init?(coder: NSCoder) { fatalError() }

    var string: String {
        get { field.stringValue }
        set { field.stringValue = newValue }
    }

    override func setFrameSize(_ newSize: NSSize) {
        super.setFrameSize(newSize)
        placeField()
    }

    override func layout() {
        super.layout()
        placeField()
    }

    private func placeField() {
        let h: CGFloat = 16
        field.frame = NSRect(x: 4, y: round((bounds.height - h) / 2), width: max(0, bounds.width - 8), height: h)
    }

    override func draw(_ dirtyRect: NSRect) {
        fillRect(bounds, W10.bg)
        strokeRect(bounds, focused ? W10.accent : borderColor)
    }

    override func mouseDown(with event: NSEvent) { window?.makeFirstResponder(field) }

    func controlTextDidBeginEditing(_ obj: Notification) { focused = true }
    func controlTextDidEndEditing(_ obj: Notification) {
        focused = false
        onFocusLost?()
    }
    func controlTextDidChange(_ obj: Notification) { onChange?(field.stringValue) }

    func control(_ control: NSControl, textView: NSTextView, doCommandBy sel: Selector) -> Bool {
        if sel == #selector(NSResponder.insertNewline(_:)) { onCommit?(field.stringValue); return onCommit != nil }
        if sel == #selector(NSResponder.cancelOperation(_:)) { onCancel?(); return onCancel != nil }
        return false
    }
}

/// Plain label.
final class Label: FlippedView {
    var text: String { didSet { needsDisplay = true } }
    var color: NSColor = W10.text { didSet { needsDisplay = true } }
    var font: NSFont = W10.ui
    var wraps = false
    var align: NSTextAlignment = .left

    init(_ text: String, frame: NSRect = .zero) {
        self.text = text
        super.init(frame: frame)
    }
    required init?(coder: NSCoder) { fatalError() }

    override func draw(_ dirtyRect: NSRect) {
        if wraps { text.drawWrapped(in: bounds, font: font, color: color, align: align, maxLines: 20) }
        else { text.draw(in: bounds, font: font, color: color, align: align) }
    }
}

/// Green Win10 progress bar.
final class ProgressBar: FlippedView {
    var value: Double = 0 { didSet { needsDisplay = true } }
    var color = W10.progressGreen
    override func draw(_ dirtyRect: NSRect) {
        fillRect(bounds, W10.progressTrack)
        strokeRect(bounds, W10.progressBorder)
        let w = (bounds.width - 2) * CGFloat(max(0, min(1, value)))
        fillRect(NSRect(x: 1, y: 1, width: w, height: bounds.height - 2), color)
    }
}

/// Horizontal separator line.
final class SeparatorLine: FlippedView {
    override func draw(_ dirtyRect: NSRect) { hline(0, bounds.width, 0, W10.ribbonBorder) }
}

/// Classic always-visible Win10 scroll bar (17px, arrows, gray thumb).
final class W10Scroller: NSScroller {
    private var hoverThumb = false
    private var area: NSTrackingArea?
    private let arrowLen: CGFloat = 17

    override class var isCompatibleWithOverlayScrollers: Bool { false }
    override class func scrollerWidth(for controlSize: NSControl.ControlSize, scrollerStyle: NSScroller.Style) -> CGFloat { 17 }

    private var vertical: Bool { bounds.height >= bounds.width }

    override func rect(for partCode: NSScroller.Part) -> NSRect {
        let b = bounds
        switch partCode {
        case .knobSlot:
            return vertical ? NSRect(x: 0, y: arrowLen, width: b.width, height: max(0, b.height - 2 * arrowLen))
                            : NSRect(x: arrowLen, y: 0, width: max(0, b.width - 2 * arrowLen), height: b.height)
        case .knob:
            let slot = rect(for: .knobSlot)
            let len = vertical ? slot.height : slot.width
            let knobLen = max(17, len * knobProportion)
            let pos = (len - knobLen) * CGFloat(doubleValue)
            return vertical ? NSRect(x: 0, y: slot.minY + pos, width: b.width, height: knobLen)
                            : NSRect(x: slot.minX + pos, y: 0, width: knobLen, height: b.height)
        case .decrementPage, .incrementPage, .noPart:
            return super.rect(for: partCode)
        default:
            return super.rect(for: partCode)
        }
    }

    override func draw(_ dirtyRect: NSRect) {
        fillRect(bounds, W10.scrollTrack)
        let enabledScroll = knobProportion < 1 && isEnabled
        let arrowColor = enabledScroll ? W10.scrollArrow : W10.scrollArrowDisabled
        if vertical {
            Glyph.chevron(NSRect(x: 0, y: 0, width: bounds.width, height: arrowLen), dir: "u", color: arrowColor, size: 3.5, width: 1.3)
            Glyph.chevron(NSRect(x: 0, y: bounds.height - arrowLen, width: bounds.width, height: arrowLen), dir: "d", color: arrowColor, size: 3.5, width: 1.3)
        } else {
            Glyph.chevron(NSRect(x: 0, y: 0, width: arrowLen, height: bounds.height), dir: "l", color: arrowColor, size: 3.5, width: 1.3)
            Glyph.chevron(NSRect(x: bounds.width - arrowLen, y: 0, width: arrowLen, height: bounds.height), dir: "r", color: arrowColor, size: 3.5, width: 1.3)
        }
        if enabledScroll {
            let k = rect(for: .knob).insetBy(dx: vertical ? 4 : 0, dy: vertical ? 0 : 4)
            fillRect(k.insetBy(dx: vertical ? 0 : 1, dy: vertical ? 1 : 0), hoverThumb ? W10.scrollThumbHover : W10.scrollThumb)
        }
    }

    override func drawKnob() {}
    override func drawKnobSlot(in slotRect: NSRect, highlight flag: Bool) {}

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let a = area { removeTrackingArea(a) }
        let a = NSTrackingArea(rect: .zero, options: [.mouseMoved, .mouseEnteredAndExited, .activeAlways, .inVisibleRect], owner: self, userInfo: nil)
        addTrackingArea(a)
        area = a
    }

    override func mouseMoved(with event: NSEvent) {
        let p = convert(event.locationInWindow, from: nil)
        let h = rect(for: .knob).contains(p)
        if h != hoverThumb { hoverThumb = h; needsDisplay = true }
    }
    override func mouseExited(with event: NSEvent) { hoverThumb = false; needsDisplay = true }

    override func mouseDown(with event: NSEvent) {
        let p = convert(event.locationInWindow, from: nil)
        guard let sv = superview as? NSScrollView, let doc = sv.documentView else { super.mouseDown(with: event); return }
        let inDec = vertical ? p.y < arrowLen : p.x < arrowLen
        let inInc = vertical ? p.y > bounds.height - arrowLen : p.x > bounds.width - arrowLen
        let knob = rect(for: .knob)
        if inDec || inInc {
            let step: CGFloat = inDec ? -40 : 40
            scrollBy(sv, doc, step)
            return
        }
        if !knob.contains(p) {
            // page scroll
            let before = vertical ? p.y < knob.minY : p.x < knob.minX
            let page = (vertical ? sv.contentView.bounds.height : sv.contentView.bounds.width) * 0.9
            scrollBy(sv, doc, before ? -page : page)
            return
        }
        // drag knob
        let slot = rect(for: .knobSlot)
        let startP = p
        let startVal = doubleValue
        let travel = (vertical ? slot.height - knob.height : slot.width - knob.width)
        while let e = window?.nextEvent(matching: [.leftMouseDragged, .leftMouseUp]) {
            let q = convert(e.locationInWindow, from: nil)
            let delta = vertical ? q.y - startP.y : q.x - startP.x
            let v = travel > 0 ? startVal + Double(delta / travel) : 0
            let clamped = max(0, min(1, v))
            let cv = sv.contentView
            if vertical {
                let maxY = max(0, doc.frame.height - cv.bounds.height)
                cv.scroll(to: NSPoint(x: cv.bounds.minX, y: CGFloat(clamped) * maxY))
            } else {
                let maxX = max(0, doc.frame.width - cv.bounds.width)
                cv.scroll(to: NSPoint(x: CGFloat(clamped) * maxX, y: cv.bounds.minY))
            }
            sv.reflectScrolledClipView(cv)
            if e.type == .leftMouseUp { break }
        }
    }

    private func scrollBy(_ sv: NSScrollView, _ doc: NSView, _ d: CGFloat) {
        let cv = sv.contentView
        var o = cv.bounds.origin
        if vertical { o.y = max(0, min(doc.frame.height - cv.bounds.height, o.y + d)) }
        else { o.x = max(0, min(doc.frame.width - cv.bounds.width, o.x + d)) }
        cv.scroll(to: o)
        sv.reflectScrolledClipView(cv)
    }
}

extension NSScrollView {
    static func w10(document: NSView, horizontal: Bool = false) -> NSScrollView {
        let sv = NSScrollView()
        sv.scrollerStyle = .legacy
        sv.hasVerticalScroller = true
        sv.hasHorizontalScroller = horizontal
        sv.autohidesScrollers = true
        sv.verticalScroller = W10Scroller()
        if horizontal { sv.horizontalScroller = W10Scroller() }
        sv.drawsBackground = true
        sv.backgroundColor = W10.bg
        sv.borderType = .noBorder
        sv.documentView = document
        sv.automaticallyAdjustsContentInsets = false
        sv.contentInsets = NSEdgeInsetsZero
        return sv
    }
}

/// Invisible draggable splitter.
final class Splitter: FlippedView {
    var onDrag: ((CGFloat) -> Void)?
    var line: NSColor?
    override func resetCursorRects() { addCursorRect(bounds, cursor: .resizeLeftRight) }
    override func draw(_ dirtyRect: NSRect) {
        if let line { vline(floor(bounds.midX), 0, bounds.height, line) }
    }
    override func mouseDown(with event: NSEvent) {
        var last = event.locationInWindow.x
        while let e = window?.nextEvent(matching: [.leftMouseDragged, .leftMouseUp]) {
            let x = e.locationInWindow.x
            onDrag?(x - last)
            last = x
            if e.type == .leftMouseUp { break }
        }
    }
}
