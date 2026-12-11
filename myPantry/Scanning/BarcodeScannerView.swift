import SwiftUI
import VisionKit

/// Full-screen live barcode scanner. Calls `onScan` once with the first barcode it reads.
struct BarcodeScannerView: View {
    var onScan: (String) -> Void
    /// When set, a "Search" button is shown for finding an item by name instead.
    var onNoBarcode: (() -> Void)?
    @Environment(\.dismiss) private var dismiss
    @State private var manualCode = ""

    var body: some View {
        NavigationStack {
            Group {
                if DataScannerViewController.isSupported && DataScannerViewController.isAvailable {
                    DataScannerRepresentable { code in
                        onScan(code)
                        dismiss()
                    }
                    .ignoresSafeArea()
                } else {
                    unavailableView
                }
            }
            .navigationTitle("Scan Barcode")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                if let onNoBarcode {
                    ToolbarItem(placement: .bottomBar) {
                        Button("Search") {
                            dismiss()
                            onNoBarcode()
                        }
                    }
                }
            }
        }
    }

    /// Shown in the simulator, on older devices, or when camera access is denied.
    private var unavailableView: some View {
        Form {
            Section {
                Text("The camera scanner is not available on this device. You can type the barcode instead.")
                    .foregroundStyle(.secondary)
            }
            Section("Barcode") {
                TextField("Numbers under the bars", text: $manualCode)
                    .keyboardType(.numberPad)
                Button("Use Barcode") {
                    onScan(manualCode)
                    dismiss()
                }
                .disabled(manualCode.filter(\.isNumber).isEmpty)
            }
        }
    }
}

private struct DataScannerRepresentable: UIViewControllerRepresentable {
    var onScan: (String) -> Void

    func makeUIViewController(context: Context) -> DataScannerViewController {
        let scanner = DataScannerViewController(
            recognizedDataTypes: [.barcode(symbologies: [.ean13, .ean8, .upce, .code128])],
            qualityLevel: .accurate,
            recognizesMultipleItems: false,
            isHighFrameRateTrackingEnabled: false,
            isHighlightingEnabled: true
        )
        scanner.delegate = context.coordinator
        // Zooming in lets you hold the phone farther back, past the lens's minimum focus
        // distance. Up close the camera keeps refocusing, which looks like rapid shaking.
        scanner.zoomFactor = min(max(2.0, scanner.minZoomFactor), scanner.maxZoomFactor)
        try? scanner.startScanning()
        return scanner
    }

    func updateUIViewController(_ controller: DataScannerViewController, context: Context) {}

    static func dismantleUIViewController(_ controller: DataScannerViewController, coordinator: Coordinator) {
        controller.stopScanning()
    }

    func makeCoordinator() -> Coordinator { Coordinator(onScan: onScan) }

    @MainActor
    final class Coordinator: NSObject, DataScannerViewControllerDelegate {
        let onScan: (String) -> Void
        private var didScan = false

        init(onScan: @escaping (String) -> Void) { self.onScan = onScan }

        func dataScanner(_ dataScanner: DataScannerViewController, didAdd addedItems: [RecognizedItem], allItems: [RecognizedItem]) {
            guard !didScan else { return }
            for item in addedItems {
                if case .barcode(let barcode) = item, let value = barcode.payloadStringValue {
                    didScan = true
                    dataScanner.stopScanning()
                    UINotificationFeedbackGenerator().notificationOccurred(.success)
                    onScan(value)
                    return
                }
            }
        }
    }
}
