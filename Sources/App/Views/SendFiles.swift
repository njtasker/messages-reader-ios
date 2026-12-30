import SwiftUI
import PhotosUI
import MessageUI
import UniformTypeIdentifiers

/// Pictures and videos on their way out of the app, as files with names of their own. They're thrown away before the next ones.
enum Outgoing {
    private static let dir = FileManager.default.temporaryDirectory.appendingPathComponent("out", isDirectory: true)
    private static func fresh() { try? FileManager.default.removeItem(at: dir); try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true) }
    static func files(_ l: [PhotosPickerItem]) async -> [URL] {
        fresh(); var out: [URL] = []
        for i in l { if let p = try? await i.loadTransferable(type: Picked.self) { out.append(p.url) } }
        return out
    }
    /// Those shared from another app: out of the folder they waited in.
    static func take(_ l: [URL]) -> [URL] {
        let to = FileManager.default.temporaryDirectory.appendingPathComponent("shared-" + UUID().uuidString.prefix(8), isDirectory: true); try? FileManager.default.createDirectory(at: to, withIntermediateDirectories: true)
        return l.enumerated().compactMap { k, u in let t = to.appendingPathComponent("Photo \(k + 1)").appendingPathExtension(u.pathExtension); return (try? FileManager.default.moveItem(at: u, to: t)) != nil ? t : nil }
    }
    static func photo(_ i: UIImage) -> URL? { fresh(); let u = dir.appendingPathComponent("Photo.jpg"); do { try i.jpegData(compressionQuality: 0.88)?.write(to: u); return u } catch { return nil } }
    static func png(_ i: UIImage) -> URL? { fresh(); let u = dir.appendingPathComponent("Messages.png"); do { try i.pngData()?.write(to: u); return u } catch { return nil } }
    /// From Files, which lends them only for a moment.
    static func picked(_ l: [URL]) -> [URL] { fresh(); return l.compactMap { u in let y = u.startAccessingSecurityScopedResource(); defer { if y { u.stopAccessingSecurityScopedResource() } }; return try? keep(u) } }
    static func keep(_ u: URL) throws -> URL {
        var to = dir.appendingPathComponent(u.lastPathComponent); let b = to.deletingPathExtension().lastPathComponent, e = to.pathExtension; var n = 2
        while FileManager.default.fileExists(atPath: to.path) { to = dir.appendingPathComponent("\(b) \(n)").appendingPathExtension(e); n += 1 }
        try FileManager.default.copyItem(at: u, to: to); return to
    }
}
struct Picked: Transferable {
    let url: URL
    static var transferRepresentation: some TransferRepresentation {
        FileRepresentation(importedContentType: .movie) { Picked(url: try Outgoing.keep($0.file)) }
        FileRepresentation(importedContentType: .image) { Picked(url: try Outgoing.keep($0.file)) }
    }
}

/// Apple's own window for writing a message, with who it's to and the pictures already in it. You press Send, and it goes from this iPhone.
struct AppleWindow: UIViewControllerRepresentable {
    let to: [String], files: [URL], done: (Bool) -> Void
    static var can: Bool { MFMessageComposeViewController.canSendText() && MFMessageComposeViewController.canSendAttachments() }
    func makeUIViewController(context: Context) -> MFMessageComposeViewController {
        let v = MFMessageComposeViewController(); v.recipients = to; v.messageComposeDelegate = context.coordinator
        for u in files { _ = v.addAttachmentURL(u, withAlternateFilename: nil) }; return v
    }
    func updateUIViewController(_ v: MFMessageComposeViewController, context: Context) {}
    func makeCoordinator() -> C { C(done) }
    final class C: NSObject, MFMessageComposeViewControllerDelegate {
        let done: (Bool) -> Void
        init(_ d: @escaping (Bool) -> Void) { done = d }
        func messageComposeViewController(_ c: MFMessageComposeViewController, didFinishWith r: MessageComposeResult) { done(r == .sent) }
    }
}

struct CameraView: UIViewControllerRepresentable {
    let done: (UIImage?) -> Void
    func makeUIViewController(context: Context) -> UIImagePickerController { let v = UIImagePickerController(); v.sourceType = .camera; v.delegate = context.coordinator; return v }
    func updateUIViewController(_ v: UIImagePickerController, context: Context) {}
    func makeCoordinator() -> C { C(done) }
    final class C: NSObject, UIImagePickerControllerDelegate, UINavigationControllerDelegate {
        let done: (UIImage?) -> Void
        init(_ d: @escaping (UIImage?) -> Void) { done = d }
        func imagePickerController(_ p: UIImagePickerController, didFinishPickingMediaWithInfo i: [UIImagePickerController.InfoKey: Any]) { done(i[.originalImage] as? UIImage) }
        func imagePickerControllerDidCancel(_ p: UIImagePickerController) { done(nil) }
    }
}

/// Rows of a conversation drawn into one picture. They're put in the window, under everything, so that what's in them is really there.
@MainActor enum Snapshot {
    static func picture(_ rows: [Row], _ style: RowStyle) async -> UIImage? {
        guard !rows.isEmpty, rows.count <= 90, let w = UIApplication.shared.connectedScenes.compactMap({ ($0 as? UIWindowScene)?.keyWindow }).first else { return nil }
        let width = style.width, under = UIView(frame: CGRect(x: 0, y: 0, width: width, height: 10)); under.isUserInteractionEnabled = false; under.accessibilityElementsHidden = true
        let hosts = rows.map { r in let h = UIHostingController(rootView: RowView(row: r, style: style, act: RowActions()).frame(width: width)); h.safeAreaRegions = []; h.view.backgroundColor = .clear; return h }
        func place() -> CGFloat { var y: CGFloat = 14; for h in hosts { let t = h.sizeThatFits(in: CGSize(width: width, height: 20_000)).height; h.view.frame = CGRect(x: 0, y: y, width: width, height: t); y += t }; return y + 18 }
        for h in hosts { under.addSubview(h.view) }
        w.insertSubview(under, at: 0); defer { under.removeFromSuperview() }
        _ = place(); try? await Task.sleep(for: .milliseconds(900))      // (its photos come a moment later, and can change how tall it is)
        let tall = place(); guard tall < 14_000 else { return nil }
        under.frame.size.height = tall; under.layoutIfNeeded(); try? await Task.sleep(for: .milliseconds(80))
        let f = UIGraphicsImageRendererFormat(); f.scale = tall > 5000 ? 2 : 3; f.opaque = true
        return UIGraphicsImageRenderer(size: CGSize(width: width, height: tall), format: f).image { c in
            UIColor.systemBackground.resolvedColor(with: w.traitCollection).setFill(); c.fill(CGRect(x: 0, y: 0, width: width, height: tall))
            for h in hosts { h.view.drawHierarchy(in: h.view.frame, afterScreenUpdates: true) }
        }
    }
}
