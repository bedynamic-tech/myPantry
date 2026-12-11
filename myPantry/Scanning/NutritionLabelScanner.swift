import SwiftUI
import UIKit
import Vision
import VisionKit

/// Apple's document camera, which finds the label's edges and flattens the photo.
struct DocumentCameraView: UIViewControllerRepresentable {
    var onScan: ([UIImage]) -> Void
    @Environment(\.dismiss) private var dismiss

    static var isSupported: Bool { VNDocumentCameraViewController.isSupported }

    func makeUIViewController(context: Context) -> VNDocumentCameraViewController {
        let controller = VNDocumentCameraViewController()
        controller.delegate = context.coordinator
        return controller
    }

    func updateUIViewController(_ controller: VNDocumentCameraViewController, context: Context) {}

    func makeCoordinator() -> Coordinator { Coordinator(parent: self) }

    final class Coordinator: NSObject, VNDocumentCameraViewControllerDelegate {
        let parent: DocumentCameraView
        init(parent: DocumentCameraView) { self.parent = parent }

        func documentCameraViewController(_ controller: VNDocumentCameraViewController, didFinishWith scan: VNDocumentCameraScan) {
            let images = (0..<scan.pageCount).map { scan.imageOfPage(at: $0) }
            parent.onScan(images)
            parent.dismiss()
        }

        func documentCameraViewControllerDidCancel(_ controller: VNDocumentCameraViewController) {
            parent.dismiss()
        }

        func documentCameraViewController(_ controller: VNDocumentCameraViewController, didFailWithError error: Error) {
            parent.dismiss()
        }
    }
}

/// Reads the text in label photos with Vision, top to bottom.
enum LabelTextReader {
    static func text(in images: [UIImage]) async -> String {
        var lines: [String] = []
        for image in images {
            guard let cgImage = image.cgImage else { continue }
            var request = RecognizeTextRequest()
            request.recognitionLevel = .accurate
            request.usesLanguageCorrection = false
            guard let observations = try? await request.perform(on: cgImage) else { continue }
            // Vision's origin is bottom-left, so higher y means nearer the top of the label.
            let sorted = observations.sorted { $0.boundingBox.origin.y > $1.boundingBox.origin.y }
            lines += sorted.compactMap { $0.topCandidates(1).first?.string }
        }
        return lines.joined(separator: "\n")
    }
}

/// Review and correct nutrition values before saving them to the item.
struct NutritionFactsEditor: View {
    @State var facts: NutritionFacts
    var onSave: (NutritionFacts) -> Void
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("Serving Size", text: Binding(
                        get: { facts.servingSize ?? "" },
                        set: { facts.servingSize = $0.isEmpty ? nil : $0 }
                    ))
                    numberField("Servings Per Container", unit: "", value: $facts.servingsPerContainer)
                } header: {
                    Text("Serving")
                } footer: {
                    Text("Check the numbers against the label. Text recognition can misread small print.")
                }
                Section("Per Serving") {
                    ForEach(NutritionFacts.fields, id: \.label) { field in
                        numberField(field.label, unit: field.unit, value: $facts[dynamicMember: field.keyPath])
                    }
                }
            }
            .navigationTitle("Nutrition Facts")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        onSave(facts)
                        dismiss()
                    }
                }
            }
        }
    }

    private func numberField(_ label: String, unit: String, value: Binding<Double?>) -> some View {
        LabeledContent(label) {
            HStack(spacing: 4) {
                TextField("None", value: value, format: .number)
                    .keyboardType(.decimalPad)
                    .multilineTextAlignment(.trailing)
                if !unit.isEmpty {
                    Text(unit).foregroundStyle(.secondary)
                }
            }
        }
    }
}
