import SwiftUI

struct AdaptiveDisplaySettingsCard: View {
    @ObservedObject var store: AdaptiveDisplayStore
    let displays: [DimmableDisplay]
    @State private var isExpanded = false

    var body: some View {
        DisclosureGroup(isExpanded: $isExpanded) {
            VStack(alignment: .leading, spacing: 14) {
                primaryControls
                if store.settings.isEnabled {
                    behaviorControls
                    calibrationControls
                    scheduleControls
                    AdaptiveDisplayContextProfilesView(store: store)
                    status
                }
            }
            .padding(.top, 10)
        } label: {
            HStack {
                Label(L10n.string("adaptive.title", "Adaptive Display Intelligence"), systemImage: "sun.max.trianglebadge.exclamationmark")
                    .font(.subheadline.weight(.semibold))
                Spacer()
                if store.isApplying { ProgressView().controlSize(.small) }
            }
        }
        .padding(12)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .accessibilityElement(children: .contain)
        .accessibilityLabel(L10n.string("adaptive.accessibility", "Adaptive Helligkeit und Display-Synchronisierung"))
    }

    private var primaryControls: some View {
        VStack(alignment: .leading, spacing: 8) {
            Toggle(L10n.string("adaptive.enabled", "Adaptive Displays aktivieren"), isOn: binding(\.isEnabled))
                .toggleStyle(.switch)
            Text(L10n.string(
                "adaptive.privacy",
                "Läuft vollständig lokal. Keine Helligkeits-, App- oder Sensordaten verlassen den Mac."
            ))
            .font(.caption).foregroundStyle(.secondary)
            HStack {
                Button(store.settings.isPaused
                       ? L10n.string("adaptive.resume", "Fortsetzen")
                       : L10n.string("adaptive.pause", "Pausieren")) {
                    store.setPaused(!store.settings.isPaused)
                }
                .buttonStyle(.glass)
                Button(L10n.string("adaptive.override.hour", "60 Minuten manuell")) {
                    store.setTemporaryOverride(minutes: 60)
                }
                .buttonStyle(.glass)
                if store.settings.manualOverrideUntil != nil {
                    Button(L10n.string("adaptive.override.end", "Überschreiben beenden")) {
                        store.setTemporaryOverride(minutes: nil)
                    }
                    .buttonStyle(.borderless)
                }
                Spacer()
                Button(L10n.string("adaptive.applyNow", "Jetzt anwenden")) {
                    store.applyNow(reason: .synchronizedBrightness)
                }
                .buttonStyle(.borderedProminent)
                .disabled(store.isApplying || store.settings.isPaused)
            }
        }
    }

