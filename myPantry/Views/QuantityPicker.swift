import SwiftUI

/// One-tap quantity selection: Full, 3/4, 1/2, 1/4, Empty.
struct QuantityPicker: View {
    @Binding var selection: QuantityLevel

    var body: some View {
        Picker("Quantity", selection: $selection) {
            ForEach(QuantityLevel.allCases) { level in
                Text(level.label).tag(level)
            }
        }
        .pickerStyle(.segmented)
    }
}
