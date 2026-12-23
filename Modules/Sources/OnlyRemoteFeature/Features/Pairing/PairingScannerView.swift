import ComposableArchitecture
import SwiftUI
import VisionKit

struct PairingScannerView: View {
    @State private var store = Store(initialState: PairingScannerFeature.State()) { PairingScannerFeature() }
    let isActive: Bool
    let complete: (PairingFeature.Action?) -> Void

    var body: some View {
        NavigationStack {
            Group {
                if isActive, store.phase == .scanning {
                    QRScannerController(store: store)
                        .ignoresSafeArea(edges: .bottom)
                } else {
                    ProgressView()
                }
            }
            .navigationTitle("Scan QR Code")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { complete(nil) }
                }
            }
        }
        .task { await store.send(.start).finish() }
        .onChange(of: isActive ? store.phase : .idle) { _, phase in
            switch phase {
            case let .finished(text): complete(.scanned(text))
            case .failed: complete(.cameraFailed)
            default: break
            }
        }
    }
}

private struct QRScannerController: UIViewControllerRepresentable {
    let store: StoreOf<PairingScannerFeature>

    func makeCoordinator() -> Coordinator { Coordinator(store: store) }

    func makeUIViewController(context: Context) -> DataScannerViewController {
        let scanner = DataScannerViewController(
            recognizedDataTypes: [.barcode(symbologies: [.qr])],
            recognizesMultipleItems: false,
            isHighlightingEnabled: true
        )
        scanner.delegate = context.coordinator
        return scanner
    }

    func updateUIViewController(_ scanner: DataScannerViewController, context: Context) {
        guard !scanner.isScanning, store.phase == .scanning else { return }
        do { try scanner.startScanning() }
        catch { Task { @MainActor in store.send(.failed) } }
    }

    static func dismantleUIViewController(_ scanner: DataScannerViewController, coordinator: Coordinator) {
        scanner.delegate = nil
        scanner.stopScanning()
    }

    @MainActor
    final class Coordinator: NSObject, DataScannerViewControllerDelegate {
        let store: StoreOf<PairingScannerFeature>
        init(store: StoreOf<PairingScannerFeature>) { self.store = store }

        func dataScanner(_ dataScanner: DataScannerViewController,
                         didAdd addedItems: [RecognizedItem], allItems: [RecognizedItem]) {
            for case let .barcode(barcode) in addedItems {
                guard let text = barcode.payloadStringValue else { continue }
                dataScanner.stopScanning()
                store.send(.detected(text))
                return
            }
        }

        func dataScanner(_ dataScanner: DataScannerViewController,
                         becameUnavailableWithError error: DataScannerViewController.ScanningUnavailable) {
            store.send(.failed)
        }
    }
}
