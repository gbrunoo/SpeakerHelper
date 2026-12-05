import CoreGraphics
import Foundation
@testable import SpeakerHelperCore
import XCTest

let bundledConfig = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
    .appendingPathComponent("../../Resources/config.toml").standardized

final class ConfigTests: XCTestCase {
    func testShippedConfigLoadsClean() throws {
        let c = Config.load(path: bundledConfig.path)
        XCTAssertEqual(c.errors, [])
        XCTAssertEqual(c.string("hotkey", "draw"), "ctrl+2")
        XCTAssertEqual(c.colorList.map(\.0), ["r", "g", "b", "o", "y", "p"])
        XCTAssertEqual(c.string("arrow", "head_at"), "start")
        XCTAssertEqual(c.string("steps", "pointer_at"), "start")
    }

    func testMissingFileGivesDefaults() {
        let c = Config.load(path: "/tmp/nope-speakerhelper.toml")
        XCTAssertEqual(c.double("pen", "width"), 5)
        XCTAssertEqual(c.errors.count, 1)
    }

    func testBrokenTomlNeverThrows() {
        let c = Config(text: "[pen\ncolor = ")
        XCTAssertEqual(c.color("pen", "color").hex, "#e81123")
        XCTAssertTrue(c.errors[0].contains("using all defaults"))
    }

    func testBadValuesFallBackAndAreReported() {
        let c = Config(text: """
        [pen]
        color = "notacolour"
        width = "fat"
        [arrow]
        head_at = "middle"
        [steps]
        shadow_opacity = 3
        fill = "blue"
        [colors]
        s = "red"
        x = "lime"
        [export]
        supersample = 9
        [nonsense]
        a = 1
        """)
        let errs = c.errors.joined(separator: "\n")
        XCTAssertEqual(c.color("pen", "color").hex, "#e81123")
        XCTAssertTrue(errs.contains("bad colour"))
        XCTAssertEqual(c.double("pen", "width"), 5)
        XCTAssertTrue(errs.contains("expected number"))
        XCTAssertEqual(c.string("arrow", "head_at"), "start")
        XCTAssertEqual(c.double("steps", "shadow_opacity"), 0.35)
        XCTAssertEqual(c.string("steps", "fill"), "#0000ff")
        XCTAssertEqual(c.colorList.map(\.0), ["x"])            // 's' is reserved
        XCTAssertEqual(c.colorList.first?.1.hex, "#00ff00")
        XCTAssertEqual(c.int("export", "supersample"), 3)
        XCTAssertTrue(errs.contains("nonsense"))
    }

    func testStartValueClamped() {
        let c = Config(text: "[pen]\nwidth = 99\n")
        XCTAssertEqual(c.double("pen", "width"), 60)
    }

    func testColoursNormalised() {
        XCTAssertEqual(RGB(parsing: "red")?.hex, "#ff0000")
        XCTAssertEqual(RGB(parsing: "#F00")?.hex, "#ff0000")
        XCTAssertEqual(RGB(parsing: "#16C60C")?.hex, "#16c60c")
        XCTAssertEqual(RGB(parsing: "rgb(1, 2, 3)")?.hex, "#010203")
        XCTAssertNil(RGB(parsing: "rgb(300,0,0)"))
    }

    func testSetValueKeepsCommentsAndColumns() throws {
        let src = try String(contentsOf: bundledConfig, encoding: .utf8)
        var t = TOML.setValue(src, section: "pen", key: "width", value: .int(12))
        t = TOML.setValue(t, section: "hotkey", key: "draw", value: .string("ctrl+shift+2"))
        t = TOML.setValue(t, section: "steps", key: "shadow", value: .bool(false))
        t = TOML.setValue(t, section: "export", key: "save_folder", value: .string("~/Pictures/Speaker # Helper"))
        t = TOML.setValue(t, section: "colors", key: "r", value: .string("#123456"))
        t = TOML.setValue(t, section: "steps", key: "shadow_opacity", value: .double(0.5))
        let c = Config(text: t)
        XCTAssertEqual(c.errors, [])
        XCTAssertEqual(c.double("pen", "width"), 12)
        XCTAssertEqual(c.double("pen", "width_step"), 1)       // "width" did not match "width_step"
        XCTAssertEqual(c.string("hotkey", "draw"), "ctrl+shift+2")
        XCTAssertFalse(c.bool("steps", "shadow"))
        XCTAssertEqual(c.string("export", "save_folder"), "~/Pictures/Speaker # Helper")
        XCTAssertEqual(c.colorKey("r")?.hex, "#123456")
        XCTAssertEqual(c.double("steps", "shadow_opacity"), 0.5)
        let before = src.components(separatedBy: "\n"), after = t.components(separatedBy: "\n")
        XCTAssertEqual(before.count, after.count)
        let a = after.first { $0.hasPrefix("width = 12") }!, b = before.first { $0.hasPrefix("width = 5") }!
        XCTAssertEqual(a.firstIndex(of: "#").map { a.distance(from: a.startIndex, to: $0) },
                       b.firstIndex(of: "#").map { b.distance(from: b.startIndex, to: $0) })
    }

