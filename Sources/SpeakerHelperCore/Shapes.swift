import CoreGraphics
import CoreText
import Foundation

/// Shapes in points, origin top-left, y down. The same `draw(in:)` paints the
/// overlay view and the exported image, so the copy matches the screen.
public enum Shape: Equatable {
    case stroke(Stroke)
    case line(Line)
    case box(Box)
    case text(TextShape)
    case step(Step)

    public var step: Step? { if case .step(let s) = self { return s }; return nil }
    public var kindName: String {
        switch self {
        case .stroke: return "stroke"
        case .line(let l): return l.arrow ? "arrow" : "line"
        case .box(let b): return b.ellipse ? "ellipse" : "rect"
        case .text: return "text"
        case .step: return "step"
        }
    }
}

public struct Stroke: Equatable {
    public var color: RGB, width: Double, points: [CGPoint]
}

public struct Line: Equatable {
    public var color: RGB, width: Double, p0: CGPoint, p1: CGPoint
    public var arrow = false, headLength = 4.0, headWidth = 3.5, headMin = 14.0, headAtStart = true
    public var isEmpty: Bool { hypot(p1.x - p0.x, p1.y - p0.y) < 3 }
}

public struct Box: Equatable {
    public var color: RGB, width: Double, p0: CGPoint, p1: CGPoint, ellipse = false
    public var rect: CGRect { CGRect(x: min(p0.x, p1.x), y: min(p0.y, p1.y), width: abs(p1.x - p0.x), height: abs(p1.y - p0.y)) }
    public var isEmpty: Bool { abs(p1.x - p0.x) < 3 && abs(p1.y - p0.y) < 3 }
}

public struct TextShape: Equatable {
    public var color: RGB, origin: CGPoint, text: String, size: Double, family: String, bold: Bool
    public var lineHeight: Double { size * 1.25 }
}

public struct Step: Equatable {
    public var center: CGPoint, tip: CGPoint?, number: Int, radius: Double
    public var fill: RGB, textColor = RGB.white, outlineColor = RGB.white, outlineWidth = 0.0
    public var family = Config.font, bold = true, fontScale = 1.1
    public var shadow = true, shadowColor = RGB.black, shadowOpacity = 0.35, shadowBlur = 3.0
    public var shadowDx = 1.0, shadowDy = 2.0
}

// MARK: - geometry

public enum Geometry {
    /// Corner cutting. Keeps both end points.
    public static func chaikin(_ points: [CGPoint], passes: Int) -> [CGPoint] {
        var pts = points
        for _ in 0..<max(0, passes) {
            guard pts.count >= 3 else { break }
            var out = [pts[0]]
            for i in 0..<(pts.count - 1) {
                let a = pts[i], b = pts[i + 1]
                out.append(CGPoint(x: 0.75 * a.x + 0.25 * b.x, y: 0.75 * a.y + 0.25 * b.y))
                out.append(CGPoint(x: 0.25 * a.x + 0.75 * b.x, y: 0.25 * a.y + 0.75 * b.y))
            }
            out.append(pts[pts.count - 1])
            pts = out
        }
        return pts
    }

    /// Lazy pointer: move 1/(1+strength) of the way to the mouse.
    public static func stabilize(_ last: CGPoint, _ target: CGPoint, strength: Double) -> CGPoint {
        let k = max(0, strength)
        return CGPoint(x: last.x + (target.x - last.x) / (1 + k), y: last.y + (target.y - last.y) / (1 + k))
    }

    /// Highest number + 1, so an undone bubble frees its number.
    public static func nextStepNumber(_ numbers: [Int], startAt: Int = 1) -> Int {
        numbers.max().map { $0 + 1 } ?? startAt
    }

    /// Click-and-drag bubble: "start" = tip stays where you clicked.
    public static func placeStep(press: CGPoint, current: CGPoint, pointerAtStart: Bool) -> (center: CGPoint, tip: CGPoint) {
        pointerAtStart ? (current, press) : (press, current)
    }

