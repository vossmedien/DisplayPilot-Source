import SwiftUI

struct InputRoutePlanBadge: View {
    let plan: InputRoutePlan

    var body: some View {
        HStack(spacing: 5) {
            Image(systemName: symbolName)
                .font(.system(size: 9, weight: .bold))

            Text(plan.summary)
                .lineLimit(2)
                .minimumScaleFactor(0.72)
        }
        .font(.caption2)
        .foregroundStyle(color)
        .padding(.horizontal, 7)
        .padding(.vertical, 4)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(color.opacity(0.10), in: RoundedRectangle(cornerRadius: 7, style: .continuous))
        .help(help)
    }

    private var symbolName: String {
        switch plan.state {
        case .ready:
            "checkmark.circle.fill"
        case .incomplete:
            "exclamationmark.triangle.fill"
        case .unavailable:
            "questionmark.circle"
        }
    }

    private var color: Color {
        switch plan.state {
        case .ready:
            .green
        case .incomplete:
            .orange
        case .unavailable:
            .secondary
        }
    }

    private var help: String {
        guard !plan.steps.isEmpty else {
            return plan.summary
        }

        return plan.steps
            .map { "\($0.displayName): \($0.detail)" }
            .joined(separator: "\n")
    }
}
