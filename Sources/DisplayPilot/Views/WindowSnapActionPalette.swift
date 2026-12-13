import SwiftUI

struct WindowSnapActionPalette: View {
    let isDisabled: Bool
    var visibleGroups = WindowSnapActionPopoverGroup.defaultVisibleGroups
    var showsAdvancedDisclosure = true
    let onApply: (WindowSnapAction) -> Void

    @State private var showsAdvancedActions = false

    var body: some View {
        VStack(alignment: .leading, spacing: 7) {
            ForEach(visibleGroups) { group in
                actionGroup(group)
            }

            if showsAdvancedDisclosure {
                DisclosureGroup(
                    isExpanded: $showsAdvancedActions,
                    content: {
                        actionGroup(.advanced)
                            .padding(.top, 5)
                    },
                    label: {
                        Label(
                            WindowSnapActionPopoverGroup.advanced.title,
                            systemImage: "rectangle.grid.2x2"
                        )
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(.secondary)
                    }
                )
                .disclosureGroupStyle(.automatic)
            }
        }
    }

    private func actionGroup(_ group: WindowSnapActionPopoverGroup) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            Text(group.title)
                .font(.caption2.weight(.semibold))
                .foregroundStyle(.secondary)

            LazyVGrid(
                columns: [GridItem(.adaptive(minimum: group.gridMinimumWidth), spacing: 6)],
                spacing: 6
            ) {
                ForEach(group.actions) { action in
                    Button {
                        onApply(action)
                    } label: {
                        WindowSnapActionPaletteButtonLabel(action: action)
                    }
                    .buttonStyle(.glass)
                    .disabled(isDisabled)
                    .help(action.title)
                }
            }
        }
    }
}

private struct WindowSnapActionPaletteButtonLabel: View {
    let action: WindowSnapAction

    var body: some View {
        Label {
            Text(action.title)
                .font(.system(size: 10, weight: .medium))
                .lineLimit(1)
                .minimumScaleFactor(0.65)
        } icon: {
            Image(systemName: action.symbolName)
                .font(.system(size: 12, weight: .medium))
        }
        .labelStyle(.titleAndIcon)
        .frame(maxWidth: .infinity, minHeight: 30)
    }
}
