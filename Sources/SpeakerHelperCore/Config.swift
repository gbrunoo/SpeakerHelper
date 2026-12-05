import Foundation

/// Settings from config.toml merged over the defaults. Loading never throws:
/// problems go to `errors` (the app logs them) and the default is used.
public struct Config {
    public static let reservedKeys: Set<String> = ["s", "t", "e", "w", "k"]
    public static let font = "Helvetica Neue"

    /// Section order and every setting with its default.
    public static let defaults: [(String, [(String, TomlValue)])] = [
        ("hotkey", [("draw", .string("ctrl+2")), ("quit", .string("ctrl+alt+shift+q"))]),
        ("pen", [("color", .string("#e81123")), ("width", .int(5)), ("min_width", .int(1)), ("max_width", .int(60)),
                 ("width_step", .int(1)), ("smoothing", .int(2)), ("stabilizer", .int(1)), ("min_point_distance", .int(2))]),
        ("colors", [("r", .string("#e81123")), ("g", .string("#16c60c")), ("b", .string("#0078d4")),
                    ("o", .string("#ff8c00")), ("y", .string("#fff100")), ("p", .string("#e3008c"))]),
        ("arrow", [("head_length", .double(4)), ("head_width", .double(3.5)), ("head_min", .int(14)), ("head_at", .string("start"))]),
        ("text", [("font_family", .string(font)), ("bold", .bool(true)), ("size", .int(36)), ("min_size", .int(10)),
                  ("max_size", .int(200)), ("size_step", .int(4))]),
        ("steps", [("radius", .int(22)), ("min_radius", .int(10)), ("max_radius", .int(80)), ("radius_step", .int(2)),
                   ("fill", .string("")), ("text_color", .string("#ffffff")), ("outline_color", .string("#ffffff")),
                   ("outline_width", .int(0)), ("font_family", .string(font)), ("font_bold", .bool(true)),
                   ("font_scale", .double(1.1)), ("start_at", .int(1)), ("pointer_at", .string("start")),
                   ("shadow", .bool(true)), ("shadow_color", .string("#000000")), ("shadow_opacity", .double(0.35)),
                   ("shadow_blur", .double(3)), ("shadow_offset_x", .double(1)), ("shadow_offset_y", .double(2))]),
        ("board", [("whiteboard", .string("#ffffff")), ("blackboard", .string("#1e1e1e"))]),
        ("export", [("copy_to_clipboard", .bool(true)), ("save_folder", .string("")),
                    ("filename", .string("speakerhelper_%Y-%m-%d_%H-%M-%S.png")), ("supersample", .int(3)),
                    ("exit_after_save", .bool(false))]),
        ("behavior", [("monitor", .string("cursor")), ("right_click_exits", .bool(true)), ("show_hints", .bool(true)),
                      ("hint_seconds", .double(1.5)), ("cursor", .string("crosshair")), ("tray_icon", .bool(true))]),
    ]

    static let choices: [String: [String]] = ["arrow.head_at": ["start", "end"], "steps.pointer_at": ["start", "end"],
                                              "behavior.monitor": ["cursor", "all"]]
    static let colorKeys = ["pen.color", "steps.fill", "steps.text_color", "steps.outline_color", "steps.shadow_color",
                            "board.whiteboard", "board.blackboard"]
    static let ranges = [("pen", "width", "min_width", "max_width"), ("text", "size", "min_size", "max_size"),
                         ("steps", "radius", "min_radius", "max_radius")]
    static let limits: [(String, String, Double, Double)] = [("steps", "shadow_opacity", 0, 1), ("export", "supersample", 1, 4),
                                                            ("pen", "smoothing", 0, 6), ("pen", "stabilizer", 0, 20)]

    public static func defaultValue(_ section: String, _ key: String) -> TomlValue? {
        defaults.first { $0.0 == section }?.1.first { $0.0 == key }?.1
    }

    public private(set) var values: TomlTables = [:]
    /// Colour keys in draw mode, in file order.
    public private(set) var colorList: [(String, RGB)] = []
    public private(set) var errors: [String] = []
    public var path: String = ""