    private var behaviorControls: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(L10n.string("adaptive.behavior", "Verhalten")).font(.subheadline.weight(.semibold))
            Toggle(L10n.string("adaptive.sync", "Externe Monitore folgen dem internen Display"), isOn: binding(\.syncsExternalDisplays))
            Toggle(L10n.string("adaptive.ambient", "Umgebungslicht verwenden, wenn öffentlich verfügbar"), isOn: binding(\.usesAmbientLight))
            Toggle(L10n.string("adaptive.schedules", "Zeit- und Wochenpläne verwenden"), isOn: binding(\.usesSchedules))
            LabeledContent(L10n.string("adaptive.hysteresis", "Hysterese")) {
                Slider(value: binding(\.hysteresis), in: 0.005...0.1)
                    .frame(width: 180)
                Text("\(Int((store.settings.hysteresis * 100).rounded())) %")
                    .monospacedDigit().frame(width: 38, alignment: .trailing)
            }
            LabeledContent(L10n.string("adaptive.transition", "Sanfter Übergang")) {
                Slider(value: binding(\.transitionDuration), in: 0...5)
                    .frame(width: 180)
                Text(L10n.format("adaptive.seconds", "%.1f s", store.settings.transitionDuration))
                    .monospacedDigit().frame(width: 48, alignment: .trailing)
            }
        }
    }

    private var calibrationControls: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(L10n.string("adaptive.calibration", "Kalibrierung pro Monitor")).font(.subheadline.weight(.semibold))
            let externalDisplays = displays.filter { !$0.isBuiltIn }
            if externalDisplays.isEmpty {
                Text(L10n.string("adaptive.calibration.noExternal", "Externen Monitor verbinden, um Grenzen und Lernkurve zu kalibrieren."))
                    .font(.caption).foregroundStyle(.secondary)
            }
            ForEach(externalDisplays) { display in
                let key = DisplayHardwareStore.displayKey(for: display)
                VStack(alignment: .leading, spacing: 6) {
                    Text(display.name).font(.caption.weight(.semibold))
                    HStack {
                        Text(L10n.string("adaptive.minimum", "Minimum"))
                        Slider(value: calibrationBinding(key, \.minimumBrightness), in: 0...0.8)
                        Text(L10n.string("adaptive.maximum", "Maximum"))
                        Slider(value: calibrationBinding(key, \.maximumBrightness), in: 0.2...1)
                    }
                    HStack {
                        Text(L10n.string("adaptive.gain", "Verstärkung"))
                        Slider(value: calibrationBinding(key, \.gain), in: 0.5...1.5)
                        Text(L10n.format(
                            "adaptive.learnedCorrection",
                            "Gelernt: %+.0f%%",
                            calibration(key).learnedCorrection * 100
                        ))
                        .font(.caption).foregroundStyle(.secondary)
                    }
                }
                .padding(8)
                .background(.thinMaterial, in: RoundedRectangle(cornerRadius: 8))
            }
        }
    }

    private var scheduleControls: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(L10n.string("adaptive.schedule.title", "Zeitplan")).font(.subheadline.weight(.semibold))
            Toggle(L10n.string("adaptive.solar", "Lokale Sonnenzeiten verwenden"), isOn: binding(\.usesSolarAnchors))
            if store.settings.usesSolarAnchors {
                HStack {
                    minuteStepper("adaptive.sunrise", "Sonnenaufgang", keyPath: \.sunriseMinute)
                    minuteStepper("adaptive.sunset", "Sonnenuntergang", keyPath: \.sunsetMinute)
                }
                HStack {
                    Text(L10n.string("adaptive.solar.day", "Tag"))
                    Slider(value: binding(\.solarDayBrightness), in: 0...1)
                    Text(L10n.string("adaptive.solar.night", "Nacht"))
                    Slider(value: binding(\.solarNightBrightness), in: 0...1)
                }
                Text(L10n.string("adaptive.solar.hint", "Zeiten werden lokal angegeben; DisplayPilot fordert dafür weder Standort noch Netzwerk an."))
                    .font(.caption).foregroundStyle(.secondary)
            }
            ForEach(store.settings.schedules) { schedule in
                AdaptiveDisplayScheduleRow(schedule: schedule, onChange: updateSchedule, onDelete: deleteSchedule)
            }
            Button { addSchedule() } label: {
                Label(L10n.string("adaptive.schedule.add", "Zeitfenster hinzufügen"), systemImage: "plus")
            }
            .buttonStyle(.glass)
        }
    }

    @ViewBuilder private var status: some View {
        switch store.ambientAvailability {
        case .available(let reading):
            StatusMessageView(message: "\(reading.source): \(Int(reading.lux.rounded())) lx", style: .info, showsCopyButton: false)
        case .unavailable(let reason) where store.settings.usesAmbientLight:
            StatusMessageView(message: reason, style: .warning, showsCopyButton: false)
        default: EmptyView()
        }
        ForEach(store.decisions) { decision in
            Text("\(decision.displayName): \(Int((decision.targetBrightness * 100).rounded())) % · \(decision.sourceDescription)")
                .font(.caption).accessibilityLabel("\(decision.displayName), \(decision.sourceDescription)")
        }
        if let message = store.lastMessage { StatusMessageView(message: message, style: .info, showsCopyButton: false) }
        if let error = store.lastError { StatusMessageView(message: error, style: .error) }
    }

    private func binding<Value>(_ keyPath: WritableKeyPath<AdaptiveDisplaySettings, Value>) -> Binding<Value> {
        Binding(get: { store.settings[keyPath: keyPath] }, set: { value in store.updateSettings { $0[keyPath: keyPath] = value } })
    }

    private func calibration(_ key: String) -> AdaptiveDisplayCalibration {
        store.settings.calibrationsByDisplayKey[key] ?? AdaptiveDisplayCalibration(displayKey: key)
    }

    private func calibrationBinding(_ key: String, _ keyPath: WritableKeyPath<AdaptiveDisplayCalibration, Double>) -> Binding<Double> {
        Binding(get: { calibration(key)[keyPath: keyPath] }, set: { value in
            store.updateSettings { settings in
                var next = settings.calibrationsByDisplayKey[key] ?? AdaptiveDisplayCalibration(displayKey: key)
                next[keyPath: keyPath] = value
                settings.calibrationsByDisplayKey[key] = next.normalized()
            }
        })
    }

    private func minuteStepper(_ key: String, _ fallback: String, keyPath: WritableKeyPath<AdaptiveDisplaySettings, Int>) -> some View {
        Stepper(value: binding(keyPath), in: 0...1_439, step: 15) {
            Text("\(L10n.string(key, fallback)): \(minuteText(store.settings[keyPath: keyPath]))")
        }
    }

    private func minuteText(_ minute: Int) -> String { String(format: "%02d:%02d", minute / 60, minute % 60) }
    private func addSchedule() { store.updateSettings { $0.schedules.append(AdaptiveDisplaySchedule(name: "Arbeit")) } }
    private func updateSchedule(_ schedule: AdaptiveDisplaySchedule) { store.updateSettings { value in
        guard let index = value.schedules.firstIndex(where: { $0.id == schedule.id }) else { return }
        value.schedules[index] = schedule
    } }
    private func deleteSchedule(_ id: String) { store.updateSettings { $0.schedules.removeAll { $0.id == id } } }

}

private struct AdaptiveDisplayScheduleRow: View {
    var schedule: AdaptiveDisplaySchedule
    let onChange: (AdaptiveDisplaySchedule) -> Void
    let onDelete: (String) -> Void

    var body: some View {
        HStack {
            Toggle("", isOn: value(\.isEnabled)).labelsHidden()
            TextField(L10n.string("adaptive.schedule.name", "Name"), text: value(\.name)).frame(width: 110)
            Stepper("\(L10n.string("adaptive.schedule.start", "Start")) \(time(schedule.startMinute))", value: value(\.startMinute), in: 0...1_439, step: 15)
            Stepper("\(L10n.string("adaptive.schedule.end", "Ende")) \(time(schedule.endMinute))", value: value(\.endMinute), in: 0...1_439, step: 15)
            Slider(value: value(\.targetBrightness), in: 0...1).frame(width: 100)
            Text("\(Int((schedule.targetBrightness * 100).rounded())) %").monospacedDigit()
            Button(role: .destructive) { onDelete(schedule.id) } label: { Image(systemName: "trash") }.buttonStyle(.borderless)
        }
    }

    private func value<Value>(_ keyPath: WritableKeyPath<AdaptiveDisplaySchedule, Value>) -> Binding<Value> {
        Binding(get: { schedule[keyPath: keyPath] }, set: { next in var copy = schedule; copy[keyPath: keyPath] = next; onChange(copy) })
    }
    private func time(_ minute: Int) -> String { String(format: "%02d:%02d", minute / 60, minute % 60) }
}
