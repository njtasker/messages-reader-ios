import SwiftUI
import UIKit

/// The messages of a conversation. The list is upside down (and each row turned back), so it opens at the latest message and
/// adding earlier ones never moves what you're reading.
struct ThreadList: UIViewRepresentable {
    let model: ThreadModel, rows: [Row], picked: Set<Int>?, style: RowStyle, insets: EdgeInsets, flash: String?

    func makeUIView(context: Context) -> ThreadListView { let v = ThreadListView(model: model); model.list = v; return v }
    func updateUIView(_ v: ThreadListView, context: Context) {
        let moving = context.transaction.animation != nil
        if moving, v.insets != nil { UIView.animate(withDuration: 0.3, delay: 0, options: [.beginFromCurrentState, .allowUserInteraction, .curveEaseOut]) { v.set(insets: insets) } } else { v.set(insets: insets) }
        v.set(picked: picked); v.set(rows: rows, style: style, flash: flash)
    }
    static func dismantleUIView(_ v: ThreadListView, coordinator: ()) { v.model.list = nil }
}

@MainActor final class ThreadListView: UIView, UICollectionViewDelegate, UIGestureRecognizerDelegate {
    let model: ThreadModel
    private var cv: UICollectionView!, data: UICollectionViewDiffableDataSource<Int, String>!
    private var byID: [String: Row] = [:], order: [String] = [], flash: String? = nil
    private let live = RowsLook()
    private var style: RowStyle { live.style }
    private let layout = RowLayout()
    private(set) var insets: EdgeInsets?
    private var picked: Set<Int>? { live.picked }
    private var times: [UILabel] = []
    private var swipe: (cell: UICollectionViewCell, row: Row, on: Bool)?, icon = UIImageView(image: UIImage(systemName: "arrowshape.turn.up.left.fill"))
    private var dayTask: Task<Void, Never>?, laidOut: CGFloat = 0
    /// The row in the middle of the screen, so turning the phone or changing the text size doesn't lose it.
    private var place: String?, sizeWas = 17.0

