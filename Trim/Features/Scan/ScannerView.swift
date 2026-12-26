import AVFoundation
import SwiftUI
import Vision
import VisionKit

/// The camera scanner plus a field to type a barcode. Pushed in the add
/// flow. Handles invalid codes and network errors itself and passes every
/// other outcome to the add flow.
struct ScannerView: View {
    private enum Camera {
        case checking
        case ready
        case unavailable(String)
    }

    /// A code whose lookup hit a network error, kept for Retry.
    private struct Pending {
        let raw: String
        let symbology: Symbology?
        let barcode: String
    }

    @Environment(\.scanLookup) private var scanLookup
    @State private var camera: Camera = .checking
    @State private var isScanning = true
    @State private var isLooking = false
    @State private var typed = ""
    @State private var typedInvalid = false
    @State private var networkError: Pending?
    @FocusState private var typedFocused: Bool

    /// Receives `saved`, `newProduct`, `notFound` and `inStore`.
    let onOutcome: (ScanOutcome) -> Void
    /// "Enter manually" after a network error, with the barcode to attach.
    let onEnterManually: (String) -> Void

    var body: some View {
        VStack(spacing: 0) {
            cameraArea
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(Color.black)
                .overlay {
                    if isLooking {
                        ProgressView("Looking up…")
                            .padding()
                            .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 12))
                    }
                }

            if let networkError {
                networkBanner(networkError)
            }

            typedField
        }
        .navigationTitle("Scan")
        .navigationBarTitleDisplayMode(.inline)
        // The camera's black runs under the bar, where a light-mode title
        // would be black too.
        .toolbarBackground(Color.black, for: .navigationBar)
        .toolbarBackground(.visible, for: .navigationBar)
        .toolbarColorScheme(.dark, for: .navigationBar)
        .task { await checkCamera() }
    }

    // MARK: Camera

    @ViewBuilder
    private var cameraArea: some View {
        switch camera {
        case .checking:
            ProgressView().tint(.white)
        case .ready:
            if isScanning && networkError == nil && !isLooking {
                BarcodeScanner { raw, symbology in
                    Task { await look(up: raw, symbology: symbology, typed: false) }
                }
            } else {
                Color.black
            }
        case .unavailable(let reason):
            Text(reason)
                .foregroundStyle(.white)
                .multilineTextAlignment(.center)
                .padding()
        }
    }

    private func checkCamera() async {
        guard case .checking = camera else { return }
        guard DataScannerViewController.isSupported else {
            camera = .unavailable("This device can't scan barcodes. Type the barcode below.")
            return
        }
        guard await AVCaptureDevice.requestAccess(for: .video) else {
            camera = .unavailable("Camera access is off. Turn it on in Settings → Trim, or type the barcode below.")
            return
        }
        guard DataScannerViewController.isAvailable else {
            camera = .unavailable("The camera isn't available right now. Type the barcode below.")
            return
        }
        camera = .ready
    }

    // MARK: Typed field

    private var typedField: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                TextField("Type barcode", text: $typed)
                    .keyboardType(.numberPad)
                    .focused($typedFocused)
                    .textFieldStyle(.roundedBorder)
                    .onChange(of: typed) { typedInvalid = false }
                Button("Look up") {
                    typedFocused = false
                    Task { await look(up: typed, symbology: nil, typed: true) }
                }
                .buttonStyle(.borderedProminent)
                .lineArtFilledLabel()
                .disabled(typed.trimmed.isEmpty || isLooking)
            }
            if typedInvalid {
                Text("Check the barcode: a digit is missing or wrong")
                    .font(.footnote)
                    .foregroundStyle(.red)
            } else {
                Text("Type every digit, including the small ones outside the bars")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
        }
        .padding()
        .background(.bar)
    }

    // MARK: Network error

    private func networkBanner(_ pending: Pending) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Label("Network error — couldn't reach Open Food Facts", systemImage: "wifi.exclamationmark")
                .font(.subheadline.weight(.semibold))
            HStack {
                Button("Retry") {
                    Task { await look(up: pending.raw, symbology: pending.symbology, typed: pending.symbology == nil) }
                }
                .buttonStyle(.borderedProminent)
                .lineArtFilledLabel()
                Button("Enter manually") { onEnterManually(pending.barcode) }
                    .buttonStyle(.bordered)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding()
        .background(Color.orange.opacity(0.15))
    }

    // MARK: Lookup

    private func look(up raw: String, symbology: Symbology?, typed: Bool) async {
        guard !isLooking else { return }
        isLooking = true
        networkError = nil
        let outcome = await scanLookup.resolve(raw: raw, symbology: symbology)
        isLooking = false

        switch outcome {
        case .invalid:
            // A bad camera read keeps scanning; a typed code shows why.
            typedInvalid = typed
            isScanning = true
        case .networkError(let barcode):
            networkError = Pending(raw: raw, symbology: symbology, barcode: barcode)
        case .saved, .newProduct, .notFound, .inStore:
            isScanning = false
            onOutcome(outcome)
        }
    }
}

