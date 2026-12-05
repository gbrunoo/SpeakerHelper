import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers

public enum Export {
    static let maxLayerPixels = 80_000_000.0

    public static func rgbaContext(width: Int, height: Int) -> CGContext? {
        CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                  space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
    }

    /// Union of the shapes' painted areas, in points.
    public static func bounds(_ shapes: [Shape]) -> CGRect? {
        shapes.map(\.bounds).reduce(nil) { acc, r in acc.map { $0.union(r) } ?? r }
    }

    /// Supersampled area in output pixels, and the factor used (capped for memory).
    public static func plan(bounds b: CGRect?, scale: Double, size: (Int, Int), supersample: Int)
        -> (rect: CGRect, ss: Int)? {
        guard let b else { return nil }
        let x0 = max(0, floor(b.minX * scale)), y0 = max(0, floor(b.minY * scale))
        let x1 = min(Double(size.0), ceil(b.maxX * scale)), y1 = min(Double(size.1), ceil(b.maxY * scale))
        guard x1 > x0, y1 > y0 else { return nil }
        var ss = max(1, supersample)
        while ss > 1 && (x1 - x0) * (y1 - y0) * Double(ss * ss) > maxLayerPixels { ss -= 1 }
        return (CGRect(x: x0, y: y0, width: x1 - x0, height: y1 - y0), ss)
    }

    /// Frozen screen (full resolution) or board colour, plus the shapes.
    /// `scale` = output pixels per point. Only the drawing area is supersampled.
    public static func render(background: CGImage?, board: RGB?, pixelSize: (Int, Int), scale: Double,
                              shapes: [Shape], supersample: Int) -> CGImage? {
        let (W, H) = pixelSize
        guard let out = rgbaContext(width: W, height: H) else { return nil }
        if let board {
            out.setFillColor(board.cg())
            out.fill(CGRect(x: 0, y: 0, width: W, height: H))
        } else if let background {
            out.draw(background, in: CGRect(x: 0, y: 0, width: W, height: H))
        }
        if let p = plan(bounds: bounds(shapes), scale: scale, size: pixelSize, supersample: supersample) {
            let ss = Double(p.ss), pw = Int(p.rect.width) * p.ss, ph = Int(p.rect.height) * p.ss
            if let layer = rgbaContext(width: pw, height: ph) {
                // points, y down, origin at the area's top-left
                layer.translateBy(x: 0, y: Double(ph))
                layer.scaleBy(x: scale * ss, y: -scale * ss)
                layer.translateBy(x: -p.rect.minX / scale, y: -p.rect.minY / scale)
                for s in shapes { s.draw(in: layer, scale: scale * ss) }
                if let img = layer.makeImage() {
                    out.interpolationQuality = .high
                    // CG y is up: convert the area's top to a bottom-left origin
                    out.draw(img, in: CGRect(x: p.rect.minX, y: Double(H) - p.rect.maxY, width: p.rect.width, height: p.rect.height))
                }
            }
        }
        return out.makeImage()
    }

    public static func png(_ img: CGImage) -> Data? {
        let data = NSMutableData()
        guard let dest = CGImageDestinationCreateWithData(data, UTType.png.identifier as CFString, 1, nil) else { return nil }
        CGImageDestinationAddImage(dest, img, nil)
        return CGImageDestinationFinalize(dest) ? data as Data : nil
    }

    /// strftime-style %Y %m %d %H %M %S.
    public static func fileName(_ pattern: String, date: Date = Date()) -> String {
        let c = Calendar.current.dateComponents([.year, .month, .day, .hour, .minute, .second], from: date)
        let map: [Character: String] = ["Y": String(c.year!), "m": String(format: "%02d", c.month!),
                                        "d": String(format: "%02d", c.day!), "H": String(format: "%02d", c.hour!),
                                        "M": String(format: "%02d", c.minute!), "S": String(format: "%02d", c.second!), "%": "%"]
        var out = "", pct = false
        for ch in pattern {
            if pct { out += map[ch] ?? "%\(ch)"; pct = false } else if ch == "%" { pct = true } else { out.append(ch) }
        }
        return out
    }

    /// RGB of one output pixel (tests).
    public static func pixel(_ img: CGImage, _ x: Int, _ y: Int) -> RGB {
        guard let ctx = rgbaContext(width: 1, height: 1) else { return .black }
        ctx.draw(img, in: CGRect(x: -x, y: -(img.height - 1 - y), width: img.width, height: img.height))
        let p = ctx.data!.assumingMemoryBound(to: UInt8.self)
        return RGB(r: p[0], g: p[1], b: p[2])
    }
}