    /// Arrow ends: "start" = the head is where you clicked.
    public static func tailAndTip(press: CGPoint, release: CGPoint, headAtStart: Bool) -> (tail: CGPoint, tip: CGPoint) {
        headAtStart ? (release, press) : (press, release)
    }

    public static func arrow(_ l: Line) -> (tail: CGPoint, shaftEnd: CGPoint, head: [CGPoint]) {
        let (tail, tip) = tailAndTip(press: l.p0, release: l.p1, headAtStart: l.headAtStart)
        let dx = tip.x - tail.x, dy = tip.y - tail.y
        let dist = max(hypot(dx, dy), 1)
        let ux = dx / dist, uy = dy / dist
        let len = min(max(l.headMin, l.width * l.headLength), dist)
        let half = max(l.headMin * 0.8, l.width * l.headWidth) / 2
        let bx = tip.x - ux * len, by = tip.y - uy * len
        return (tail, CGPoint(x: tip.x - ux * len * 0.85, y: tip.y - uy * len * 0.85),
                [tip, CGPoint(x: bx - uy * half, y: by + ux * half), CGPoint(x: bx + uy * half, y: by - ux * half)])
    }

    /// Circle, or a teardrop whose two sides are the tangent lines from the tip to the circle.
    public static func teardrop(center c: CGPoint, radius r: Double, tip: CGPoint?) -> [CGPoint] {
        let n = max(48, Int(r * 3))
        guard let tip else {
            return (0..<n).map { i in
                let a = 2 * Double.pi * Double(i) / Double(n)
                return CGPoint(x: c.x + r * cos(a), y: c.y + r * sin(a))
            }
        }
        let d = hypot(tip.x - c.x, tip.y - c.y)
        let theta = atan2(tip.y - c.y, tip.x - c.x)
        let alpha = acos(min(1, r / d)) // tangent points at theta +- alpha
        let a0 = theta + alpha, a1 = theta - alpha + 2 * Double.pi
        let k = max(24, Int(Double(n) * (a1 - a0) / (2 * Double.pi)))
        return [tip] + (0...k).map { i in
            let a = a0 + (a1 - a0) * Double(i) / Double(k)
            return CGPoint(x: c.x + r * cos(a), y: c.y + r * sin(a))
        }
    }

    /// Too close to the centre = plain round bubble.
    public static func stepTip(center: CGPoint, radius: Double, at p: CGPoint, minFactor: Double = 1.25) -> CGPoint? {
        hypot(p.x - center.x, p.y - center.y) >= radius * minFactor ? p : nil
    }
}

// MARK: - drawing

public extension RGB {
    func cg(_ alpha: Double = 1) -> CGColor {
        CGColor(srgbRed: Double(r) / 255, green: Double(g) / 255, blue: Double(b) / 255, alpha: alpha)
    }
}

public enum Fonts {
    public static func font(_ family: String, size: Double, bold: Bool) -> CTFont {
        let base = CTFontCreateWithName(family as CFString, size, nil)
        guard bold else { return base }
        return CTFontCreateCopyWithSymbolicTraits(base, size, nil, .traitBold, .traitBold) ?? base
    }

    static func line(_ s: String, font: CTFont, color: CGColor) -> CTLine {
        let attrs: [NSAttributedString.Key: Any] = [
            NSAttributedString.Key(kCTFontAttributeName as String): font,
            NSAttributedString.Key(kCTForegroundColorAttributeName as String): color,
        ]
        return CTLineCreateWithAttributedString(NSAttributedString(string: s, attributes: attrs))
    }

    public static func width(_ s: String, family: String, size: Double, bold: Bool) -> Double {
        Double(CTLineGetTypographicBounds(line(s, font: font(family, size: size, bold: bold), color: RGB.black.cg()), nil, nil, nil))
    }
}

