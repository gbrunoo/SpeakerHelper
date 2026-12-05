import CoreGraphics
import Foundation

public struct Modifiers: OptionSet, Sendable {
    public let rawValue: Int
    public init(rawValue: Int) { self.rawValue = rawValue }
    public static let shift = Modifiers(rawValue: 1), control = Modifiers(rawValue: 2)
    public static let option = Modifiers(rawValue: 4), command = Modifiers(rawValue: 8)
}

/// What the view must do after an input event.
public enum DrawAction: Equatable {
    case none, redraw, close, export
}

/// Draw mode without any window: shapes, tools, undo, keys. The overlay view
/// feeds it mouse and key events and paints `shapes` + `live`.
public final class DrawModel {
    public let cfg: Config
    public private(set) var shapes: [Shape] = []
    public private(set) var redoStack: [Shape] = []
    public private(set) var cleared: [Shape] = []
    public private(set) var current: Shape? = nil
    public private(set) var editing: TextShape? = nil
    public private(set) var stepsMode = false
    public private(set) var board: String? = nil // "whiteboard" | "blackboard"
    public private(set) var color: RGB
    public private(set) var width: Double
    public private(set) var textSize: Double
    public private(set) var stepRadius: Double
    public var tabHeld = false
    public var mouse = CGPoint.zero
    public private(set) var hint: String? = nil
    private var press = CGPoint.zero, smooth = CGPoint.zero, currentStepIndex: Int? = nil

    public init(cfg: Config) {
        self.cfg = cfg
        color = cfg.color("pen", "color")
        width = cfg.double("pen", "width")
        textSize = cfg.double("text", "size")
        stepRadius = cfg.double("steps", "radius")
    }

    /// Shape being drawn and text being typed (painted above `shapes`).
    public var live: [Shape] {
        var out: [Shape] = []
        if let c = current { out.append(c) }
        if let t = editing { out.append(.text(t)) }
        return out
    }

    public var boardColor: RGB? { board.map { cfg.color("board", $0) } }

    public var status: String {
        stepsMode ? "Steps  •  next \(nextStep)  •  size \(fmt(stepRadius))" : "Pen  •  \(fmt(width)) pt"
    }

    public var nextStep: Int {
        Geometry.nextStepNumber(shapes.compactMap { $0.step?.number }, startAt: cfg.int("steps", "start_at"))
    }

    // MARK: mouse

    public func mouseDown(_ p: CGPoint, _ mods: Modifiers) -> DrawAction {
        mouse = p
        press = p
        if editing != nil { commitText(); return .redraw }
        if stepsMode {
            let c = cfg
            let fill = c.string("steps", "fill").isEmpty ? color : c.color("steps", "fill")
            let s = Step(center: p, tip: nil, number: nextStep, radius: stepRadius, fill: fill,
                         textColor: c.color("steps", "text_color"), outlineColor: c.color("steps", "outline_color"),
                         outlineWidth: c.double("steps", "outline_width"), family: c.string("steps", "font_family"),
                         bold: c.bool("steps", "font_bold"), fontScale: c.double("steps", "font_scale"),
                         shadow: c.bool("steps", "shadow"), shadowColor: c.color("steps", "shadow_color"),
                         shadowOpacity: c.double("steps", "shadow_opacity"), shadowBlur: c.double("steps", "shadow_blur"),
                         shadowDx: c.double("steps", "shadow_offset_x"), shadowDy: c.double("steps", "shadow_offset_y"))
            push(.step(s)) // saved at once; dragging only points it
            currentStepIndex = shapes.count - 1
            hint = status
            return .redraw
        }
        let ctrl = mods.contains(.control) || mods.contains(.command), shift = mods.contains(.shift)
        if ctrl && shift {
            current = .line(Line(color: color, width: width, p0: p, p1: p, arrow: true,
                                 headLength: cfg.double("arrow", "head_length"), headWidth: cfg.double("arrow", "head_width"),
                                 headMin: cfg.double("arrow", "head_min"), headAtStart: cfg.string("arrow", "head_at") == "start"))
        } else if ctrl {
            current = .box(Box(color: color, width: width, p0: p, p1: p))
        } else if shift {
            current = .line(Line(color: color, width: width, p0: p, p1: p))
        } else if tabHeld {
            current = .box(Box(color: color, width: width, p0: p, p1: p, ellipse: true))
        } else {
            current = .stroke(Stroke(color: color, width: width, points: [p]))
            smooth = p
        }
        return .redraw
    }

    public func mouseDragged(_ p: CGPoint) -> DrawAction {
        mouse = p
        if let i = currentStepIndex, case .step(var s) = shapes[i] {
            let (c, tip) = Geometry.placeStep(press: press, current: p, pointerAtStart: cfg.string("steps", "pointer_at") == "start")
            s.center = c
            s.tip = Geometry.stepTip(center: c, radius: s.radius, at: tip)
            shapes[i] = .step(s)
            return .redraw
        }
        guard let cur = current else { return .none }
        switch cur {
        case .stroke(var s):
            let q = Geometry.stabilize(smooth, p, strength: cfg.double("pen", "stabilizer"))
            smooth = q
            let last = s.points.last!
            guard hypot(q.x - last.x, q.y - last.y) >= cfg.double("pen", "min_point_distance") else { return .none }
            s.points.append(q)
            current = .stroke(s)
        case .line(var l): l.p1 = p; current = .line(l)
        case .box(var b): b.p1 = p; current = .box(b)
        default: break
        }
        return .redraw
    }

