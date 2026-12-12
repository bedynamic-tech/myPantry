import SwiftUI

/// A circular capacity gauge like the system one, with a thicker ring that's easier to see.
struct ThickRingGaugeStyle: GaugeStyle {
    var lineWidth: CGFloat = 4.5
    var tint: Color

    func makeBody(configuration: Configuration) -> some View {
        ZStack {
            // An empty ring gets a stronger track so it still reads clearly in its color.
            Circle()
                .stroke(tint.opacity(configuration.value == 0 ? 0.6 : 0.25), lineWidth: lineWidth)
            Circle()
                .trim(from: 0, to: configuration.value)
                .stroke(tint, style: StrokeStyle(lineWidth: lineWidth, lineCap: .round))
                .rotationEffect(.degrees(-90))
        }
        .padding(lineWidth / 2)
    }
}
