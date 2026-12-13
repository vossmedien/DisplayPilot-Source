import SwiftUI
struct PasteHistoryMigrationSection: View {
    @ObservedObject var store: PasteHistoryMigrationStore
    var hasStoredConnection: Bool
    var serverURL: String
    var bearerToken: String
    var onConnectionStored: () async -> Void

    @State private var preset = PasteHistoryRangePreset.sevenDays
    @State private var customStartDate = Calendar.current.date(byAdding: .day, value: -7, to: Date()) ?? Date()
    @State private var endDate = Date()
    @State private var maximumItemCount = 250
    @State private var confirmsImport = false

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Divider()
            Label(
                L10n.string("migration.paste.history.title", "Zeitlich begrenzter Verlauf"),
                systemImage: "clock.arrow.trianglehead.counterclockwise.rotate.90"
            )
            .font(.subheadline.weight(.semibold))
            Text(L10n.string(
                "migration.paste.history.detail",
                "Wähle, bis zu welchem Zeitpunkt und wie weit zurück DisplayPilot den Paste-Verlauf prüfen soll. Inhalte erscheinen nicht in der Vorschau."
            ))
            .font(.caption)
            .foregroundStyle(.secondary)

            Picker(L10n.string("migration.paste.history.range", "Zeitraum"), selection: $preset) {
                ForEach(PasteHistoryRangePreset.allCases) { value in
                    Text(value.title).tag(value)
                }
            }
            .pickerStyle(.segmented)

            HStack(spacing: 12) {
                if preset == .custom {
                    DatePicker(
                        L10n.string("migration.paste.history.from", "Von"),
                        selection: $customStartDate,
                        in: ...endDate,
                        displayedComponents: [.date, .hourAndMinute]
                    )
                }
                DatePicker(
                    L10n.string("migration.paste.history.until", "Bis"),
                    selection: $endDate,
                    in: ...Date(),
                    displayedComponents: [.date, .hourAndMinute]
                )
                Picker(L10n.string("migration.paste.history.limit", "Maximum"), selection: $maximumItemCount) {
                    ForEach(PasteHistoryImportRequest.allowedMaximumItemCounts, id: \.self) { count in
                        Text(count.formatted()).tag(count)
                    }
                }
                .frame(maxWidth: 150)
            }