    public func mouseUp(_ p: CGPoint) -> DrawAction {
        if let i = currentStepIndex {
            currentStepIndex = nil
            if case .step(var s) = shapes[i], s.tip == nil { // barely moved: round bubble at the click
                s.center = press
                shapes[i] = .step(s)
            }
            return .redraw
        }
        guard let cur = current else { return .none }
        current = nil
        switch cur {
        case .stroke(var s):
            if s.points.count > 1 && s.points.last! != p { s.points.append(p) }
            s.points = Geometry.chaikin(s.points, passes: cfg.int("pen", "smoothing"))
            push(.stroke(s))
        case .line(let l): if !l.isEmpty { push(.line(l)) }
        case .box(let b): if !b.isEmpty { push(.box(b)) }
        default: break
        }
        return .redraw
    }

    /// Right button. Ctrl+click may arrive as a right click on macOS: then it draws.
    public func rightMouseDown(_ p: CGPoint, _ mods: Modifiers) -> DrawAction {
        if mods.contains(.control) { return mouseDown(p, mods) }
        if editing != nil { commitText(); return .redraw }
        return cfg.bool("behavior", "right_click_exits") ? .close : .none
    }

    public func scroll(_ direction: Int) -> DrawAction {
        if editing != nil {
            textSize = clamp(textSize + Double(direction) * cfg.double("text", "size_step"), "text", "min_size", "max_size")
            editing!.size = textSize
        } else if stepsMode {
            stepRadius = clamp(stepRadius + Double(direction) * cfg.double("steps", "radius_step"), "steps", "min_radius", "max_radius")
        } else {
            width = clamp(width + Double(direction) * cfg.double("pen", "width_step"), "pen", "min_width", "max_width")
        }
        hint = status
        return .redraw
    }

    // MARK: keys

    /// `key` = the character typed ("a", "+", "\r") or a name: "escape", "tab",
    /// "return", "backspace". Letters are matched lower-case.
    public func keyDown(_ key: String, _ mods: Modifiers, isRepeat: Bool = false) -> DrawAction {
        let low = key.lowercased()
        let cmd = mods.contains(.control) || mods.contains(.command)
        if editing != nil { return textKey(key, low, cmd) }
        if cmd {
            switch low {
            case "z": undo()
            case "y": redo()
            case "s", "c": return .export
            default: return .none
            }
            return .redraw
        }
        switch low {
        case "escape": return .close
        case "tab": tabHeld = true; return .none
        case "+", "=": return scroll(1)
        case "-", "_": return scroll(-1)
        default: break
        }
        if isRepeat { return .none }
        if let c = cfg.colorKey(low) { color = c; hint = status; return .redraw }
        switch low {
        case "s": stepsMode.toggle(); hint = status
        case "t": startText()
        case "e": clearAll()
        case "w": board = board == "whiteboard" ? nil : "whiteboard"
        case "k": board = board == "blackboard" ? nil : "blackboard"
        default: return .none
        }
        return .redraw
    }

    public func keyUp(_ key: String) {
        if key.lowercased() == "tab" { tabHeld = false }
    }

    private func textKey(_ key: String, _ low: String, _ cmd: Bool) -> DrawAction {
        if low == "escape" { commitText(); return .redraw }
        if cmd {
            if low == "s" || low == "c" { commitText(); return .export }
            if low == "z" { _ = editing!.text.popLast() }
            return .redraw
        }
        switch low {
        case "return", "\r", "\n": editing!.text += "\n"
        case "backspace": _ = editing!.text.popLast()
        default:
            guard key.count == 1, let ch = key.unicodeScalars.first, ch.value >= 32, ch.value != 127 else { return .none }
            editing!.text += key
        }
        return .redraw
    }

    func startText() {
        editing = TextShape(color: color, origin: CGPoint(x: mouse.x, y: mouse.y - textSize / 2), text: "",
                            size: textSize, family: cfg.string("text", "font_family"), bold: cfg.bool("text", "bold"))
        hint = "Text  •  Enter = new line  •  Esc = done"
    }

    public func commitText() {
        guard var t = editing else { return }
        editing = nil
        while t.text.hasSuffix("\n") { t.text.removeLast() }
        if !t.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { push(.text(t)) }
    }

    // MARK: list

    private func push(_ s: Shape) {
        shapes.append(s)
        redoStack.removeAll()
        cleared.removeAll()
    }

    public func undo() {
        if let s = shapes.popLast() { redoStack.append(s) } else if !cleared.isEmpty { shapes = cleared; cleared = [] } // undo an "E"
        hint = status
    }

    public func redo() {
        if let s = redoStack.popLast() { shapes.append(s); hint = status }
    }

    public func clearAll() {
        cleared = shapes
        shapes = []
        redoStack = []
    }

    public func takeHint() -> String? {
        defer { hint = nil }
        return hint
    }

    private func clamp(_ v: Double, _ s: String, _ lo: String, _ hi: String) -> Double {
        min(cfg.double(s, hi), max(cfg.double(s, lo), v))
    }
}

func fmt(_ v: Double) -> String { v == v.rounded() ? String(Int(v)) : String(format: "%.1f", v) }
