import SwiftUI

struct WindowSnapQuickActionBar: View {
    let isDisabled: Bool
    let onApply: (WindowSnapAction) -> Void

    private let actions: [WindowSnapAction] = [
        .leftHalf,
        .rightHalf,
        .topHalf,
        .bottomHalf,
        .center,
        .maximize
    ]

    var body: some View {
        HStack(spacing: 6) {
            ForEach(actions) { action in
                Button {
                    onApply(action)
                } label: {
                    Image(systemName: action.symbolName)
                        .font(.system(size: 13, weight: .medium))
                        .frame(maxWidth: .infinity, minHeight: 28)
                }
                .buttonStyle(.glass)
                .disabled(isDisabled)
                .help(action.title)
            }
        }
    }
}