    func testSetValueAddsMissingKeyAndSection() {
        var t = TOML.setValue("[pen]\ncolor = \"#ff0000\"\n", section: "pen", key: "width", value: .int(9))
        XCTAssertEqual(Config(text: t).double("pen", "width"), 9)
        t = TOML.setValue(t, section: "arrow", key: "head_at", value: .string("end"))
        XCTAssertEqual(Config(text: t).string("arrow", "head_at"), "end")
    }

    func testTomlStringsAndEscapes() throws {
        let t = try TOML.parse("a = \"x # y\" # c\nb = 'lit\\eral'\nc = -1.5\nd = 1_000\n")
        XCTAssertEqual(t[""]?["a"], .string("x # y"))
        XCTAssertEqual(t[""]?["b"], .string("lit\\eral"))
        XCTAssertEqual(t[""]?["c"], .double(-1.5))
        XCTAssertEqual(t[""]?["d"], .int(1000))
        XCTAssertEqual(TomlValue.string("a\"b").toml, "\"a\\\"b\"")
    }
}

final class HotkeyTests: XCTestCase {
    func testParse() throws {
        XCTAssertEqual(try Hotkey(parsing: "ctrl+2"), Hotkey(keyCode: 19, modifiers: Hotkey.control))
        XCTAssertEqual(try Hotkey(parsing: "Ctrl+Alt+Shift+Q"),
                       Hotkey(keyCode: 12, modifiers: Hotkey.control | Hotkey.option | Hotkey.shift))
        XCTAssertEqual(try Hotkey(parsing: "cmd+option+f9"), Hotkey(keyCode: 101, modifiers: Hotkey.cmd | Hotkey.option))
        for bad in ["ctrl+", "", "ctrl+shift", "ctrl+2+3", "hyper+a", "ctrl++"] {
            XCTAssertThrowsError(try Hotkey(parsing: bad), bad)
        }
    }

    func testRoundTripAndLabels() throws {
        let hk = try Hotkey(parsing: "control+option+shift+q")
        XCTAssertEqual(hk.spec, "ctrl+alt+shift+q")
        XCTAssertEqual(hk.symbols, "⌃⌥⇧Q")
        XCTAssertEqual(hk.pretty, "Ctrl+Alt+Shift+Q")
        XCTAssertEqual(try Hotkey(parsing: "ctrl+escape").symbols, "⌃⎋")
    }

    func testDuplicatesAndBadOnesReported() {
        let (ok, errors) = Hotkey.build([("draw", "ctrl+2"), ("quit", "control+2"), ("x", "bogus")])
        XCTAssertEqual(ok.map(\.0), ["draw"])
        XCTAssertEqual(errors.count, 2)
    }
}

final class GeometryTests: XCTestCase {
    func testChaikinKeepsEndsAndCutsCorners() {
        let pts = [CGPoint(x: 0, y: 0), CGPoint(x: 10, y: 0), CGPoint(x: 10, y: 10)]
        let out = Geometry.chaikin(pts, passes: 2)
        XCTAssertEqual(out.first, pts.first)
        XCTAssertEqual(out.last, pts.last)
        XCTAssertGreaterThan(out.count, pts.count)
        XCTAssertFalse(out.contains(CGPoint(x: 10, y: 0)))
        XCTAssertEqual(Geometry.chaikin(pts, passes: 0), pts)
    }