    public init(text: String?, label: String = "config.toml") {
        reset()
        guard let text else { return }
        do {
            let user = try TOML.parse(text)
            var fileColors: [(String, TomlValue)]? = nil
            if let c = user["colors"] {
                // keep file order for the colour keys
                let order = Config.orderedKeys(text: text, section: "colors")
                fileColors = order.compactMap { k in c[k].map { (k, $0) } }
            }
            merge(user)
            if let fc = fileColors { buildColors(fc) } else { buildColors(Config.defaults.first { $0.0 == "colors" }!.1) }
        } catch {
            reset()
            errors.append("\(label): \(error) (using all defaults)")
            buildColors(Config.defaults.first { $0.0 == "colors" }!.1)
        }
        validate()
    }

    public static func load(path: String) -> Config {
        guard let text = try? String(contentsOfFile: path, encoding: .utf8) else {
            var c = Config(text: nil)
            c.errors.append("\(path) not found (using defaults)")
            c.path = path
            return c
        }
        var c = Config(text: text, label: (path as NSString).lastPathComponent)
        c.path = path
        return c
    }

    private mutating func reset() {
        values = [:]
        errors = []
        for (section, items) in Config.defaults where section != "colors" {
            values[section] = Dictionary(uniqueKeysWithValues: items)
        }
        if colorList.isEmpty { buildColors(Config.defaults.first { $0.0 == "colors" }!.1, report: false) }
    }

    private mutating func merge(_ user: TomlTables) {
        for (section, items) in user.sorted(by: { $0.key < $1.key }) {
            if section == "colors" { continue }
            guard values[section] != nil else {
                errors.append("unknown section [\(section)] (ignored)")
                continue
            }
            for (key, val) in items.sorted(by: { $0.key < $1.key }) {
                guard let def = Config.defaultValue(section, key) else {
                    errors.append("[\(section)] unknown setting \"\(key)\" (ignored)")
                    continue
                }
                if def.typeName != val.typeName {
                    errors.append("[\(section)] \(key) = \(val): expected \(def.typeName) (using default)")
                    continue
                }
                values[section]![key] = val
            }
        }
    }

    private mutating func buildColors(_ items: [(String, TomlValue)], report: Bool = true) {
        colorList = []
        for (key, val) in items {
            let k = key.lowercased()
            guard k.count == 1, k.first!.isLetter, !Config.reservedKeys.contains(k) else {
                if report { errors.append("[colors] key \"\(key)\": must be one letter, not one of s t e w k") }
                continue
            }
            guard case .string(let s) = val, let c = RGB(parsing: s) else {
                if report { errors.append("[colors] \(key): bad colour \(val)") }
                continue
            }
            colorList.append((k, c))
        }
    }

    private mutating func validate() {
        for (k, allowed) in Config.choices.sorted(by: { $0.key < $1.key }) {
            let (s, key) = Config.split(k)
            let v = string(s, key).lowercased()
            if allowed.contains(v) { values[s]![key] = .string(v) } else {
                errors.append("[\(s)] \(key) = \"\(string(s, key))\": use one of \(allowed.joined(separator: ", "))")
                values[s]![key] = Config.defaultValue(s, key)!
            }
        }
        for k in Config.colorKeys {
            let (s, key) = Config.split(k)
            let v = string(s, key)
            if k == "steps.fill" && v.isEmpty { continue }
            if let c = RGB(parsing: v) { values[s]![key] = .string(c.hex) } else {
                errors.append("[\(s)] \(key): bad colour \"\(v)\" (using default)")
                values[s]![key] = Config.defaultValue(s, key)!
            }
        }
        for (s, key, lo, hi) in Config.limits {
            let v = double(s, key)
            if !(v >= lo && v <= hi) {
                errors.append("[\(s)] \(key) = \(TomlValue.double(v)): must be \(TomlValue.double(lo))..\(TomlValue.double(hi))")
                values[s]![key] = Config.defaultValue(s, key)!
            }
        }
        for (s, key, kmin, kmax) in Config.ranges {
            if !(double(s, kmin) > 0 && double(s, kmin) <= double(s, kmax)) {
                errors.append("[\(s)] \(kmin)/\(kmax): bad range (using defaults)")
                values[s]![kmin] = Config.defaultValue(s, kmin)!
                values[s]![kmax] = Config.defaultValue(s, kmax)!
            }
            let v = double(s, key), lo = double(s, kmin), hi = double(s, kmax)
            if v < lo || v > hi {
                errors.append("[\(s)] \(key) = \(TomlValue.double(v)): outside \(TomlValue.double(lo))..\(TomlValue.double(hi)) (clamped)")
                values[s]![key] = .double(min(hi, max(lo, v)))
            }
        }
    }