    init(model: ThreadModel) {
        self.model = model
        super.init(frame: .zero)
        layout.id = { [weak self] i in guard let self, i < order.count else { return "" }; return order[i] }
        cv = FlatList(frame: .zero, collectionViewLayout: layout)
        cv.transform = CGAffineTransform(scaleX: 1, y: -1)
        cv.backgroundColor = .clear; cv.delegate = self; cv.contentInsetAdjustmentBehavior = .never; cv.keyboardDismissMode = .interactive; cv.alwaysBounceVertical = true; cv.scrollsToTop = false; cv.allowsSelection = false
        cv.accessibilityIdentifier = "thread"
        for e in [cv.topEdgeEffect, cv.bottomEdgeEffect] { e.isHidden = true }
        addSubview(cv)
        let cell = UICollectionView.CellRegistration<RowCell, String> { [weak self] c, _, id in self?.fill(c, id) }
        data = UICollectionViewDiffableDataSource(collectionView: cv) { $0.dequeueConfiguredReusableCell(using: cell, for: $1, item: $2) }
        icon.tintColor = .tintColor; icon.alpha = 0; icon.contentMode = .center; addSubview(icon)

        let pan = UIPanGestureRecognizer(target: self, action: #selector(panned)); pan.delegate = self; cv.addGestureRecognizer(pan)
        let hold = UILongPressGestureRecognizer(target: self, action: #selector(held)); hold.minimumPressDuration = 0.32; hold.delegate = self; cv.addGestureRecognizer(hold)
        let pinch = UIPinchGestureRecognizer(target: self, action: #selector(pinched)); pinch.delegate = self; cv.addGestureRecognizer(pinch)
    }
    required init?(coder: NSCoder) { fatalError() }

    private func fill(_ c: UICollectionViewCell, _ id: String) {
        guard let r = byID[id] else { return }
        c.contentConfiguration = UIHostingConfiguration { LiveRow(row: r, live: live, act: model.actions, flash: flash == id, tap: { [weak self] in self?.model.pick(r.i) }).frame(maxHeight: .infinity, alignment: .top).scaleEffect(x: 1, y: -1).ignoresSafeArea(edges: .vertical) }.margins(.all, 0).minSize(width: 0, height: 0)
        c.backgroundConfiguration = .clear()
    }
    /// iOS 27 sometimes leaves a row on the screen as it was, though asked to draw it again: so those are done here too.
    private func refill(_ ids: Set<String>) {
        for c in cv.visibleCells { if let p = cv.indexPath(for: c), let id = data.itemIdentifier(for: p), ids.contains(id) { fill(c, id) } }
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        if cv.bounds.size != bounds.size { let end = atEnd; cv.bounds.size = bounds.size; cv.center = CGPoint(x: bounds.midX, y: bounds.midY); if end { toEnd(false) } else if let place { cv.layoutIfNeeded(); show(place) } }
    }
    /// iOS's own "swipe anywhere to go back" would fight with swiping a message to reply: only the edge goes back here.
    override func didMoveToWindow() {
        super.didMoveToWindow()
        var r: UIResponder? = self; while let x = r { if let n = (x as? UIViewController)?.navigationController { n.interactiveContentPopGestureRecognizer?.isEnabled = window == nil; break }; r = x.next }
    }

    /* ------------------------------------------------------------ what's shown */
    var atEnd: Bool { cv.contentOffset.y <= -cv.contentInset.top + 40 }
    func set(insets i: EdgeInsets) {
        guard i != insets else { return }
        let end = insets == nil || atEnd, d = i.bottom - (insets?.bottom ?? 0); insets = i
        cv.contentInset = UIEdgeInsets(top: i.bottom + 8, left: 0, bottom: i.top + 8, right: 0)
        cv.verticalScrollIndicatorInsets = UIEdgeInsets(top: i.bottom, left: 0, bottom: i.top, right: 0)
        if end { cv.contentOffset.y = -cv.contentInset.top } else if d != 0 { cv.contentOffset.y -= d }
    }
    func set(rows: [Row], style s: RowStyle, flash f: String?) {
        let restyled = s != style, flashed = f != flash, was = byID, before = order
        let next = Array(rows.reversed().map(\.id))
        if !restyled && !flashed && next == before && rows.allSatisfy({ was[$0.id] == $0 }) { return }
        let end = atEnd, old = flash; flash = f; if restyled { live.style = s }
        byID = Dictionary(rows.map { ($0.id, $0) }) { a, _ in a }; order = next
        var snap = NSDiffableDataSourceSnapshot<Int, String>(); snap.appendSections([0]); snap.appendItems(next)
        let redo = restyled ? next.filter { was[$0] != nil } : next.filter { id in was[id].map { $0 != byID[id]! } ?? false || (flashed && was[id] != nil && (id == f || id == old)) }
        layout.forget(restyled ? nil : redo)
        snap.reconfigureItems(redo)
        if before.isEmpty || restyled { UIView.performWithoutAnimation { data.apply(snap, animatingDifferences: false); refill(Set(redo)); cv.layoutIfNeeded() }; if end { toEnd(false) } else if let place { show(place) }; return }
        if end { data.apply(snap, animatingDifferences: window != nil && !UIAccessibility.isReduceMotionEnabled && abs(next.count - before.count) < 12) { [weak self] in if let self, !cv.isTracking, !cv.isDecelerating { toEnd(true) } }; refill(Set(redo)); return }
        // reading further up: what's on screen stays exactly where it is
        let mark = cv.indexPathsForVisibleItems.sorted().compactMap { p -> (String, CGFloat)? in guard let id = data.itemIdentifier(for: p), byID[id] != nil, let a = cv.layoutAttributesForItem(at: p) else { return nil }; return (id, a.frame.minY - cv.contentOffset.y) }.first
        UIView.performWithoutAnimation {
            data.apply(snap, animatingDifferences: false); refill(Set(redo)); cv.layoutIfNeeded()
            if let mark, let p = data.indexPath(for: mark.0), let a = cv.layoutAttributesForItem(at: p) { let d = a.frame.minY - cv.contentOffset.y - mark.1; if abs(d) > 0.5 { cv.contentOffset.y += d } }
        }
    }
    func set(picked p: Set<Int>?) {
        guard p != picked else { return }; let all = (picked == nil) != (p == nil); live.picked = p
        guard all else { return }      // (the circles follow by themselves; only showing or hiding them changes how high the rows are)
        var s = data.snapshot(); layout.forget(nil); s.reconfigureItems(s.itemIdentifiers); data.apply(s, animatingDifferences: false); refill(Set(s.itemIdentifiers))
    }
    func toEnd(_ animated: Bool) { cv.setContentOffset(CGPoint(x: 0, y: -cv.contentInset.top), animated: animated) }
    /// Brings a message to the middle. Rows above it are measured as they come into view, so it's checked again.
    func show(_ id: String) {
        guard let p = data.indexPath(for: id) else { return }
        UIView.performWithoutAnimation { for _ in 0..<4 { cv.scrollToItem(at: p, at: .centeredVertically, animated: false); cv.layoutIfNeeded() } }
        place = id; scrolled()
    }

    /* ------------------------------------------------------------ scrolling */
    func scrollViewDidScroll(_ s: UIScrollView) { scrolled(); guard s.isTracking || s.isDecelerating || s.isDragging else { return }; showDay() }
    func scrollViewDidEndDragging(_ s: UIScrollView, willDecelerate w: Bool) { if !w { rested() } }
    func scrollViewDidEndDecelerating(_ s: UIScrollView) { rested() }
    /// Where you're reading, if it isn't at the end.
    private func rested() {
        let l = ([0, 40, -40, 100, -100] as [CGFloat]).compactMap { y in cv.indexPathForItem(at: CGPoint(x: cv.bounds.midX, y: cv.bounds.midY + y)).flatMap { data.itemIdentifier(for: $0) } }
        place = l.first { byID[$0]?.k == "m" } ?? l.first
        guard model.far else { model.reading = nil; return }
        if let r = l.lazy.compactMap({ self.byID[$0] }).first(where: { $0.i != nil && $0.day != nil }) { model.reading = .init(i: r.i!, day: r.day!) }
    }
    private func scrolled() {
        let far = cv.contentOffset.y > -cv.contentInset.top + cv.bounds.height * 0.8, end = atEnd
        if model.far != far { model.far = far }
        if model.atEnd != end { model.atEnd = end; if end { model.reachedEnd() } }
        if cv.contentSize.height > 0, cv.contentOffset.y + cv.bounds.height * 2.5 > cv.contentSize.height { model.older() }
    }
    private func showDay() {
        if model.back != nil { withAnimation { model.back = nil } }
        let y = cv.contentOffset.y + cv.bounds.height - (insets?.top ?? 0) - 30
        guard let p = cv.indexPathForItem(at: CGPoint(x: cv.bounds.midX, y: y)) ?? cv.indexPathForItem(at: CGPoint(x: cv.bounds.midX, y: y - 40)), let id = data.itemIdentifier(for: p), let r = byID[id] else { return }
        let d = r.k == "d" ? r.t : r.day
        if let i = r.i, let n = model.info?.count, n > 1 { let x = Double(i) / Double(n - 1); if abs(x - model.through) > 0.004 { model.through = x } }
        if let d, model.day != d { model.day = d }
        if !model.dayOn { withAnimation(.easeOut(duration: 0.15)) { model.dayOn = true } }
        dayTask?.cancel(); dayTask = Task { try? await Task.sleep(for: .seconds(Testing.hold ? 12 : 1.7)); if !Task.isCancelled { withAnimation(.easeIn(duration: 0.3)) { model.dayOn = false } } }
    }

    /* ------------------------------------------------------------ swiping a message to reply, and holding one */
    private func rowAt(_ g: UIGestureRecognizer) -> (UICollectionViewCell, Row)? {
        guard let p = cv.indexPathForItem(at: g.location(in: cv)), let id = data.itemIdentifier(for: p), let r = byID[id], let c = cv.cellForItem(at: p) else { return nil }
        return (c, r)
    }
    override func gestureRecognizerShouldBegin(_ g: UIGestureRecognizer) -> Bool {
        guard let p = g as? UIPanGestureRecognizer else { return true }
        guard picked == nil, !model.plain, p.numberOfTouches < 2 else { return false }
        let v = p.velocity(in: self); if v.x < 0, -v.x > abs(v.y) * 1.8 { return true }
        guard v.x > 0, v.x > abs(v.y) * 1.6, p.location(in: self).x > 26, let (_, r) = rowAt(p) else { return false }
        return r.k == "m" && r.sch != 1 && r.none == nil && model.canReply
    }
    @objc private func panned(_ g: UIPanGestureRecognizer) {
        switch g.state {
        case .began where g.velocity(in: self).x < 0: peek()
        case .changed where !times.isEmpty: let d = min(0, max(-78, g.translation(in: self).x * 0.8)); for c in cv.visibleCells { c.contentView.transform = CGAffineTransform(translationX: d, y: 0) }
        case .ended where !times.isEmpty, .cancelled where !times.isEmpty: unpeek()
        case .began: if let (c, r) = rowAt(g) { swipe = (c, r, false); icon.frame = CGRect(x: 6, y: 0, width: 34, height: 34); icon.center.y = convert(c.bounds, from: c).midY }
        case .changed:
            guard var s = swipe else { return }
            let x = max(0, g.translation(in: self).x), d = min(84, x * 0.75), on = d > 50
            s.cell.contentView.transform = CGAffineTransform(translationX: d, y: 0); icon.alpha = min(1, d / 50); icon.transform = CGAffineTransform(scaleX: on ? 1.15 : 0.6 + d / 125, y: on ? 1.15 : 0.6 + d / 125)
            if on != s.on { s.on = on; if on { Buzz.thud() } }
            swipe = s
        default:
            guard let s = swipe else { return }; swipe = nil
            UIView.animate(withDuration: 0.34, delay: 0, usingSpringWithDamping: 0.78, initialSpringVelocity: 0) { s.cell.contentView.transform = .identity; self.icon.alpha = 0 }
            if s.on, g.state == .ended { model.reply(s.row) }
        }
    }
    /// Two fingers make the text bigger or smaller, everywhere in the app.
    @objc private func pinched(_ g: UIPinchGestureRecognizer) {
        if g.state == .began { sizeWas = Prefs.shared.size; if !atEnd { rested() } }
        guard g.state == .began || g.state == .changed else { return }
        let n = min(26, max(14, (sizeWas * Double(g.scale)).rounded())); if n != Prefs.shared.size { Buzz.tick(); Prefs.shared.size = n; model.sized(n) }
    }
    func gestureRecognizer(_ g: UIGestureRecognizer, shouldRecognizeSimultaneouslyWith o: UIGestureRecognizer) -> Bool { (g is UIPinchGestureRecognizer && o === cv.panGestureRecognizer) || (o is UIPinchGestureRecognizer && g === cv.panGestureRecognizer) }
    /// Swiping left shows when each message was sent.
    private func peek() {
        for p in cv.indexPathsForVisibleItems { guard let id = data.itemIdentifier(for: p), let r = byID[id], r.k == "m", let t = r.tm, !t.isEmpty, let c = cv.cellForItem(at: p) else { continue }
            let l = UILabel(); l.text = t; l.font = .systemFont(ofSize: 12); l.textColor = .secondaryLabel; l.textAlignment = .center; l.adjustsFontSizeToFitWidth = true; l.transform = CGAffineTransform(scaleX: 1, y: -1); l.frame = CGRect(x: c.contentView.bounds.width + 4, y: c.contentView.bounds.midY - 10, width: 70, height: 20); c.contentView.addSubview(l); times.append(l) }
        if !times.isEmpty { Buzz.tick() }
    }
    private func unpeek() { let l = times; times = []; UIView.animate(withDuration: 0.3, delay: 0, usingSpringWithDamping: 0.85, initialSpringVelocity: 0) { for c in self.cv.visibleCells { c.contentView.transform = .identity } } completion: { _ in l.forEach { $0.removeFromSuperview() } } }
    @objc private func held(_ g: UILongPressGestureRecognizer) {
        guard g.state == .began, picked == nil, !model.plain, let (c, r) = rowAt(g), r.k == "m" || r.k == "c" || r.k == "s" else { return }
        Buzz.thud(); model.hold(r, c.convert(c.bounds, to: nil))
    }
}

/// iOS moves what's in a row away from the clock and the home bar. This list is upside down, so a long message half behind the
/// message box was pushed up over the one above it. Its rows go under both on purpose: nothing is to be moved, up or down.
private extension UIEdgeInsets { var sides: UIEdgeInsets { UIEdgeInsets(top: 0, left: left, bottom: 0, right: right) } }
final class FlatList: UICollectionView { override var safeAreaInsets: UIEdgeInsets { super.safeAreaInsets.sides } }

/// Always measured at the list's own width: left to itself, a cell can answer for a wider one, and come out a line short.
/// What every row looks at. A change here reaches all of them, wherever they are, without the list having to draw each one again.
@MainActor @Observable final class RowsLook {
    var style = RowStyle()
    var picked: Set<Int>? = nil
}
struct LiveRow: View {
    let row: Row, live: RowsLook, act: RowActions, flash: Bool, tap: () -> Void
    var body: some View {
        PickRow(on: live.picked.map { p in row.k == "m" ? p.contains(row.i ?? -1) : nil }, tap: tap) { RowView(row: row, style: live.style, act: act, flash: flash) }
    }
}

final class RowCell: UICollectionViewCell {
    override var safeAreaInsets: UIEdgeInsets { super.safeAreaInsets.sides }
    override func preferredLayoutAttributesFitting(_ a: UICollectionViewLayoutAttributes) -> UICollectionViewLayoutAttributes {
        let p = a.copy() as! UICollectionViewLayoutAttributes
        p.frame.size.height = contentView.systemLayoutSizeFitting(CGSize(width: a.size.width, height: UIView.layoutFittingCompressedSize.height), withHorizontalFittingPriority: .required, verticalFittingPriority: .fittingSizeLevel).height
        return p
    }
}

/// Rows one under the other. Each is measured once, when it first comes into view, and remembered until it changes. A row above
/// what you're reading that turns out taller or shorter moves the page by as much, so nothing jumps. A row that can't make up
/// its mind about its height is left as it is after a few tries, so the list can never go round in circles.
final class RowLayout: UICollectionViewLayout {
    var id: (Int) -> String = { _ in "" }
    private var known: [String: CGFloat] = [:], tries: [String: Int] = [:], width: CGFloat = 0
    private var tops: [CGFloat] = [0], attrs: [Int: UICollectionViewLayoutAttributes] = [:], stale = true
    private var guess: CGFloat = 60

    func forget(_ ids: [String]?) { if let ids { for i in ids { tries[i] = nil } } else { known = [:]; tries = [:] }; stale = true }
    override func prepare() {
        super.prepare(); guard let cv = collectionView else { return }
        if cv.bounds.width != width { width = cv.bounds.width; known = [:]; tries = [:]; stale = true }
        let n = cv.numberOfSections > 0 ? cv.numberOfItems(inSection: 0) : 0
        guard stale || n != tops.count - 1 else { return }
        stale = false; attrs = [:]; if known.count > 12 { guess = known.values.reduce(0, +) / CGFloat(known.count) }
        tops = [0]; tops.reserveCapacity(n + 1); var y: CGFloat = 0
        for i in 0..<n { y += known[id(i)] ?? guess; tops.append(y) }
    }
    override var collectionViewContentSize: CGSize { CGSize(width: width, height: tops.last ?? 0) }
    private func at(_ i: Int) -> UICollectionViewLayoutAttributes {
        if let a = attrs[i] { return a }
        let a = UICollectionViewLayoutAttributes(forCellWith: IndexPath(item: i, section: 0)); a.frame = CGRect(x: 0, y: tops[i], width: width, height: max(0, tops[i + 1] - tops[i])); attrs[i] = a; return a
    }
    /// The row at a height, by halving.
    private func row(_ y: CGFloat) -> Int { var a = 0, b = max(0, tops.count - 2); while a < b { let m = (a + b + 1) / 2; if tops[m] <= y { a = m } else { b = m - 1 } }; return a }
    override func layoutAttributesForElements(in r: CGRect) -> [UICollectionViewLayoutAttributes]? {
        guard tops.count > 1 else { return [] }
        var out: [UICollectionViewLayoutAttributes] = [], i = row(r.minY); while i < tops.count - 1, tops[i] <= r.maxY { out.append(at(i)); i += 1 }; return out
    }
    override func layoutAttributesForItem(at p: IndexPath) -> UICollectionViewLayoutAttributes? { p.item < tops.count - 1 ? at(p.item) : nil }
    override func shouldInvalidateLayout(forBoundsChange b: CGRect) -> Bool { b.width != width }
    override func shouldInvalidateLayout(forPreferredLayoutAttributes p: UICollectionViewLayoutAttributes, withOriginalAttributes o: UICollectionViewLayoutAttributes) -> Bool {
        let k = id(p.indexPath.item), h = p.frame.height.rounded(.up)
        if abs(o.frame.height - h) < 1 { known[k] = h; return false }
        let n = tries[k, default: 0]; guard n < 8 else { return false }
        tries[k] = n + 1; known[k] = h; return true
    }
    override func invalidationContext(forPreferredLayoutAttributes p: UICollectionViewLayoutAttributes, withOriginalAttributes o: UICollectionViewLayoutAttributes) -> UICollectionViewLayoutInvalidationContext {
        let c = super.invalidationContext(forPreferredLayoutAttributes: p, withOriginalAttributes: o), d = p.frame.height.rounded(.up) - o.frame.height
        shift(p.indexPath.item, d); c.contentSizeAdjustment = CGSize(width: 0, height: d)
        if let cv = collectionView, o.frame.minY < cv.contentOffset.y, cv.contentOffset.y > -cv.contentInset.top + 1 { c.contentOffsetAdjustment = CGPoint(x: 0, y: d) }
        return c
    }
    /// One row came out taller or shorter than thought: only what's after it moves (working out the whole list again for each row that comes into view is slow in a long conversation).
    private func shift(_ i: Int, _ d: CGFloat) {
        guard !stale, i < tops.count - 1 else { stale = true; return }
        for k in (i + 1)..<tops.count { tops[k] += d }
        attrs = attrs.filter { $0.key < i }
    }
    override func invalidateLayout(with c: UICollectionViewLayoutInvalidationContext) { if c.invalidateEverything || c.invalidateDataSourceCounts { stale = true }; super.invalidateLayout(with: c) }
}

/// A row while choosing several: a circle beside it, and a tap anywhere chooses it.
struct PickRow<C: View>: View {
    let on: Bool??, tap: () -> Void, row: C
    init(on: Bool??, tap: @escaping () -> Void, @ViewBuilder row: () -> C) { self.on = on; self.tap = tap; self.row = row() }
    var body: some View {
        if let on {
            HStack(spacing: 0) { Image(systemName: on == true ? "checkmark.circle.fill" : "circle").font(.title3).foregroundStyle(on == true ? Theme.accent : Theme.dim).opacity(on == nil ? 0 : 1).frame(width: 34).padding(.leading, 8); row.allowsHitTesting(false) }.contentShape(.rect).onTapGesture { if on != nil { tap() } }.accessibilityAddTraits(on == true ? .isSelected : [])
        } else { row }
    }
}