    func testStabilizer() {
        XCTAssertEqual(Geometry.stabilize(.zero, CGPoint(x: 10, y: 0), strength: 0), CGPoint(x: 10, y: 0))
        XCTAssertEqual(Geometry.stabilize(.zero, CGPoint(x: 10, y: 0), strength: 1), CGPoint(x: 5, y: 0))
    }

    func testStepNumbering() {
        XCTAssertEqual(Geometry.nextStepNumber([], startAt: 1), 1)
        XCTAssertEqual(Geometry.nextStepNumber([], startAt: 5), 5)
        XCTAssertEqual(Geometry.nextStepNumber([1, 2, 3]), 4)
        XCTAssertEqual(Geometry.nextStepNumber([1, 2]), 3)
        XCTAssertEqual(Geometry.nextStepNumber([1, 7, 3]), 8)
    }

    func testDirections() {
        let press = CGPoint(x: 100, y: 100), release = CGPoint(x: 200, y: 50)
        XCTAssertTrue(Geometry.placeStep(press: press, current: release, pointerAtStart: true) == (release, press))
        XCTAssertTrue(Geometry.placeStep(press: press, current: release, pointerAtStart: false) == (press, release))
        var l = Line(color: .black, width: 5, p0: CGPoint(x: 100, y: 500), p1: CGPoint(x: 500, y: 650), arrow: true)
        XCTAssertEqual(Geometry.arrow(l).head[0], CGPoint(x: 100, y: 500))
        l.headAtStart = false
        XCTAssertEqual(Geometry.arrow(l).head[0], CGPoint(x: 500, y: 650))
    }

    func testTeardropTangents() {
        let r = 10.0, tip = CGPoint(x: 40, y: 0)
        let pts = Geometry.teardrop(center: .zero, radius: r, tip: tip)
        XCTAssertEqual(pts[0], tip)
        for p in [pts[1], pts[pts.count - 1]] {
            XCTAssertEqual(hypot(p.x, p.y), r, accuracy: 1e-9)
            XCTAssertEqual(p.x * (tip.x - p.x) + p.y * (tip.y - p.y), 0, accuracy: 1e-6)
        }
        XCTAssertNil(Geometry.stepTip(center: .zero, radius: 20, at: CGPoint(x: 10, y: 0)))
    }

    func testExportPlan() {
        let p = Export.plan(bounds: CGRect(x: 10, y: 20, width: 100, height: 50), scale: 2, size: (4000, 3000), supersample: 3)!
        XCTAssertEqual(p.rect, CGRect(x: 20, y: 40, width: 200, height: 100))
        XCTAssertEqual(p.ss, 3)
        XCTAssertEqual(Export.plan(bounds: CGRect(x: 0, y: 0, width: 2560, height: 1440), scale: 2, size: (5120, 2880), supersample: 3)!.ss, 2)
        XCTAssertNil(Export.plan(bounds: nil, scale: 2, size: (10, 10), supersample: 3))
        XCTAssertEqual(Export.fileName("a_%Y-%m_%%", date: Date(timeIntervalSince1970: 0)).prefix(7), "a_1970-")
    }
}

