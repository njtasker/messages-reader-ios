import SwiftUI

/// Bold, spoilers and so on, for the apps where they're typed as characters around the words: Discord and Instagram.
struct Mark: Identifiable, Hashable {
    let id: String, icon: String, a: String
    /// At the start of a line, not around words.
    var line = false
    static func of(_ way: String) -> [Mark] {
        switch way {
        case "discord": [Mark(id: "Bold", icon: "bold", a: "**"), Mark(id: "Italic", icon: "italic", a: "*"), Mark(id: "Underline", icon: "underline", a: "__"), Mark(id: "Strikethrough", icon: "strikethrough", a: "~~"), Mark(id: "Spoiler", icon: "eye.slash", a: "||"), Mark(id: "Heading", icon: "textformat.size.larger", a: "# ", line: true), Mark(id: "Small text", icon: "textformat.size.smaller", a: "-# ", line: true), Mark(id: "Quote", icon: "text.quote", a: "> ", line: true), Mark(id: "List", icon: "list.bullet", a: "- ", line: true), Mark(id: "Code", icon: "chevron.left.forwardslash.chevron.right", a: "`")]
        case "instagram": [Mark(id: "Bold", icon: "bold", a: "*"), Mark(id: "Italic", icon: "italic", a: "_"), Mark(id: "Strikethrough", icon: "strikethrough", a: "~")]
        default: []
        }
    }
    /// Puts it round the chosen words (or takes it off again), or where you're about to type. Answers with everything that's in the box now.
    @MainActor func put() -> String? {
        guard let v = UIResponder.current as? UITextView, let was = v.text else { return nil }
        let t = was as NSString, n = (a as NSString).length; var r = v.selectedRange
        func swap(_ x: NSRange, _ s: String) { if let p = v.position(from: v.beginningOfDocument, offset: x.location), let q = v.position(from: p, offset: x.length), let y = v.textRange(from: p, to: q) { v.replace(y, withText: s) } }
        if line {
            let l = t.lineRange(for: NSRange(location: r.location, length: 0)).location, on = t.substring(from: l).hasPrefix(a)
            swap(NSRange(location: l, length: on ? n : 0), on ? "" : a); v.selectedRange = NSRange(location: max(l, r.location + (on ? -n : n)), length: r.length)
            return v.text
        }
        while r.length > 0, t.substring(with: NSRange(location: r.location, length: 1)).blank { r.location += 1; r.length -= 1 }
        while r.length > 0, t.substring(with: NSRange(location: r.location + r.length - 1, length: 1)).blank { r.length -= 1 }
        if worn(t, r) { swap(NSRange(location: r.location + r.length, length: n), ""); swap(NSRange(location: r.location - n, length: n), ""); v.selectedRange = NSRange(location: r.location - n, length: r.length) }
        else { swap(NSRange(location: r.location + r.length, length: 0), a); swap(NSRange(location: r.location, length: 0), a); v.selectedRange = NSRange(location: r.location + n, length: r.length) }
        return v.text
    }
    /// Whether the words have it already. (** is bold, * italic, and *** both.)
    private func worn(_ t: NSString, _ r: NSRange) -> Bool {
        let c = String(a.prefix(1)), n = (a as NSString).length; var k = 0
        while k < 3, r.location - k > 0, r.location + r.length + k < t.length, t.substring(with: NSRange(location: r.location - k - 1, length: 1)) == c, t.substring(with: NSRange(location: r.location + r.length + k, length: 1)) == c { k += 1 }
        return n == 1 ? k == 1 || k == 3 : k >= 2
    }
}

/// The row of them, under what you're typing.
struct MarkRow: View {
    let way: String
    let put: (Mark) -> Void
    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 2) { ForEach(Mark.of(way)) { x in Button { Buzz.tick(); put(x) } label: { Image(systemName: x.icon).font(.system(size: 16, weight: .medium)).foregroundStyle(Theme.text).frame(width: 44, height: 38).contentShape(.rect) }.buttonStyle(.plain).accessibilityLabel(x.id).accessibilityIdentifier("mark-" + x.id) } }.padding(.horizontal, 6)
        }.frame(height: 40).padding(.bottom, 3)
    }
}

extension UIResponder {
    private weak static var found: UIResponder?
    /// Whatever is being typed in.
    static var current: UIResponder? { found = nil; UIApplication.shared.sendAction(#selector(itsMe), to: nil, from: nil, for: nil); return found }
    @objc private func itsMe() { UIResponder.found = self }
}
