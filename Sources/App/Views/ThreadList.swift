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
    private var byID: [String: Row] = [:], order: [String] = [], style = RowStyle(), flash: String? = nil
    private(set) var insets: EdgeInsets?
    private var picked: Set<Int>?
    private var times: [UILabel] = [] = nil
    private var swipe: (cell: UICollectionViewCell, row: Row, on: Bool)?, icon = UIImageView(image: UIImage(systemName: "arrowshape.turn.up.left.fill"))
    private var dayTask: Task<Void, Never>?, laidOut: CGFloat = 0

    init(model: ThreadModel) {
        self.model = model
        super.init(frame: .zero)
        let item = NSCollectionLayoutSize(widthDimension: .fractionalWidth(1), heightDimension: .estimated(64))
        let layout = UICollectionViewCompositionalLayout(section: NSCollectionLayoutSection(group: .vertical(layoutSize: item, subitems: [NSCollectionLayoutItem(layoutSize: item)])))
        cv = UICollectionView(frame: .zero, collectionViewLayout: layout)
        cv.transform = CGAffineTransform(scaleX: 1, y: -1)
        cv.backgroundColor = .clear; cv.delegate = self; cv.contentInsetAdjustmentBehavior = .never; cv.keyboardDismissMode = .interactive; cv.alwaysBounceVertical = true; cv.scrollsToTop = false; cv.allowsSelection = false
        cv.accessibilityIdentifier = "thread"
        for e in [cv.topEdgeEffect, cv.bottomEdgeEffect] { e.isHidden = true }
        addSubview(cv)
        let cell = UICollectionView.CellRegistration<UICollectionViewCell, String> { [weak self] c, _, id in
            guard let self, let r = byID[id] else { return }
            let on = flash == id
            c.contentConfiguration = UIHostingConfiguration { PickRow(on: self.picked.map { p in r.k == "m" ? p.contains(r.i ?? -1) : nil }, tap: { [weak self] in self?.model.pick(r.i) }) { RowView(row: r, style: self.style, act: self.model.actions, flash: on) }.scaleEffect(x: 1, y: -1) }.margins(.all, 0).minSize(width: 0, height: 0)
            c.backgroundConfiguration = .clear()
        }
        data = UICollectionViewDiffableDataSource(collectionView: cv) { $0.dequeueConfiguredReusableCell(using: cell, for: $1, item: $2) }
        icon.tintColor = .tintColor; icon.alpha = 0; icon.contentMode = .center; addSubview(icon)

        let pan = UIPanGestureRecognizer(target: self, action: #selector(panned)); pan.delegate = self; cv.addGestureRecognizer(pan)
        let hold = UILongPressGestureRecognizer(target: self, action: #selector(held)); hold.minimumPressDuration = 0.32; hold.delegate = self; cv.addGestureRecognizer(hold)
    }
    required init?(coder: NSCoder) { fatalError() }

    override func layoutSubviews() {
        super.layoutSubviews()
        if cv.bounds.size != bounds.size { let end = atEnd; cv.bounds.size = bounds.size; cv.center = CGPoint(x: bounds.midX, y: bounds.midY); if end { toEnd(false) } }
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
        let end = atEnd, old = flash; style = s; flash = f
        byID = Dictionary(rows.map { ($0.id, $0) }) { a, _ in a }; order = next
        var snap = NSDiffableDataSourceSnapshot<Int, String>(); snap.appendSections([0]); snap.appendItems(next)
        let redo = restyled ? next.filter { was[$0] != nil } : next.filter { id in was[id].map { $0 != byID[id]! } ?? false || (flashed && was[id] != nil && (id == f || id == old)) }
        snap.reconfigureItems(redo)
        if before.isEmpty || restyled { UIView.performWithoutAnimation { data.apply(snap, animatingDifferences: false); cv.layoutIfNeeded() }; if end { toEnd(false) }; return }
        if end { data.apply(snap, animatingDifferences: window != nil && !UIAccessibility.isReduceMotionEnabled && abs(next.count - before.count) < 12) { [weak self] in if let self, !cv.isTracking, !cv.isDecelerating { toEnd(true) } }; return }
        // reading further up: what's on screen stays exactly where it is
        let mark = cv.indexPathsForVisibleItems.sorted().compactMap { p -> (String, CGFloat)? in guard let id = data.itemIdentifier(for: p), byID[id] != nil, let a = cv.layoutAttributesForItem(at: p) else { return nil }; return (id, a.frame.minY - cv.contentOffset.y) }.first
        UIView.performWithoutAnimation {
            data.apply(snap, animatingDifferences: false); cv.layoutIfNeeded()
            if let mark, let p = data.indexPath(for: mark.0), let a = cv.layoutAttributesForItem(at: p) { let d = a.frame.minY - cv.contentOffset.y - mark.1; if abs(d) > 0.5 { cv.contentOffset.y += d } }
        }
    }
    func set(picked p: Set<Int>?) {
        guard p != picked else { return }; let was = picked; picked = p
        let l = cv.indexPathsForVisibleItems.compactMap { data.itemIdentifier(for: $0) }, all = (was == nil) != (p == nil)
        var s = data.snapshot(); s.reconfigureItems(all ? s.itemIdentifiers : l.filter { id in byID[id]?.i.map { (was ?? []).contains($0) != (p ?? []).contains($0) } ?? false }); data.apply(s, animatingDifferences: false)
    }
    func toEnd(_ animated: Bool) { cv.setContentOffset(CGPoint(x: 0, y: -cv.contentInset.top), animated: animated) }
    /// Brings a message to the middle. Rows above it are measured as they come into view, so it's checked again.
    func show(_ id: String) {
        guard let p = data.indexPath(for: id) else { return }
        UIView.performWithoutAnimation { for _ in 0..<4 { cv.scrollToItem(at: p, at: .centeredVertically, animated: false); cv.layoutIfNeeded() } }
        scrolled()
    }

    /* ------------------------------------------------------------ scrolling */
    func scrollViewDidScroll(_ s: UIScrollView) { scrolled(); guard s.isTracking || s.isDecelerating || s.isDragging else { return }; showDay() }
    private func scrolled() {
        let far = cv.contentOffset.y > -cv.contentInset.top + cv.bounds.height * 0.8, end = atEnd
        if model.far != far { model.far = far }
        if model.atEnd != end { model.atEnd = end; if end { model.reachedEnd() } }
        if cv.contentSize.height > 0, cv.contentOffset.y + cv.bounds.height * 2.5 > cv.contentSize.height { model.older() }
    }
    private func showDay() {
        let y = cv.contentOffset.y + cv.bounds.height - (insets?.top ?? 0) - 30
        guard let p = cv.indexPathForItem(at: CGPoint(x: cv.bounds.midX, y: y)) ?? cv.indexPathForItem(at: CGPoint(x: cv.bounds.midX, y: y - 40)), let id = data.itemIdentifier(for: p), let r = byID[id] else { return }
        let d = r.k == "d" ? r.t : r.day
        if let d, model.day != d { model.day = d }
        if !model.dayOn { withAnimation(.easeOut(duration: 0.15)) { model.dayOn = true } }
        dayTask?.cancel(); dayTask = Task { try? await Task.sleep(for: .seconds(1.3)); if !Task.isCancelled { withAnimation(.easeIn(duration: 0.3)) { model.dayOn = false } } }
    }

    /* ------------------------------------------------------------ swiping a message to reply, and holding one */
    private func rowAt(_ g: UIGestureRecognizer) -> (UICollectionViewCell, Row)? {
        guard let p = cv.indexPathForItem(at: g.location(in: cv)), let id = data.itemIdentifier(for: p), let r = byID[id], let c = cv.cellForItem(at: p) else { return nil }
        return (c, r)
    }
    override func gestureRecognizerShouldBegin(_ g: UIGestureRecognizer) -> Bool {
        guard let p = g as? UIPanGestureRecognizer else { return true }
        guard picked == nil else { return false }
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
    /// Swiping left shows when each message was sent.
    private func peek() {
        for p in cv.indexPathsForVisibleItems { guard let id = data.itemIdentifier(for: p), let r = byID[id], r.k == "m", let t = r.tm, !t.isEmpty, let c = cv.cellForItem(at: p) else { continue }
            let l = UILabel(); l.text = t; l.font = .systemFont(ofSize: 12); l.textColor = .secondaryLabel; l.textAlignment = .center; l.adjustsFontSizeToFitWidth = true; l.transform = CGAffineTransform(scaleX: 1, y: -1); l.frame = CGRect(x: c.contentView.bounds.width + 4, y: c.contentView.bounds.midY - 10, width: 70, height: 20); c.contentView.addSubview(l); times.append(l) }
        if !times.isEmpty { Buzz.tick() }
    }
    private func unpeek() { let l = times; times = []; UIView.animate(withDuration: 0.3, delay: 0, usingSpringWithDamping: 0.85, initialSpringVelocity: 0) { for c in self.cv.visibleCells { c.contentView.transform = .identity } } completion: { _ in l.forEach { $0.removeFromSuperview() } } }
    @objc private func held(_ g: UILongPressGestureRecognizer) {
        guard g.state == .began, picked == nil, let (c, r) = rowAt(g), r.k == "m" || r.k == "c" || r.k == "s" else { return }
        Buzz.thud(); model.hold(r, c.convert(c.bounds, to: nil))
    }
}

/// A row while choosing several: a circle beside it, and a tap anywhere chooses it.
struct PickRow<C: View>: View {
    let on: Bool??, tap: () -> Void, row: C
    init(on: Bool??, tap: @escaping () -> Void, @ViewBuilder row: () -> C) { self.on = on; self.tap = tap; self.row = row() }
    var body: some View {
        if let on {
            HStack(spacing: 0) { Image(systemName: on == true ? "checkmark.circle.fill" : "circle").font(.title3).foregroundStyle(on == true ? Color.accentColor : Theme.dim).opacity(on == nil ? 0 : 1).frame(width: 34).padding(.leading, 8); row.allowsHitTesting(false) }.contentShape(.rect).onTapGesture { if on != nil { tap() } }.accessibilityAddTraits(on == true ? .isSelected : [])
        } else { row }
    }
}