public extension Shape {
    /// Draw into a context whose user space is points, origin top-left, y down.
    /// `scale` = device pixels per point (needed for the bubble sprite).
    func draw(in ctx: CGContext, scale: Double, caret: Bool = false) {
        ctx.saveGState()
        defer { ctx.restoreGState() }
        ctx.setLineCap(.round)
        ctx.setLineJoin(.round)
        switch self {
        case .stroke(let s):
            polyline(ctx, s.points, s.color, s.width)
        case .line(let l):
            if !l.arrow || l.isEmpty {
                polyline(ctx, [l.p0, l.p1], l.color, l.width)
            } else {
                let a = Geometry.arrow(l)
                polyline(ctx, [a.tail, a.shaftEnd], l.color, l.width)
                ctx.setFillColor(l.color.cg())
                ctx.setStrokeColor(l.color.cg())
                ctx.setLineWidth(1)
                ctx.addLines(between: a.head)
                ctx.closePath()
                ctx.drawPath(using: .fillStroke)
            }
        case .box(let b):
            ctx.setStrokeColor(b.color.cg())
            ctx.setLineWidth(b.width)
            ctx.setLineJoin(.miter)
            if b.ellipse { ctx.strokeEllipse(in: b.rect) } else { ctx.stroke(b.rect) }
        case .text(let t):
            drawText(ctx, t, caret: caret)
        case .step(let s):
            let (img, rect) = s.sprite(scale: scale)
            if let img { drawImageFlipped(ctx, img, rect) }
        }
    }

    /// Area the shape paints, padding included, in points.
    var bounds: CGRect {
        func around(_ pts: [CGPoint], _ pad: Double) -> CGRect {
            let xs = pts.map(\.x), ys = pts.map(\.y)
            return CGRect(x: xs.min()! - pad, y: ys.min()! - pad, width: xs.max()! - xs.min()! + 2 * pad,
                          height: ys.max()! - ys.min()! + 2 * pad)
        }
        switch self {
        case .stroke(let s): return around(s.points, s.width / 2 + 2)
        case .line(let l):
            return around([l.p0, l.p1] + (l.arrow && !l.isEmpty ? Geometry.arrow(l).head : []), l.width / 2 + 2)
        case .box(let b): return around([b.p0, b.p1], b.width / 2 + 2)
        case .text(let t):
            let lines = t.text.components(separatedBy: "\n")
            let w = lines.map { Fonts.width($0, family: t.family, size: t.size, bold: t.bold) }.max() ?? 0
            return CGRect(x: t.origin.x - 4, y: t.origin.y - 4, width: w + t.size + 8,
                          height: Double(lines.count) * t.lineHeight + 12)
        case .step(let s): return s.spriteBounds
        }
    }
}

func polyline(_ ctx: CGContext, _ pts: [CGPoint], _ color: RGB, _ w: Double) {
    ctx.setStrokeColor(color.cg())
    ctx.setFillColor(color.cg())
    ctx.setLineWidth(w)
    if pts.count == 1 {
        ctx.fillEllipse(in: CGRect(x: pts[0].x - w / 2, y: pts[0].y - w / 2, width: w, height: w))
        return
    }
    ctx.addLines(between: pts)
    ctx.strokePath()
}

/// Draw a CGImage into a y-down context without it coming out upside down.
func drawImageFlipped(_ ctx: CGContext, _ img: CGImage, _ rect: CGRect) {
    ctx.saveGState()
    ctx.translateBy(x: rect.minX, y: rect.maxY)
    ctx.scaleBy(x: 1, y: -1)
    ctx.interpolationQuality = .high
    ctx.draw(img, in: CGRect(origin: .zero, size: rect.size))
    ctx.restoreGState()
}

