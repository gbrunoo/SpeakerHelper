import AppKit
import SpeakerHelperCore

/// Borderless window above the menu bar and Dock that takes the keyboard at once.
final class OverlayWindow: NSWindow {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { true }
}

/// Paints shapes in points with y down; `liveOnly` picks which list.
class ShapesView: NSView {
    weak var model: DrawModel?
    var liveOnly = false
    override var isFlipped: Bool { true }
    override var isOpaque: Bool { false }

    override func draw(_ dirtyRect: NSRect) {
        guard let model, let ctx = NSGraphicsContext.current?.cgContext else { return }
        let scale = window?.backingScaleFactor ?? 2
        if liveOnly {
            for (i, s) in model.live.enumerated() {
                s.draw(in: ctx, scale: scale, caret: model.editing != nil && i == model.live.count - 1)
            }
        } else {
            for s in model.shapes { s.draw(in: ctx, scale: scale) }
        }
    }
}

/// Top view: takes every mouse and key event and hands it to the model.
final class InputView: ShapesView {
    var onAction: ((DrawAction) -> Void)?
    override var acceptsFirstResponder: Bool { true }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    private var lastScroll = Date.distantPast

    func point(_ e: NSEvent) -> CGPoint { convert(e.locationInWindow, from: nil) }

    static func mods(_ f: NSEvent.ModifierFlags) -> Modifiers {
        var m: Modifiers = []
        if f.contains(.shift) { m.insert(.shift) }
        if f.contains(.control) { m.insert(.control) }
        if f.contains(.option) { m.insert(.option) }
        if f.contains(.command) { m.insert(.command) }
        return m
    }

    override func mouseDown(with e: NSEvent) { onAction?(model!.mouseDown(point(e), Self.mods(e.modifierFlags))) }
    override func mouseDragged(with e: NSEvent) { onAction?(model!.mouseDragged(point(e))) }
    override func mouseUp(with e: NSEvent) { onAction?(model!.mouseUp(point(e))) }
    override func mouseMoved(with e: NSEvent) { model?.mouse = point(e) }
    override func rightMouseDown(with e: NSEvent) { onAction?(model!.rightMouseDown(point(e), Self.mods(e.modifierFlags))) }
    override func rightMouseDragged(with e: NSEvent) { if e.modifierFlags.contains(.control) { mouseDragged(with: e) } }
    override func rightMouseUp(with e: NSEvent) { if e.modifierFlags.contains(.control) { mouseUp(with: e) } }
    override func menu(for event: NSEvent) -> NSMenu? { nil } // no context menu on Ctrl+click

    override func scrollWheel(with e: NSEvent) {
        let dy = e.hasPreciseScrollingDeltas ? e.scrollingDeltaY : e.deltaY
        guard dy != 0, Date().timeIntervalSince(lastScroll) > 0.04 else { return } // trackpads send bursts
        lastScroll = Date()
        let up = e.isDirectionInvertedFromDevice ? dy < 0 : dy > 0
        onAction?(model!.scroll(up ? 1 : -1))
    }

    static func keyName(_ e: NSEvent, editing: Bool) -> String {
        switch Int(e.keyCode) {
        case 53: return "escape"
        case 48: return "tab"
        case 36, 76: return "return"
        case 51: return "backspace"
        default: break
        }
        let cmd = e.modifierFlags.contains(.command) || e.modifierFlags.contains(.control)
        if editing && !cmd { return e.characters ?? "" }
        return (e.charactersIgnoringModifiers ?? "").lowercased()
    }

    override func keyDown(with e: NSEvent) {
        guard let model else { return }
        onAction?(model.keyDown(Self.keyName(e, editing: model.editing != nil), Self.mods(e.modifierFlags), isRepeat: e.isARepeat))
    }

    override func keyUp(with e: NSEvent) { if e.keyCode == 48 { model?.keyUp("tab") } }
    override func performKeyEquivalent(with e: NSEvent) -> Bool {
        // Cmd+Z / Cmd+S etc. belong to draw mode, not to the (hidden) app menu.
        guard window?.firstResponder === self else { return false }
        keyDown(with: e)
        return true
    }
}

final class Overlay {
    let model: DrawModel
    let shot: Shot
    private let window: OverlayWindow
    private let shapesView = ShapesView()
    private let inputView = InputView()
    private let hud = NSTextField(labelWithString: "")
    private let hudBox = NSView()
    private let flash = NSView()
    private var hudTimer: Timer?
    private let previousApp = NSWorkspace.shared.frontmostApplication
    var onClose: (() -> Void)?
    var onExport: ((Overlay) -> Void)?
    private(set) var closed = false

    init(cfg: Config, shot: Shot) {
        model = DrawModel(cfg: cfg)
        self.shot = shot
        window = OverlayWindow(contentRect: shot.frame, styleMask: [.borderless], backing: .buffered, defer: false)
        window.level = .screenSaver // above the menu bar and the Dock
        window.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary]
        window.hasShadow = false
        window.isOpaque = true
        window.backgroundColor = .black
        window.isReleasedWhenClosed = false
        window.acceptsMouseMovedEvents = true

        let root = NSView(frame: NSRect(origin: .zero, size: shot.frame.size))
        root.wantsLayer = true
        root.layer?.contentsGravity = .resize
        root.layer?.contents = shot.image ?? Overlay.placeholder(shot)
        window.contentView = root
        for v in [shapesView, inputView] as [ShapesView] {
            v.model = model
            v.frame = root.bounds
            v.autoresizingMask = [.width, .height]
            root.addSubview(v)
        }
        inputView.liveOnly = true
        inputView.onAction = { [weak self] in self?.handle($0) }

