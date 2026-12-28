import SwiftUI
import VisionKit
import AVFoundation

struct ConnectView: View {
    /// Another computer, beside the one there is.
    var adding = false
    @Environment(\.dismiss) private var dismiss
    @State private var address = ""
    @State private var code = ""
    @State private var why = ""
    @State private var busy = false
    @State private var scan = false
    @FocusState private var on: Int?
    private var digits: String { String(code.filter(\.isNumber).prefix(8)) }
    private var name: String { UIDevice.current.model + " app" }
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                if !adding { Image(systemName: "bubble.left.and.text.bubble.right.fill").font(.system(size: 46)).foregroundStyle(Theme.solid.gradient).padding(.top, 44); Text("Connect to your computer").font(.largeTitle.bold()) }
                if adding { Text("It needs the same messages, kept the same by Messages Phone. When one computer is off or asleep, the other is used.").foregroundStyle(Theme.dim) }
                if Store.shared.again, !adding { Text("This phone was disconnected, so its copy of your messages was removed. Connect again to carry on.").font(.callout).padding(14).background(Theme.note, in: .rect(cornerRadius: 14)) }
                Text("On \(adding ? "that" : "your") computer, open Messages Phone and choose **Connect a phone**. It shows a square code to scan and an 8-digit number.").foregroundStyle(Theme.dim)
                if DataScannerViewController.isSupported { BigButton(t: "Scan the code", icon: "qrcode.viewfinder") { Task { if await AVCaptureDevice.requestAccess(for: .video) { why = ""; scan = true } else { why = "My Messages isn’t allowed to use the camera. Type the address instead, or allow it in the iPhone’s Settings, under Apps." } } } }
                VStack(alignment: .leading, spacing: 8) {
                    Text("Address").font(.subheadline.weight(.semibold))
                    TextField("your-computer.your-network.ts.net", text: $address).keyboardType(.URL).textContentType(.URL).textInputAutocapitalization(.never).autocorrectionDisabled().focused($on, equals: 1).submitLabel(.next).onSubmit { on = 2 }.padding(14).background(Theme.card, in: .rect(cornerRadius: 14)).accessibilityIdentifier("address")
                    Text("8-digit number").font(.subheadline.weight(.semibold)).padding(.top, 8)
                    TextField("1234 5678", text: $code).keyboardType(.numberPad).textContentType(.oneTimeCode).font(.title2.monospacedDigit()).focused($on, equals: 2).padding(14).background(Theme.card, in: .rect(cornerRadius: 14)).accessibilityIdentifier("code")
                }
                if !why.isEmpty { Label(why, systemImage: "exclamationmark.circle.fill").font(.callout).foregroundStyle(Theme.red).accessibilityIdentifier("why") }
                BigButton(t: "Connect", busy: busy) { go() }.disabled(address.isEmpty || digits.count < 8).accessibilityIdentifier("connect")
                Text("Tailscale needs to be on, on this phone and on the computer. Your messages go straight between the two, and nowhere else.").font(.footnote).foregroundStyle(Theme.dim)
            }.padding(.horizontal, 24).padding(.top, adding ? 14 : 0).padding(.bottom, 40)
        }.scrollDismissesKeyboard(.interactively).background(Color(.systemBackground)).navigationTitle(adding ? "Your other computer" : "").navigationBarTitleDisplayMode(.inline)
        .sheet(isPresented: $scan) { CodeScanner { t in scan = false; if let u = URL(string: t), let h = u.host(), h.hasSuffix(".ts.net") { address = "https://" + h + (u.port.map { ":\($0)" } ?? ""); on = 2 } else { why = "That code isn’t from Messages Phone." } }.ignoresSafeArea() }
        .onChange(of: digits) { _, d in if d.count == 8, !address.isEmpty, !busy { go() } }
    }
    private func go() {
        guard !busy else { return }; busy = true; why = ""; on = nil
        Task { do { try await Net.shared.pair(address, code: digits, name: name, adding: adding); Buzz.good(); if adding { Store.shared.pause(); Store.shared.follow(); dismiss() } else { await Store.shared.connected() } } catch { why = error.localizedDescription; code = ""; Buzz.bad() }; busy = false }
    }
}

struct CodeScanner: UIViewControllerRepresentable {
    let found: (String) -> Void
    func makeUIViewController(context: Context) -> DataScannerViewController { let v = DataScannerViewController(recognizedDataTypes: [.barcode(symbologies: [.qr])], isHighlightingEnabled: true); v.delegate = context.coordinator; return v }
    func updateUIViewController(_ v: DataScannerViewController, context: Context) { try? v.startScanning() }
    func makeCoordinator() -> C { C(found) }
    final class C: NSObject, DataScannerViewControllerDelegate {
        let found: (String) -> Void; var done = false
        init(_ f: @escaping (String) -> Void) { found = f }
        func dataScanner(_ s: DataScannerViewController, didAdd l: [RecognizedItem], allItems: [RecognizedItem]) { for case .barcode(let b) in l { if !done, let t = b.payloadStringValue { done = true; s.stopScanning(); found(t) } } }
    }
}
