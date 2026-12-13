import SwiftUI

struct InputRoutingMatrixCell: View {
    let profile: InputRoutingProfile
    let device: DisplayInputDevice
    @ObservedObject var inputSwitchStore: InputSwitchStore

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Picker(
                device.display.name,
                selection: Binding(
                    get: { inputSwitchStore.sourceID(for: profile, device: device) },
                    set: { inputSwitchStore.setSourceID($0, for: profile, device: device) }
                )
            ) {
                ForEach(device.sources) { source in
                    Text(source.title).tag(source.id)
                }
            }
            .labelsHidden()
            .pickerStyle(.menu)

            readbackLabel
        }
        .padding(6)
        .background(cellBackground, in: RoundedRectangle(cornerRadius: 7, style: .continuous))
    }

    private var readbackLabel: some View {
        HStack(spacing: 4) {
            Image(systemName: readbackSymbol)
                .font(.system(size: 9, weight: .semibold))
            Text(readbackTitle)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
        }
        .font(.caption2)
        .foregroundStyle(readbackColor)
        .help(readbackHelp)
    }

    private var mappedSourceID: String {
        inputSwitchStore.sourceID(for: profile, device: device)
    }

    private var currentSource: DisplayInputSource? {
        guard let currentSourceID = inputSwitchStore.currentSourceIDByDeviceID[device.id] else {
            return nil
        }

        return device.source(withID: currentSourceID)
    }

    private var isCurrentMapping: Bool {
        inputSwitchStore.currentSourceIDByDeviceID[device.id] == mappedSourceID
    }

    private var readbackTitle: String {
        guard let currentSource else {
            return L10n.string("input.current.unknown", "nicht gelesen")
        }

        return isCurrentMapping
            ? L10n.string("input.current.matches", "aktuell")
            : currentSource.title
    }

    private var readbackSymbol: String {
        guard currentSource != nil else {
            return "questionmark.circle"
        }

        return isCurrentMapping ? "checkmark.circle.fill" : "arrow.left.arrow.right"
    }

    private var readbackColor: Color {
        guard currentSource != nil else {
            return .secondary
        }

        return isCurrentMapping ? .green : .orange
    }

    private var readbackHelp: String {
        guard let currentSource else {
            return L10n.string("input.current.unknown.help", "Noch kein aktueller Input gelesen.")
        }

        if isCurrentMapping {
            return L10n.string("input.current.matches.help", "Der Monitor steht aktuell auf diesem gespeicherten Input.")
        }

        return L10n.format(
            "input.current.differs.help",
            "Aktuell steht der Monitor auf %@.",
            currentSource.title
        )
    }

    private var cellBackground: some ShapeStyle {
        if isCurrentMapping {
            AnyShapeStyle(.green.opacity(0.10))
        } else if currentSource != nil {
            AnyShapeStyle(.orange.opacity(0.10))
        } else {
            AnyShapeStyle(.thinMaterial)
        }
    }
}
