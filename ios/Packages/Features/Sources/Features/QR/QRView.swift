import SwiftUI
import VisionKit
import CoreImage.CIFilterBuiltins
import Core
import Domain
import DesignSystem

public struct QRView: View {
    @Environment(\.koshScreen) private var screen
    @State private var viewModel: QRViewModel
    private let onPay: @MainActor (Person) -> Void

    /// - Parameter onPay: Opens the Pay flow for the scanned person.
    public init(me: Session?, findPerson: FindPersonUseCase, onPay: @escaping @MainActor (Person) -> Void) {
        _viewModel = State(initialValue: QRViewModel(me: me, findPerson: findPerson))
        self.onPay = onPay
    }

    public var body: some View {
        @Bindable var viewModel = viewModel

        VStack(spacing: screen.h(KoshSpacing.l)) {
            Picker("Mode", selection: $viewModel.mode) {
                ForEach(QRViewModel.Mode.allCases) { Text($0.rawValue).tag($0) }
            }
            .pickerStyle(.segmented)

            switch viewModel.mode {
            case .scan: scan
            case .myCode: myCode
            }
            Spacer(minLength: 0)
        }
        .koshContentColumn()
        .padding(.vertical, screen.h(KoshSpacing.m))
        .background(KoshColor.background)
        .navigationTitle("Scan QR")
        .navigationBarTitleDisplayMode(.inline)
    }

    // MARK: - Scan

    @ViewBuilder
    private var scan: some View {
        if let message = viewModel.message {
            InfoBanner(.warning, message: message)
        }

        if QRScanner.isAvailable {
            QRScanner { text in use(text) }
                .frame(height: screen.h(360))
                .clipShape(RoundedRectangle(cornerRadius: KoshSpacing.cardRadius, style: .continuous))
                .overlay(alignment: .bottom) {
                    Text(viewModel.isLookingUp ? "Looking up…" : "Point at a Kosh code")
                        .font(KoshFont.subhead(screen).weight(.medium))
                        .foregroundStyle(.white)
                        .padding(.horizontal, KoshSpacing.m)
                        .padding(.vertical, KoshSpacing.xs)
                        .background(.black.opacity(0.5), in: Capsule())
                        .padding(KoshSpacing.m)
                }
                .accessibilityLabel("Camera. Point at a Kosh code to pay.")
        } else {
            noCamera
        }
    }

    /// The Simulator and some devices have no scanner: type a code instead.
    private var noCamera: some View {
        @Bindable var viewModel = viewModel
        return VStack(alignment: .leading, spacing: KoshSpacing.m) {
            Label("Scanning isn't available on this device. Type or paste a code instead.", systemImage: "camera.metering.unknown")
                .font(KoshFont.subhead(screen))
                .foregroundStyle(KoshColor.textSecondary)

            HStack {
                TextField("kosh://pay?handle=…", text: $viewModel.typedCode)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .font(KoshFont.body(screen).monospaced())
                    .accessibilityLabel("Kosh code")
                Button("Use") { use(viewModel.typedCode) }
                    .font(KoshFont.body(screen).weight(.semibold))
                    .disabled(viewModel.typedCode.isEmpty || viewModel.isLookingUp)
            }
            .koshCard(padding: KoshSpacing.m)

            Text("Try a demo code")
                .font(KoshFont.headline(screen))
            HStack(spacing: KoshSpacing.s) {
                ForEach(["amit", "priya", "rahul"], id: \.self) { handle in
                    Button("@\(handle)") { use(PayCode(handle: handle).url.absoluteString) }
                        .buttonStyle(.bordered)
                        .tint(KoshColor.primary)
                        .accessibilityLabel("Demo code for @\(handle)")
                }
            }
        }
    }

    private func use(_ text: String) {
        Task {
            if let person = await viewModel.person(for: text) {
                onPay(person)
            }
        }
    }

    // MARK: - My code

    @ViewBuilder
    private var myCode: some View {
        if let me = viewModel.me, let code = viewModel.myCode {
            VStack(spacing: KoshSpacing.m) {
                QRCodeImage(text: code.url.absoluteString)
                    .frame(width: screen.square(240), height: screen.square(240))
                    .padding(KoshSpacing.m)
                    .background(.white, in: RoundedRectangle(cornerRadius: KoshSpacing.cardRadius, style: .continuous))
                    .accessibilityLabel("Your Kosh code")
                Text(me.name)
                    .font(KoshFont.headline(screen))
                Text("@\(me.handle)")
                    .font(KoshFont.subhead(screen))
                    .foregroundStyle(KoshColor.textSecondary)
                Text("Show this to someone with Kosh so they can pay you.")
                    .font(KoshFont.subhead(screen))
                    .foregroundStyle(KoshColor.textSecondary)
                    .multilineTextAlignment(.center)
            }
            .frame(maxWidth: .infinity)
            .koshCard(padding: KoshSpacing.l)
        } else {
            InfoBanner(.warning, message: "Sign in to see your code.")
        }
    }
}

/// Draws `text` as a crisp QR code.
private struct QRCodeImage: View {
    let text: String

    var body: some View {
        if let image = Self.render(text) {
            Image(decorative: image, scale: 1)
                .interpolation(.none)
                .resizable()
                .scaledToFit()
        } else {
            Image(systemName: "qrcode").resizable().scaledToFit()
        }
    }

    private static func render(_ text: String) -> CGImage? {
        let filter = CIFilter.qrCodeGenerator()
        filter.message = Data(text.utf8)
        filter.correctionLevel = "M"
        guard let output = filter.outputImage?.transformed(by: CGAffineTransform(scaleX: 10, y: 10)) else { return nil }
        return CIContext().createCGImage(output, from: output.extent)
    }
}

/// Live camera that reports the first QR code it sees (VisionKit).
private struct QRScanner: UIViewControllerRepresentable {
    let onScan: (String) -> Void

    static var isAvailable: Bool {
        DataScannerViewController.isSupported && DataScannerViewController.isAvailable
    }

    func makeUIViewController(context: Context) -> DataScannerViewController {
        let scanner = DataScannerViewController(
            recognizedDataTypes: [.barcode(symbologies: [.qr])],
            qualityLevel: .balanced,
            isHighlightingEnabled: true
        )
        scanner.delegate = context.coordinator
        try? scanner.startScanning()
        return scanner
    }

    func updateUIViewController(_ scanner: DataScannerViewController, context: Context) {
        context.coordinator.onScan = onScan
    }

    static func dismantleUIViewController(_ scanner: DataScannerViewController, coordinator: Coordinator) {
        scanner.stopScanning()
    }

    func makeCoordinator() -> Coordinator { Coordinator(onScan: onScan) }

    @MainActor
    final class Coordinator: NSObject, DataScannerViewControllerDelegate {
        var onScan: (String) -> Void
        private var lastPayload: String?

        init(onScan: @escaping (String) -> Void) {
            self.onScan = onScan
        }

        func dataScanner(_ dataScanner: DataScannerViewController, didAdd addedItems: [RecognizedItem], allItems: [RecognizedItem]) {
            for case .barcode(let barcode) in addedItems {
                // The same code stays in view for many frames; report it once.
                guard let payload = barcode.payloadStringValue, payload != lastPayload else { continue }
                lastPayload = payload
                onScan(payload)
                return
            }
        }
    }
}