/// Smoke test: drive the draw model with fake events, export at 2x, check pixels.
final class DrawSmokeTests: XCTestCase {
    func testFullSessionAndExportMatchesShapes() throws {
        let cfg = Config.load(path: bundledConfig.path)
        let m = DrawModel(cfg: cfg)
        func drag(_ a: CGPoint, _ b: CGPoint, _ mods: Modifiers = []) {
            _ = m.mouseDown(a, mods)
            for i in 1...8 {
                let t = Double(i) / 8
                _ = m.mouseDragged(CGPoint(x: a.x + (b.x - a.x) * t, y: a.y + (b.y - a.y) * t + (mods.isEmpty && i < 8 ? Double(i % 2) * 20 : 0)))
            }
            _ = m.mouseUp(b)
        }
        drag(CGPoint(x: 40, y: 60), CGPoint(x: 300, y: 80))
        drag(CGPoint(x: 40, y: 120), CGPoint(x: 300, y: 120), .shift)
        drag(CGPoint(x: 40, y: 160), CGPoint(x: 300, y: 240), [.control, .shift])
        _ = m.keyDown("b", [])
        drag(CGPoint(x: 400, y: 40), CGPoint(x: 600, y: 140), .control)
        _ = m.keyDown("tab", [])
        drag(CGPoint(x: 400, y: 200), CGPoint(x: 600, y: 300))
        m.keyUp("tab")
        XCTAssertEqual(m.shapes.map(\.kindName), ["stroke", "line", "arrow", "rect", "ellipse"])

        _ = m.keyDown("s", [])
        for x in [100.0, 160, 220] { _ = m.mouseDown(CGPoint(x: x, y: 330), []); _ = m.mouseUp(CGPoint(x: x, y: 330)) }
        _ = m.keyDown("z", .command)
        _ = m.mouseDown(CGPoint(x: 220, y: 380), []); _ = m.mouseUp(CGPoint(x: 220, y: 380))
        XCTAssertEqual(m.shapes.compactMap(\.step).map(\.number), [1, 2, 3])
        _ = m.keyDown("s", [])

        m.mouse = CGPoint(x: 500, y: 400)
        _ = m.keyDown("r", [])
        _ = m.keyDown("t", [])
        for k in ["H", "i", "return", "x", "backspace"] { _ = m.keyDown(k, []) }
        XCTAssertEqual(m.editing?.text, "Hi\n")
        XCTAssertEqual(m.keyDown("escape", []), .redraw) // ends the text, not draw mode
        XCTAssertEqual(m.keyDown("s", .control), .export)

        let bg = Export.rgbaContext(width: 1600, height: 1000)!
        bg.setFillColor(RGB(r: 32, g: 32, b: 32).cg())
        bg.fill(CGRect(x: 0, y: 0, width: 1600, height: 1000))
        let img = try XCTUnwrap(Export.render(background: bg.makeImage(), board: nil, pixelSize: (1600, 1000), scale: 2,
                                              shapes: m.shapes, supersample: 3))
        XCTAssertEqual(img.width, 1600)
        func px(_ x: Double, _ y: Double) -> RGB { Export.pixel(img, Int(x * 2), Int(y * 2)) }
        func near(_ a: RGB, _ b: RGB, _ msg: String) {
            XCTAssertTrue(abs(Int(a.r) - Int(b.r)) < 8 && abs(Int(a.g) - Int(b.g)) < 8 && abs(Int(a.b) - Int(b.b)) < 8,
                          "\(msg): \(a.hex) vs \(b.hex)")
        }
        let blue = cfg.colorKey("b")!, bgc = RGB(r: 32, g: 32, b: 32)
        near(px(500, 40), blue, "rectangle edge")
        near(px(500, 90), bgc, "inside rectangle")
        near(px(170, 120), cfg.color("pen", "color"), "line")
        near(px(220 - 22 * 0.8, 380), blue, "bubble body")
        near(px(5, 490), bgc, "empty area")
        // soft shadow just below-right of bubble 1, lighter than the body, darker than the background
        let sh = px(100 + 15, 330 + 22)
        XCTAssertTrue(sh.r < 32 && sh.r > 5, "shadow \(sh.hex)")
        if let out = ProcessInfo.processInfo.environment["SPEAKERHELPER_TEST_OUT"], let png = Export.png(img) {
            try png.write(to: URL(fileURLWithPath: out).appendingPathComponent("swift-export.png"))
        }

        let n = m.shapes.count
        m.clearAll()
        XCTAssertTrue(m.shapes.isEmpty)
        m.undo()
        XCTAssertEqual(m.shapes.count, n)                 // Ctrl+Z after E brings it back
        XCTAssertEqual(m.keyDown("escape", []), .close)
        _ = m.keyDown("w", [])
        XCTAssertEqual(m.boardColor?.hex, "#ffffff")
    }

    func testRightClickExitsButCtrlClickDraws() {
        let m = DrawModel(cfg: Config(text: nil))
        _ = m.rightMouseDown(CGPoint(x: 50, y: 50), .control)
        _ = m.mouseDragged(CGPoint(x: 150, y: 120))
        _ = m.mouseUp(CGPoint(x: 150, y: 120))
        XCTAssertEqual(m.shapes.map(\.kindName), ["rect"])
        XCTAssertEqual(m.rightMouseDown(CGPoint(x: 50, y: 50), []), .close)
    }
}