func drawText(_ ctx: CGContext, _ t: TextShape, caret: Bool) {
    let font = Fonts.font(t.family, size: t.size, bold: t.bold)
    let ascent = CTFontGetAscent(font)
    let lines = t.text.components(separatedBy: "\n")
    ctx.textMatrix = CGAffineTransform(scaleX: 1, y: -1) // y-down context
    var lastWidth = 0.0
    for (i, s) in lines.enumerated() {
        let line = Fonts.line(s, font: font, color: t.color.cg())
        ctx.textPosition = CGPoint(x: t.origin.x, y: t.origin.y + Double(i) * t.lineHeight + ascent)
        CTLineDraw(line, ctx)
        lastWidth = Double(CTLineGetTypographicBounds(line, nil, nil, nil))
    }
    if caret {
        ctx.setFillColor(t.color.cg())
        let y = t.origin.y + Double(lines.count - 1) * t.lineHeight
        ctx.fill(CGRect(x: t.origin.x + lastWidth + 2, y: y, width: max(2, t.size / 14), height: t.size * 1.1))
    }
}

public extension Step {
    var outline: [CGPoint] { Geometry.teardrop(center: center, radius: radius, tip: tip) }

    var spriteBounds: CGRect {
        let pts = outline
        var pad = outlineWidth / 2 + 2
        if shadow { pad += shadowBlur * 3 + max(abs(shadowDx), abs(shadowDy)) }
        let xs = pts.map(\.x), ys = pts.map(\.y)
        return CGRect(x: xs.min()! - pad, y: ys.min()! - pad, width: xs.max()! - xs.min()! + 2 * pad,
                      height: ys.max()! - ys.min()! + 2 * pad)
    }

    var fontSize: Double {
        let digits = Double(String(number).count)
        return max(6, radius * fontScale / (1 + 0.3 * (digits - 1)))
    }

    /// The whole bubble (shadow, body, number) as one image at `scale` px/pt, and
    /// where it goes in points. One image on screen and in the export = same look.
    func sprite(scale s: Double) -> (CGImage?, CGRect) {
        let b = spriteBounds
        let px = CGRect(x: floor(b.minX * s), y: floor(b.minY * s), width: 0, height: 0)
        let w = Int(ceil(b.maxX * s) - px.minX), h = Int(ceil(b.maxY * s) - px.minY)
        let rect = CGRect(x: px.minX / s, y: px.minY / s, width: Double(w) / s, height: Double(h) / s)
        guard w > 0, h > 0, let ctx = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0,
                                                 space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                                 bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
        else { return (nil, rect) }
        // pixels, y down, origin at rect's top-left
        ctx.translateBy(x: 0, y: Double(h))
        ctx.scaleBy(x: s, y: -s)
        ctx.translateBy(x: -rect.minX, y: -rect.minY)
        let path = CGMutablePath()
        path.addLines(between: outline)
        path.closeSubpath()
        if shadow && shadowOpacity > 0 {
            // shadow offsets are in device pixels with y up, whatever the transform
            ctx.setShadow(offset: CGSize(width: shadowDx * s, height: -shadowDy * s), blur: 2 * shadowBlur * s,
                          color: shadowColor.cg(shadowOpacity))
        }
        ctx.addPath(path)
        ctx.setFillColor(fill.cg())
        ctx.fillPath()
        ctx.setShadow(offset: .zero, blur: 0, color: nil)
        if outlineWidth > 0 {
            ctx.addPath(path)
            ctx.setStrokeColor(outlineColor.cg())
            ctx.setLineWidth(outlineWidth)
            ctx.setLineJoin(.round)
            ctx.strokePath()
        }
        let font = Fonts.font(family, size: fontSize, bold: bold)
        let line = Fonts.line(String(number), font: font, color: textColor.cg())
        let bounds = CTLineGetBoundsWithOptions(line, .useGlyphPathBounds)
        ctx.textMatrix = CGAffineTransform(scaleX: 1, y: -1)
        ctx.textPosition = CGPoint(x: center.x - bounds.midX, y: center.y + bounds.midY)
        CTLineDraw(line, ctx)
        return (ctx.makeImage(), rect)
    }
}
