import SwiftUI

/// One moment of the widget.
struct Frame {
    let date: Date
    let root: Piece
}

/// One node of the tree that widget.js builds.
struct Piece: Identifiable {
    let id: String
    let type: String
    let children: [Piece]
    let drawing: Drawing?
    let text: String?
    let url: URL?
    private let props: [String: Any]

    init(_ node: [String: Any], key: String, drawings: [Drawing]) {
        let props = node["p"] as? [String: Any] ?? [:]
        self.props = props
        id = key
        type = node["t"] as? String ?? ""
        text = node["x"] as? String
        url = (node["u"] as? String).flatMap { URL(string: $0) }
        let index = (node["i"] as? NSNumber)?.intValue
        drawing = index.flatMap { drawings.indices.contains($0) ? drawings[$0] : nil }
        // A child with a name keeps it from picture to picture, so that iOS moves it. The others go by their place.
        var seen: [String: Int] = [:]
        children = (node["c"] as? [[String: Any]] ?? []).enumerated().map { place, child in
            let own = (child["p"] as? [String: Any])?["id"] as? String
            var name = own.map { "id " + $0 } ?? "place \(place)"
            if let times = seen[name] { seen[name] = times + 1; name += " \(times)" } else { seen[name] = 1 }
            return Piece(child, key: name, drawings: drawings)
        }
    }

    func number(_ key: String) -> CGFloat? { (props[key] as? NSNumber).map { CGFloat($0.doubleValue) } }
    func word(_ key: String) -> String? { props[key] as? String }
    func flag(_ key: String) -> Bool { (props[key] as? NSNumber)?.boolValue ?? false }
    var offset: CGSize {
        let at = props["offset"] as? [String: Any]
        return CGSize(width: (at?["x"] as? NSNumber)?.doubleValue ?? 0, height: (at?["y"] as? NSNumber)?.doubleValue ?? 0)
    }
    /// The value whose change makes iOS move this piece for 2 seconds.
    var glide: Double? { ((props["animation"] as? [String: Any])?["value"] as? NSNumber)?.doubleValue }
    var color: Color? { (word("color") ?? word("tint") ?? word("fill")).map(Color.init(css:)) }
    var date: Date? { (props["date"] as? NSNumber).map { Date(timeIntervalSince1970: $0.doubleValue / 1000) } }
    var range: ClosedRange<Date>? {
        guard let ends = props["timerInterval"] as? [NSNumber], ends.count == 2, ends[0].doubleValue < ends[1].doubleValue else { return nil }
        return Date(timeIntervalSince1970: ends[0].doubleValue / 1000) ... Date(timeIntervalSince1970: ends[1].doubleValue / 1000)
    }
    /// The steps of a Path node, in a box of 1 by 1.
    var steps: [(String, [CGFloat])] {
        (props["d"] as? [[Any]] ?? []).compactMap { step in
            guard let op = step.first as? String else { return nil }
            return (op, step.dropFirst().compactMap { ($0 as? NSNumber).map { CGFloat($0.doubleValue) } })
        }
    }
}

extension Color {
    /// "#RRGGBB", "rgb(…)", "rgba(…)" or "clear".
    init(css: String) {
        if css.hasPrefix("#") {
            var hex = String(css.dropFirst())
            if hex.count == 3 { hex = hex.map { "\($0)\($0)" }.joined() }
            let value = UInt64(hex, radix: 16) ?? 0, hasAlpha = hex.count == 8, rgb = hasAlpha ? value >> 8 : value
            self.init(.sRGB, red: Double(rgb >> 16 & 255) / 255, green: Double(rgb >> 8 & 255) / 255, blue: Double(rgb & 255) / 255, opacity: hasAlpha ? Double(value & 255) / 255 : 1)
        } else if let open = css.firstIndex(of: "("), let close = css.firstIndex(of: ")") {
            let parts = css[css.index(after: open) ..< close].split(whereSeparator: { ", /".contains($0) }).compactMap { Double($0) }
            self.init(.sRGB, red: (parts.first ?? 0) / 255, green: (parts.count > 1 ? parts[1] : 0) / 255, blue: (parts.count > 2 ? parts[2] : 0) / 255, opacity: parts.count > 3 ? parts[3] : 1)
        } else {
            self = css == "white" ? .white : css == "black" ? .black : .clear
        }
    }
}