        hudBox.wantsLayer = true
        hudBox.layer?.backgroundColor = NSColor(white: 0.12, alpha: 1).cgColor
        hudBox.layer?.cornerRadius = 6
        hudBox.layer?.borderWidth = 2
        hud.font = .boldSystemFont(ofSize: 15)
        hud.textColor = .white
        hud.maximumNumberOfLines = 0
        hud.preferredMaxLayoutWidth = shot.frame.width * 0.6
        hudBox.addSubview(hud)
        hudBox.isHidden = true
        root.addSubview(hudBox)

        flash.wantsLayer = true
        flash.layer?.backgroundColor = NSColor.white.cgColor
        flash.frame = root.bounds
        flash.autoresizingMask = [.width, .height]
        flash.alphaValue = 0
        root.addSubview(flash)
        NSCursor.crosshair.set()
    }

    static func placeholder(_ shot: Shot) -> CGImage? {
        let W = Int(shot.frame.width), H = Int(shot.frame.height)
        guard let ctx = Export.rgbaContext(width: W, height: H) else { return nil }
        ctx.setFillColor(RGB(parsing: "#2b2f3a")!.cg())
        ctx.fill(CGRect(x: 0, y: 0, width: W, height: H))
        ctx.setStrokeColor(RGB(parsing: "#353a47")!.cg())
        for x in stride(from: 0, to: W, by: 80) { ctx.stroke(CGRect(x: x, y: -1, width: 0, height: H + 2)) }
        for y in stride(from: 0, to: H, by: 80) { ctx.stroke(CGRect(x: -1, y: y, width: W + 2, height: 0)) }
        return ctx.makeImage()
    }

    func show() {
        window.setFrame(shot.frame, display: true)
        NSApp.activate()
        window.makeKeyAndOrderFront(nil)
        window.makeFirstResponder(inputView)
        applyCursor()
        if !shot.problem.isEmpty { showHud(shot.problem, seconds: 8, force: true) } else {
            showHud("Draw  •  Esc to exit  •  Ctrl+S to copy")
        }
    }

    private func applyCursor() {
        switch model.cfg.string("behavior", "cursor") {
        case "default", "arrow": NSCursor.arrow.set()
        case "pointer", "hand": NSCursor.pointingHand.set()
        case "none": NSCursor.hide()
        default: NSCursor.crosshair.set()
        }
    }

    func close() {
        guard !closed else { return }
        closed = true
        hudTimer?.invalidate()
        NSCursor.unhide()
        window.orderOut(nil)
        NSCursor.arrow.set()
        if let p = previousApp, p.processIdentifier != ProcessInfo.processInfo.processIdentifier { p.activate() }
        onClose?()
    }

    func handle(_ a: DrawAction) {
        switch a {
        case .none: break
        case .redraw:
            inputView.needsDisplay = true
            shapesView.needsDisplay = true
            updateBoard()
        case .close: close()
        case .export:
            inputView.needsDisplay = true
            shapesView.needsDisplay = true
            onExport?(self)
        }
        if let h = model.takeHint() { showHud(h) }
    }

    private func updateBoard() {
        let root = window.contentView!
        if let c = model.boardColor {
            root.layer?.contents = nil
            root.layer?.backgroundColor = c.cg()
        } else if root.layer?.contents == nil {
            root.layer?.contents = shot.image ?? Overlay.placeholder(shot)
        }
    }

    /// Frozen screen at full resolution + drawing.
    func renderExport() -> CGImage? {
        let W = shot.image?.width ?? Int(shot.frame.width * shot.scale)
        let H = shot.image?.height ?? Int(shot.frame.height * shot.scale)
        return Export.render(background: shot.image, board: model.boardColor, pixelSize: (W, H),
                             scale: Double(W) / shot.frame.width, shapes: model.shapes,
                             supersample: model.cfg.int("export", "supersample"))
    }

    func doFlash() {
        flash.alphaValue = 1
        NSAnimationContext.runAnimationGroup { ctx in
            ctx.duration = 0.18
            flash.animator().alphaValue = 0
        }
    }

    func showHud(_ text: String, seconds: Double? = nil, force: Bool = false) {
        guard force || model.cfg.bool("behavior", "show_hints") else { return }
        hud.stringValue = text
        hud.sizeToFit()
        let size = hud.fittingSize
        let top = window.contentView!.bounds.height
        hudBox.frame = NSRect(x: 20, y: top - 18 - size.height - 12, width: size.width + 24, height: size.height + 12)
        hud.frame = NSRect(x: 12, y: 6, width: size.width, height: size.height)
        hudBox.layer?.borderColor = model.color.cg()
        hudBox.isHidden = false
        hudTimer?.invalidate()
        hudTimer = Timer.scheduledTimer(withTimeInterval: seconds ?? model.cfg.double("behavior", "hint_seconds"), repeats: false) {
            [weak self] _ in self?.hudBox.isHidden = true
        }
    }

    // Test hook: deliver a synthetic event to the input view.
    func send(_ e: NSEvent) {
        switch e.type {
        case .leftMouseDown: inputView.mouseDown(with: e)
        case .leftMouseDragged: inputView.mouseDragged(with: e)
        case .leftMouseUp: inputView.mouseUp(with: e)
        case .rightMouseDown: inputView.rightMouseDown(with: e)
        case .keyDown: inputView.keyDown(with: e)
        case .keyUp: inputView.keyUp(with: e)
        default: break
        }
    }

    var contentHeight: Double { window.contentView!.bounds.height }
    var windowNumber: Int { window.windowNumber }
}