    // MARK: typed access

    static func split(_ k: String) -> (String, String) {
        let p = k.split(separator: ".", maxSplits: 1).map(String.init)
        return (p[0], p[1])
    }

    public func value(_ s: String, _ k: String) -> TomlValue { values[s]?[k] ?? Config.defaultValue(s, k)! }
    public func string(_ s: String, _ k: String) -> String {
        if case .string(let v) = value(s, k) { return v }
        return value(s, k).toml
    }
    public func double(_ s: String, _ k: String) -> Double { value(s, k).number ?? 0 }
    public func int(_ s: String, _ k: String) -> Int { Int(double(s, k).rounded()) }
    public func bool(_ s: String, _ k: String) -> Bool {
        if case .bool(let v) = value(s, k) { return v }
        return false
    }
    public func color(_ s: String, _ k: String) -> RGB { RGB(parsing: string(s, k)) ?? .black }
    public func colorKey(_ letter: String) -> RGB? { colorList.first { $0.0 == letter }?.1 }

    /// Keys of a table in the order they appear in the text.
    static func orderedKeys(text: String, section: String) -> [String] {
        var inSection = false, out: [String] = []
        for line in text.components(separatedBy: "\n") {
            let t = line.trimmingCharacters(in: .whitespaces)
            if t.hasPrefix("[") {
                inSection = t.hasPrefix("[\(section)]")
                continue
            }
            if inSection, let eq = t.firstIndex(of: "="), !t.hasPrefix("#") {
                out.append(t[..<eq].trimmingCharacters(in: .whitespaces).trimmingCharacters(in: CharacterSet(charactersIn: "\"'")))
            }
        }
        return out
    }
}

/// A colour as 0...255 channels; `hex` is the one spelling every draw call uses.
public struct RGB: Equatable {
    public var r, g, b: UInt8
    public static let black = RGB(r: 0, g: 0, b: 0)
    public static let white = RGB(r: 255, g: 255, b: 255)

    public init(r: UInt8, g: UInt8, b: UInt8) { self.r = r; self.g = g; self.b = b }

    static let named: [String: String] = [
        "black": "#000000", "white": "#ffffff", "red": "#ff0000", "lime": "#00ff00", "green": "#008000",
        "blue": "#0000ff", "yellow": "#ffff00", "orange": "#ffa500", "pink": "#ffc0cb", "purple": "#800080",
        "magenta": "#ff00ff", "cyan": "#00ffff", "gray": "#808080", "grey": "#808080", "navy": "#000080",
        "teal": "#008080", "gold": "#ffd700", "crimson": "#dc143c", "hotpink": "#ff69b4", "skyblue": "#87ceeb",
    ]

    /// "red", "#F00", "#16C60C", "rgb(1, 2, 3)"
    public init?(parsing value: String) {
        var s = value.trimmingCharacters(in: .whitespaces).lowercased()
        if let n = RGB.named[s] { s = n }
        if s.hasPrefix("rgb(") && s.hasSuffix(")") {
            let parts = s.dropFirst(4).dropLast().split(separator: ",").map { Int($0.trimmingCharacters(in: .whitespaces)) }
            guard parts.count == 3, parts.allSatisfy({ $0 != nil && (0...255).contains($0!) }) else { return nil }
            self.init(r: UInt8(parts[0]!), g: UInt8(parts[1]!), b: UInt8(parts[2]!))
            return
        }
        guard s.hasPrefix("#") else { return nil }
        var hex = String(s.dropFirst())
        if hex.count == 3 { hex = hex.map { "\($0)\($0)" }.joined() }
        guard hex.count == 6, let v = UInt32(hex, radix: 16) else { return nil }
        self.init(r: UInt8(v >> 16 & 255), g: UInt8(v >> 8 & 255), b: UInt8(v & 255))
    }

    public var hex: String { String(format: "#%02x%02x%02x", r, g, b) }
}
