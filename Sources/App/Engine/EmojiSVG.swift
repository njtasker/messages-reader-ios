import UIKit

/// Draws Discord's emoji (Twemoji). They're SVG files, which iOS has no way to show by itself, but simple ones: shapes on a 36 by 36
/// square, each filled with one colour.
final class EmojiSVG: NSObject, XMLParserDelegate {
    private var c: CGContext!
    private struct State { var fill = CGColor(gray: 0, alpha: 1), none = false, even = false, alpha: CGFloat = 1 }
    private var stack = [State()], clips: [String: CGPath] = [:], making: String? = nil, saved: [Bool] = [], drew = false

    static func image(_ d: Data, _ side: CGFloat) -> UIImage? {
        let f = UIGraphicsImageRendererFormat(); f.scale = 1; f.opaque = false
        let p = EmojiSVG(), i = UIGraphicsImageRenderer(size: CGSize(width: side, height: side), format: f).image { x in
            p.c = x.cgContext; p.c.scaleBy(x: side / 36, y: side / 36); let r = XMLParser(data: d); r.delegate = p; r.parse()
        }
        return p.drew ? i : nil
    }

    func parser(_ x: XMLParser, didStartElement e: String, namespaceURI: String?, qualifiedName: String?, attributes a: [String: String]) {
        var s = stack.last!
        if let f = a["fill"] { s.none = f == "none"; if let k = Self.colour(f) { s.fill = k } }
        if let r = a["fill-rule"] ?? a["clip-rule"] { s.even = r == "evenodd" }
        for k in ["opacity", "fill-opacity"] { if let o = a[k].flatMap(Double.init) { s.alpha *= CGFloat(o) } }
        stack.append(s)
        let clip = a["clip-path"].flatMap { u in clips[u.replacingOccurrences(of: "url(#", with: "").replacingOccurrences(of: ")", with: "")] }
        saved.append(clip != nil && making == nil); if let clip, making == nil { c.saveGState(); c.addPath(clip); c.clip() }
        if e == "clipPath" { making = a["id"] ?? ""; clips[making!] = CGMutablePath(); return }
        func n(_ k: String) -> CGFloat { CGFloat(a[k].flatMap(Double.init) ?? 0) }
        var p: CGPath
        switch e {
        case "path": p = Self.path(a["d"] ?? "")
        case "circle": p = CGPath(ellipseIn: CGRect(x: n("cx") - n("r"), y: n("cy") - n("r"), width: n("r") * 2, height: n("r") * 2), transform: nil)
        case "ellipse": p = CGPath(ellipseIn: CGRect(x: n("cx") - n("rx"), y: n("cy") - n("ry"), width: n("rx") * 2, height: n("ry") * 2), transform: nil)
        case "rect": p = CGPath(rect: CGRect(x: n("x"), y: n("y"), width: n("width"), height: n("height")), transform: nil)
        default: return
        }
        if var t = a["transform"].flatMap(Self.transform) { p = p.copy(using: &t) ?? p }
        if let m = making { let q = CGMutablePath(); if let w = clips[m] { q.addPath(w) }; q.addPath(p); clips[m] = q; return }
        guard !s.none else { return }
        drew = true; c.setFillColor(s.fill.copy(alpha: s.fill.alpha * s.alpha) ?? s.fill); c.addPath(p); c.fillPath(using: s.even ? .evenOdd : .winding)
    }
    func parser(_ x: XMLParser, didEndElement e: String, namespaceURI: String?, qualifiedName: String?) {
        stack.removeLast(); if saved.removeLast() { c.restoreGState() }; if e == "clipPath" { making = nil }
    }

    private static func colour(_ s: String) -> CGColor? {
        let named = ["red": "#ff0000", "green": "#008000", "navy": "#000080", "azure": "#f0ffff", "white": "#ffffff", "black": "#000000"]
        var h = (named[s] ?? s); guard h.hasPrefix("#") else { return nil }; h.removeFirst()
        if h.count == 3 { h = h.map { "\($0)\($0)" }.joined() }; guard h.count == 6, let n = UInt32(h, radix: 16) else { return nil }
        return CGColor(srgbRed: CGFloat(n >> 16 & 255) / 255, green: CGFloat(n >> 8 & 255) / 255, blue: CGFloat(n & 255) / 255, alpha: 1)
    }
    private static func transform(_ s: String) -> CGAffineTransform? {
        let v = s.drop { $0 != "(" }.dropFirst().prefix { $0 != ")" }.split { $0 == " " || $0 == "," }.compactMap { Double($0) }.map { CGFloat($0) }
        if s.hasPrefix("matrix"), v.count == 6 { return CGAffineTransform(a: v[0], b: v[1], c: v[2], d: v[3], tx: v[4], ty: v[5]) }
        guard s.hasPrefix("rotate"), let a = v.first else { return nil }; let x = v.count > 2 ? v[1] : 0, y = v.count > 2 ? v[2] : 0
        return CGAffineTransform(translationX: x, y: y).rotated(by: a * .pi / 180).translatedBy(x: -x, y: -y)
    }