/// `DataScannerViewController` limited to EAN-13, EAN-8 and UPC-E. A code
/// is accepted after two equal reads in a row, or one new read with no
/// removal for 0.3 s, because a steady code may produce no update.
private struct BarcodeScanner: UIViewControllerRepresentable {
    let onAccept: (String, Symbology) -> Void

    func makeUIViewController(context: Context) -> DataScannerViewController {
        let scanner = DataScannerViewController(
            recognizedDataTypes: [.barcode(symbologies: [.ean13, .ean8, .upce])],
            qualityLevel: .balanced,
            isHighlightingEnabled: true)
        scanner.delegate = context.coordinator
        try? scanner.startScanning()
        return scanner
    }

    func updateUIViewController(_ scanner: DataScannerViewController, context: Context) {
        context.coordinator.onAccept = onAccept
    }

    static func dismantleUIViewController(_ scanner: DataScannerViewController, coordinator: Coordinator) {
        scanner.stopScanning()
    }

    func makeCoordinator() -> Coordinator {
        Coordinator(onAccept: onAccept)
    }

    @MainActor
    final class Coordinator: NSObject, DataScannerViewControllerDelegate {
        private struct Read: Equatable {
            let payload: String
            let symbology: Symbology
        }

        var onAccept: (String, Symbology) -> Void
        private var lastRead: Read?
        private var pending: (read: Read, itemID: RecognizedItem.ID)?
        private var accepted = false

        init(onAccept: @escaping (String, Symbology) -> Void) {
            self.onAccept = onAccept
        }

        func dataScanner(_ scanner: DataScannerViewController, didAdd added: [RecognizedItem], allItems: [RecognizedItem]) {
            for item in added {
                handle(item, isNew: true, scanner: scanner)
            }
        }

        func dataScanner(_ scanner: DataScannerViewController, didUpdate updated: [RecognizedItem], allItems: [RecognizedItem]) {
            for item in updated {
                handle(item, isNew: false, scanner: scanner)
            }
        }

        func dataScanner(_ scanner: DataScannerViewController, didRemove removed: [RecognizedItem], allItems: [RecognizedItem]) {
            if let pending, removed.contains(where: { $0.id == pending.itemID }) {
                self.pending = nil
            }
        }

        private func handle(_ item: RecognizedItem, isNew: Bool, scanner: DataScannerViewController) {
            guard !accepted, case .barcode(let barcode) = item,
                  let payload = barcode.payloadStringValue,
                  let symbology = Self.symbology(barcode.observation.symbology)
            else { return }
            let read = Read(payload: payload, symbology: symbology)

            if read == lastRead {
                accept(read, scanner: scanner)
                return
            }
            lastRead = read
            if isNew {
                let itemID = item.id
                pending = (read, itemID)
                Task { @MainActor [weak self, weak scanner] in
                    try? await Task.sleep(for: .milliseconds(300))
                    guard let self, let scanner, let pending = self.pending, pending.itemID == itemID else { return }
                    self.accept(pending.read, scanner: scanner)
                }
            }
        }

        private func accept(_ read: Read, scanner: DataScannerViewController) {
            guard !accepted else { return }
            accepted = true
            pending = nil
            scanner.stopScanning()
            onAccept(read.payload, read.symbology)
        }

        private static func symbology(_ symbology: VNBarcodeSymbology) -> Symbology? {
            switch symbology {
            case .ean13: .ean13
            case .ean8: .ean8
            case .upce: .upce
            default: nil
            }
        }
    }
}