/// A color or a gradient of the canvas.
enum Paint {
    case color(Color)
    case gradient(String, [CGFloat], Gradient)

    init(_ any: Any) {
        guard let list = any as? [Any], list.count == 3, let kind = list[0] as? String, let points = list[1] as? [NSNumber], let stops = list[2] as? [[Any]] else {
            self = .color(Color(css: any as? String ?? "clear"))
            return
        }
        self = .gradient(kind, points.map { CGFloat($0.doubleValue) }, Gradient(stops: stops.compactMap { stop in
            guard stop.count == 2, let at = stop[0] as? NSNumber, let color = stop[1] as? String else { return nil }
            return Gradient.Stop(color: Color(css: color), location: min(1, max(0, CGFloat(at.doubleValue))))
        }))
    }

    var shading: GraphicsContext.Shading {
        switch self {
        case .color(let color): return .color(color)
        case .gradient("linear", let p, let g) where p.count == 4: return .linearGradient(g, startPoint: CGPoint(x: p[0], y: p[1]), endPoint: CGPoint(x: p[2], y: p[3]))
        case .gradient("radial", let p, let g) where p.count == 6: return .radialGradient(g, center: CGPoint(x: p[3], y: p[4]), startRadius: p[2], endRadius: p[5])
        case .gradient("conic", let p, let g) where p.count == 3: return .conicGradient(g, center: CGPoint(x: p[1], y: p[2]), angle: .radians(Double(p[0])))
        default: return .color(.clear)
        }
    }
}

/// What one canvas of the widget drew, as host.js recorded it.
final class Drawing {
    let numbers: [Float]
    let paints: [Paint]
    init(numbers: [Float], paints: [Paint]) { self.numbers = numbers; self.paints = paints }

    func draw(in base: GraphicsContext) {
        let n = numbers
        var c = base, saved: [GraphicsContext] = [], i = 0
        func next() -> CGFloat { i += 1; return i <= n.count ? CGFloat(n[i - 1]) : 0 }
        func point() -> CGPoint { let x = next(); return CGPoint(x: x, y: next()) }
        func path() -> Path {
            var p = Path()
            let length = Int(next()), end = i + length
            while i < end {
                switch Int(next()) {
                case 0: p.move(to: point())
                case 1: p.addLine(to: point())
                case 2: let a = point(); p.addQuadCurve(to: point(), control: a)
                case 3: let a = point(), b = point(); p.addCurve(to: point(), control1: a, control2: b)
                default: p.closeSubpath()
                }
            }
            return p
        }
        func brush() -> (GraphicsContext, GraphicsContext.Shading) {
            let index = Int(next())
            var d = c
            d.opacity *= Double(next())
            if next() == 1 { d.blendMode = .destinationOut }
            return (d, paints.indices.contains(index) ? paints[index].shading : .color(.clear))
        }
        while i < n.count {
            switch Int(next()) {
            case 1: saved.append(c)
            case 2: if let before = saved.popLast() { c = before }
            case 3:
                let a = next(), b = next(), cc = next(), d = next(), x = next(), y = next()
                c.concatenate(CGAffineTransform(a: a, b: b, c: cc, d: d, tx: x, ty: y))
            case 4:
                let (d, shading) = brush(), isEvenOdd = next() == 1
                d.fill(path(), with: shading, style: FillStyle(eoFill: isEvenOdd))
            case 5:
                let (d, shading) = brush(), width = next(), cap = next(), join = next(), miter = next(), dashes = (0 ..< Int(next())).map { _ in next() }
                let style = StrokeStyle(lineWidth: width, lineCap: cap == 1 ? .round : cap == 2 ? .square : .butt, lineJoin: join == 1 ? .round : join == 2 ? .bevel : .miter, miterLimit: miter, dash: dashes)
                d.stroke(path(), with: shading, style: style)
            case 6:
                let isEvenOdd = next() == 1
                c.clip(to: path(), style: FillStyle(eoFill: isEvenOdd))
            default: return
            }
        }
    }
}