    /// A path's "d": letters with the numbers they need, run together as tightly as they'll go ("a2 2 0 01.5-.5").
    static func path(_ d: String) -> CGPath {
        let p = CGMutablePath(), s = Array(d.utf8); var i = 0, at = CGPoint.zero, start = CGPoint.zero, held = CGPoint.zero, last: UInt8 = 0, k: UInt8 = 0
        func skip() { while i < s.count, s[i] == 32 || s[i] == 44 || s[i] == 10 || s[i] == 13 || s[i] == 9 { i += 1 } }
        func more() -> Bool { skip(); guard i < s.count else { return false }; let x = s[i]; return x >= 48 && x <= 57 || x == 45 || x == 43 || x == 46 }
        func num() -> CGFloat {
            skip(); let b = i; var dot = false
            if i < s.count, s[i] == 45 || s[i] == 43 { i += 1 }
            while i < s.count { let x = s[i]; if x >= 48 && x <= 57 { i += 1 } else if x == 46, !dot { dot = true; i += 1 } else if x == 101 || x == 69 { i += 1; if i < s.count, s[i] == 45 || s[i] == 43 { i += 1 } } else { break } }
            return CGFloat(Double(String(decoding: s[b..<i], as: UTF8.self)) ?? 0)
        }
        func flag() -> Bool { skip(); guard i < s.count else { return false }; i += 1; return s[i - 1] == 49 }
        while true {
            skip(); guard i < s.count else { break }
            if s[i] >= 65 { k = s[i]; i += 1; if k == 90 || k == 122 { p.closeSubpath(); at = start; last = k; continue } } else if !more() { break }
            let rel = k >= 97, o = rel ? at : .zero, was = last; last = k
            func pt() -> CGPoint { let x = num(), y = num(); return CGPoint(x: o.x + x, y: o.y + y) }
            /// The next curve's first handle, when it follows on smoothly from the one before.
            func on(_ of: String) -> CGPoint { of.utf8.contains(was) ? CGPoint(x: 2 * at.x - held.x, y: 2 * at.y - held.y) : at }
            switch k | 32 {
            case 109: at = pt(); start = at; p.move(to: at); k = rel ? 108 : 76      // (more numbers after a move are lines)
            case 108: at = pt(); p.addLine(to: at)
            case 104: at.x = (rel ? at.x : 0) + num(); p.addLine(to: at)
            case 118: at.y = (rel ? at.y : 0) + num(); p.addLine(to: at)
            case 99: let a = pt(); held = pt(); at = pt(); p.addCurve(to: at, control1: a, control2: held)
            case 115: let a = on("cCsS"); held = pt(); at = pt(); p.addCurve(to: at, control1: a, control2: held)
            case 113: held = pt(); at = pt(); p.addQuadCurve(to: at, control: held)
            case 116: held = on("qQtT"); at = pt(); p.addQuadCurve(to: at, control: held)
            case 97: let rx = num(), ry = num(), turn = num(), large = flag(), sweep = flag(), to = pt(); arc(p, at, to, abs(rx), abs(ry), turn * .pi / 180, large, sweep); at = to
            default: return p
            }
        }
        return p
    }
    /// An arc from a to b on an ellipse, as SVG describes it (W3C, "Implementation notes: arcs").
    private static func arc(_ p: CGMutablePath, _ a: CGPoint, _ b: CGPoint, _ rx0: CGFloat, _ ry0: CGFloat, _ turn: CGFloat, _ large: Bool, _ sweep: Bool) {
        guard a != b else { return }; guard rx0 > 0, ry0 > 0 else { p.addLine(to: b); return }
        let co = cos(turn), si = sin(turn), dx = (a.x - b.x) / 2, dy = (a.y - b.y) / 2, x = co * dx + si * dy, y = -si * dx + co * dy
        let l = x * x / (rx0 * rx0) + y * y / (ry0 * ry0), g = l > 1 ? l.squareRoot() : 1, rx = rx0 * g, ry = ry0 * g
        let bottom = rx * rx * y * y + ry * ry * x * x, q = max(0, (rx * rx * ry * ry - bottom) / bottom).squareRoot() * (large == sweep ? -1 : 1)
        let cx = q * rx * y / ry, cy = -q * ry * x / rx
        let from = atan2((y - cy) / ry, (x - cx) / rx); var by = atan2((-y - cy) / ry, (-x - cx) / rx) - from
        if sweep, by < 0 { by += 2 * .pi } else if !sweep, by > 0 { by -= 2 * .pi }
        // drawn on a circle of 1, then stretched, turned and moved into place
        let t = CGAffineTransform(translationX: co * cx - si * cy + (a.x + b.x) / 2, y: si * cx + co * cy + (a.y + b.y) / 2).rotated(by: turn).scaledBy(x: rx, y: ry)
        p.addRelativeArc(center: .zero, radius: 1, startAngle: from, delta: by, transform: t)
    }
}
