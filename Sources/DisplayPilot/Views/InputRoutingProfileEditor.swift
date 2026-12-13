import SwiftUI

struct InputRoutingProfileEditor: View {
    let profile: InputRoutingProfile
    @ObservedObject var inputSwitchStore: InputSwitchStore
    @ObservedObject var displayNameStore: DisplayNameStore
    let connectedDevices: [DisplayInputDevice]
    let routePlan: InputRoutePlan

    var body: some View {
        VStack(alignment: .leading, spacing: 7) {
            titleEditor
            deviceKindPicker
            switchAllButton
            profileActions
            profileSummary
            InputRoutePlanBadge(plan: routePlan)
        }
        .padding(8)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 9, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 9, style: .continuous)
                .stroke(.primary.opacity(0.10), lineWidth: 1)
        }
    }

    private var titleEditor: some View {
        HStack(spacing: 6) {
            Image(systemName: profile.symbolName)
                .font(.system(size: 13, weight: .semibold))
                .frame(width: 16)

            TextField(
                L10n.string("input.profile.name.placeholder", "Profilname"),
                text: Binding(
                    get: { inputSwitchStore.profileTitle(for: profile) },
                    set: { inputSwitchStore.setProfileName($0, for: profile) }
                )
            )
            .textFieldStyle(.roundedBorder)
        }
    }

    private var deviceKindPicker: some View {
        Picker(
            L10n.string("input.profile.kind", "Geräteart"),
            selection: Binding(
                get: { (inputSwitchStore.routingProfile(withID: profile.id) ?? profile).deviceKind },
                set: { inputSwitchStore.setProfileDeviceKind($0, for: profile) }
            )
        ) {
            ForEach(WorkspaceProfileDeviceKind.allCases) { kind in
                Text(kind.title).tag(kind)
            }
        }
        .labelsHidden()
        .pickerStyle(.menu)
    }

    private var switchAllButton: some View {
        Button {
            inputSwitchStore.switchAll(to: profile, devices: connectedDevices)
        } label: {
            if inputSwitchStore.workingSourceID == inputSwitchStore.workingID(for: profile) {
                ProgressView()
                    .controlSize(.small)
                    .frame(maxWidth: .infinity)
            } else {
                Label(
                    L10n.string("input.profile.switchAllToDevice", "Alle Monitore auf dieses Gerät"),
                    systemImage: "display.2"
                )
                .lineLimit(1)
                .minimumScaleFactor(0.62)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .buttonStyle(.glass)
        .disabled(inputSwitchStore.isWorking || connectedDevices.isEmpty || routePlan.state == .unavailable)
        .help(L10n.format(
            "input.profile.switchTo",
            "Alle Monitore auf %@ schalten",
            inputSwitchStore.profileTitle(for: profile)
        ))
    }

    private var profileActions: some View {
        HStack(spacing: 6) {
            Button {
                inputSwitchStore.rememberCurrentInputs(for: profile, devices: connectedDevices)
            } label: {
                Label(L10n.string("input.profile.rememberMapping.short", "Übernehmen"), systemImage: "checkmark.circle")
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .buttonStyle(.glass)
            .disabled(inputSwitchStore.isWorking || inputSwitchStore.isReadingInputs || connectedDevices.isEmpty)
            .help(L10n.format(
                "input.profile.rememberForProfile",
                "Aktuelle Inputs für %@ übernehmen",
                inputSwitchStore.profileTitle(for: profile)
            ))

            if !profile.isProtected {
                Button {
                    inputSwitchStore.removeRoutingProfile(profile)
                } label: {
                    Image(systemName: "trash")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.glass)
                .disabled(inputSwitchStore.isWorking)
                .help(L10n.string("input.profile.remove", "Profil entfernen"))
            }
        }
    }

    private var profileSummary: some View {
        Text(inputSwitchStore.profileSummary(
            profile,
            devices: connectedDevices,
            displayName: displayNameStore.displayName(for:)
        ))
        .font(.caption2)
        .foregroundStyle(.secondary)
        .lineLimit(2)
    }
}
