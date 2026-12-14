import SwiftUI

struct WindowActivityView: View {
    @ObservedObject var automationStore: AutomationStore
    @ObservedObject private var store = DiagnosticsEventStore.shared

    var body: some View {
        DisclosureGroup {
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Text(L10n.string("activity.privacy", "Nur lokal bis zur Sitzungssperre oder zum Beenden. Ohne Fensterinhalte und Zwischenablage."))
                        .font(.caption).foregroundStyle(.secondary)
                    Spacer()
                    Button(L10n.string("activity.clear", "Leeren")) { store.clearActivities() }
                        .disabled(store.activities.isEmpty)
                }
                if store.activities.isEmpty {
                    Text(L10n.string("activity.empty", "Noch keine Aktionen in dieser Sitzung."))
                        .foregroundStyle(.secondary)
                }
                ForEach(store.activities) { event in
                    Divider()
                    HStack(alignment: .firstTextBaseline, spacing: 12) {
                        Text(event.date, format: .dateTime.hour().minute().second())
                            .monospacedDigit().foregroundStyle(.secondary)
                        Text(summary(event.kind))
                    }
                }
            }
            .padding(12)
            .background(.thinMaterial, in: RoundedRectangle(cornerRadius: 12))
            .padding(.top, 6)
        } label: {
            Label(L10n.string("activity.title", "Letzte Aktivitäten"), systemImage: "clock.arrow.circlepath")
                .font(.subheadline.weight(.semibold))
        }
        .accessibilityIdentifier("window-activity-disclosure")
    }

    private func summary(_ kind: DiagnosticsEventStore.Activity.Kind) -> String {
        switch kind {
        case .snap(let action):
            return L10n.format("activity.snap", "Fenster am Rand eingerastet · %@", action.title)
        case .snapFailed:
            return L10n.string("activity.failed", "Ziel oder Fenstergröße nicht bestätigt. Einrasten abgebrochen.")
        case .interrupted:
            return L10n.string("activity.cancel", "Erneuter Mausklick hat das Einrasten unterbrochen.")
        case .shake:
            return L10n.string("activity.shake", "Schüttelgeste hat das Fenstermenü geöffnet.")
        case .titleClick:
            return L10n.string("activity.titleClick", "Titelleistenklick hat das Fenstermenü angefordert.")
        case .merge(let success):
            return success ? L10n.string("activity.group", "Fenster durch Ziehen gruppiert.")
                : L10n.string("activity.groupFailed", "Gruppierung beim Ziehen abgebrochen.")
        case .gaming:
            return L10n.string("activity.gaming", "Gaming-Modus aktiv · Gesten und Kurzbefehle pausiert.")
        case .fullscreen:
            return L10n.string("activity.full", "Vollbild erkannt · Gesten und Kurzbefehle pausiert.")
        case .exception:
            return L10n.string("activity.exception", "App-Ausnahme aktiv · ausgewählte Funktionen pausiert.")
        case .resumed:
            return L10n.string("activity.resume", "Pause beendet · vorherige Einstellungen aktiv.")
        case .display(let failed):
            return failed ? L10n.string("activity.displayFailed", "Monitoränderung fehlgeschlagen · Details unter Displays.")
                : L10n.string("activity.display", "Monitoranordnung bestätigt.")
        case .automation(let id, let failed, let dryRun):
            let rule = automationStore.rule(withID: id)
            let label = rule?.name ?? L10n.string("activity.rule", "Automation")
            if failed { return L10n.format("activity.ruleFailed", "%@ · fehlgeschlagen, siehe Automation.", label) }
            return dryRun ? L10n.format("activity.dry", "%@ · Testlauf ohne Änderungen.", label)
                : L10n.format("activity.success", "%@ · ausgeführt.", label)
        }
    }
}