            HStack(spacing: 8) {
                Button {
                    Task {
                        let connected = await store.discover(
                            startDate: effectiveStartDate,
                            endDate: endDate,
                            maximumItemCount: maximumItemCount,
                            serverURL: serverURL,
                            bearerToken: bearerToken
                        )
                        if connected { await onConnectionStored() }
                    }
                } label: {
                    Label(L10n.string("migration.paste.history.preview", "Verlauf prüfen"), systemImage: "checklist")
                }
                .disabled(store.isWorking || !hasUsableConnection || effectiveStartDate >= endDate)
                if !hasUsableConnection {
                    Text(L10n.string(
                        "migration.paste.history.connectionRequired",
                        "Trage zuerst oben die lokale Paste-Verbindung ein."
                    ))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                }
            }
            preview
            feedback
        }
        .onChange(of: preset) { _, _ in store.invalidatePreview() }
        .onChange(of: customStartDate) { _, _ in store.invalidatePreview() }
        .onChange(of: endDate) { _, _ in store.invalidatePreview() }
        .onChange(of: maximumItemCount) { _, _ in store.invalidatePreview() }
        .onChange(of: hasStoredConnection) { _, connected in
            if !connected { store.invalidatePreview() }
        }
        .confirmationDialog(
            L10n.string("migration.paste.history.confirm.title", "Geprüften Verlauf importieren?"),
            isPresented: $confirmsImport,
            titleVisibility: .visible
        ) {
            Button(L10n.string("migration.paste.history.import", "Verlauf importieren")) {
                Task { await store.importPreview() }
            }
            Button(L10n.string("common.cancel", "Abbrechen"), role: .cancel) {}
        } message: {
            Text(L10n.string(
                "migration.paste.history.confirm.detail",
                "DisplayPilot übernimmt nur die geprüften Einträge, verschlüsselt sie lokal und wendet Passwort-, Größen-, Aufbewahrungs- und App-Ausschlussregeln an."
            ))
        }
    }

    @ViewBuilder
    private var preview: some View {
        if let preview = store.preview {
            VStack(alignment: .leading, spacing: 7) {
                HStack {
                    Label(
                        L10n.plural("migration.paste.history.preview.count", count: preview.entries.count,
                                    zero: "Keine importierbaren Einträge", one: "Ein importierbarer Eintrag",
                                    other: "%d importierbare Einträge"),
                        systemImage: "doc.on.clipboard"
                    )
                    .font(.caption.weight(.semibold))
                    Spacer()
                    Button {
                        confirmsImport = true
                    } label: {
                        Label(L10n.string("migration.paste.history.import", "Verlauf importieren"), systemImage: "square.and.arrow.down")
                    }
                    .buttonStyle(.borderedProminent)
                    .disabled(preview.entries.isEmpty || store.isWorking)
                }
                previewLine(
                    title: L10n.string("migration.paste.history.types", "Typen"),
                    value: preview.representationKinds.map(kindTitle).sorted().joined(separator: ", ")
                )
                previewLine(
                    title: L10n.string("migration.paste.history.sources", "Quellen"),
                    value: sourceSummary(preview.sourceApplicationNames)
                )
                if preview.malformedCount + preview.outOfRangeCount + preview.protectedCount > 0 {
                    Text(L10n.format(
                        "migration.paste.history.preview.skipped",
                        "%d unvollständige oder außerhalb liegende Einträge werden ausgelassen.",
                        preview.malformedCount + preview.outOfRangeCount + preview.protectedCount
                    ))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                }
                if preview.isTruncated {
                    Label(
                        L10n.string("migration.paste.history.preview.truncated", "Das gewählte Maximum wurde erreicht. Grenze den Zeitraum für weitere Einträge ein."),
                        systemImage: "exclamationmark.triangle"
                    )
                    .font(.caption)
                    .foregroundStyle(.orange)
                }
            }
            .padding(9)
            .background(.quaternary, in: RoundedRectangle(cornerRadius: 6, style: .continuous))
        }
    }

    @ViewBuilder
    private var feedback: some View {
        if store.isWorking { ProgressView().controlSize(.small) }
        if let message = store.message {
            Label(message, systemImage: "checkmark.circle.fill").font(.caption).foregroundStyle(.green)
        }
        if let error = store.errorMessage {
            Label(error, systemImage: "exclamationmark.triangle.fill").font(.caption).foregroundStyle(.orange)
        }
    }

    private var effectiveStartDate: Date {
        preset.startDate(relativeTo: endDate, custom: customStartDate)
    }

    private var hasUsableConnection: Bool {
        hasStoredConnection || (
            !serverURL.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty &&
            !bearerToken.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        )
    }

    private func previewLine(title: String, value: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Text(title).foregroundStyle(.secondary).frame(width: 64, alignment: .leading)
            Text(value.isEmpty ? L10n.string("migration.paste.history.unknown", "Unbekannt") : value)
        }
        .font(.caption)
    }

    private func sourceSummary(_ names: [String]) -> String {
        let visible = names.prefix(5).joined(separator: ", ")
        guard names.count > 5 else { return visible }
        let hiddenCount = names.count - 5
        let suffix = L10n.plural("migration.paste.history.sources.more", count: hiddenCount,
                                 zero: "", one: "und eine weitere", other: "und %d weitere")
        return "\(visible) \(suffix)"
    }

    private func kindTitle(_ kind: ClipboardRepresentationKind) -> String {
        switch kind {
        case .plainText, .custom: L10n.string("clipboard.kind.text", "Text")
        case .richText, .html: L10n.string("clipboard.kind.richText", "Formatierter Text")
        case .url: L10n.string("clipboard.kind.link", "Link")
        case .image: L10n.string("clipboard.kind.image", "Bild")
        case .color: L10n.string("clipboard.kind.color", "Farbe")
        case .fileURLs: L10n.string("clipboard.kind.files", "Dateien")
        case .pdf: L10n.string("clipboard.kind.pdf", "PDF")
        }
    }
}

private enum PasteHistoryRangePreset: String, CaseIterable, Identifiable {
    case oneDay, sevenDays, thirtyDays, custom

    var id: String { rawValue }
    var title: String {
        switch self {
        case .oneDay: L10n.string("migration.paste.history.preset.day", "24 Std.")
        case .sevenDays: L10n.string("migration.paste.history.preset.week", "7 Tage")
        case .thirtyDays: L10n.string("migration.paste.history.preset.month", "30 Tage")
        case .custom: L10n.string("migration.paste.history.preset.custom", "Eigener")
        }
    }

    func startDate(relativeTo endDate: Date, custom: Date) -> Date {
        let days: Int
        switch self {
        case .oneDay: days = -1
        case .sevenDays: days = -7
        case .thirtyDays: days = -30
        case .custom: return custom
        }
        return Calendar.current.date(byAdding: .day, value: days, to: endDate) ?? custom
    }
}
