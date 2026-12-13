import SwiftUI

struct HardwareSliderValueIndicator: View {
    let value: Double
    let isWorking: Bool

    var body: some View {
        HStack(spacing: 4) {
            Text("\(Int((min(max(value, 0), 1) * 100).rounded()))%")
                .font(.caption.monospacedDigit())
                .foregroundStyle(.secondary)

            if isWorking {
                ProgressView()
                    .controlSize(.small)
            }
        }
        .frame(width: 58, alignment: .trailing)
    }
}
