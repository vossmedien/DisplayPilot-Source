import SwiftUI

struct ImageReferenceToolbar: View {
    @ObservedObject var item: ImageReferenceItem
    @ObservedObject var coordinator: ImageReferenceCoordinator

    var body: some View {
        VStack(spacing: 8) {
            HStack(spacing: 10) {
                Image(systemName: "photo")
                    .onDrag { coordinator.dragProvider(item.id) }
                    .help(L10n.string("image.drag", "Bild in eine andere App ziehen"))
                    .accessibilityLabel(L10n.string("image.drag", "Bild in eine andere App ziehen"))
                Text(item.title).font(.caption).lineLimit(1)
                Spacer(minLength: 4)
                if let notice = item.notice { Text(notice).font(.caption2).foregroundStyle(.secondary).lineLimit(1) }
                if item.isBusy { ProgressView().controlSize(.mini) }
                icon("ellipsis", "image.actions.open", "Bildaktionen öffnen", "image-reference-actions") {
                    coordinator.openActions(item.id)
                }
                icon("doc.on.doc", "image.reference.copy", "Bild kopieren", "image-reference-copy") {
                    coordinator.copy(item.id)
                }.disabled(item.isBusy)
                icon("xmark", "common.close", "Schließen", "image-reference-close") { coordinator.close(item.id) }
            }
            HStack(spacing: 12) {
                Text(item.opacity, format: .percent.precision(.fractionLength(0)))
                    .font(.caption.monospacedDigit()).frame(width: 36, alignment: .trailing)
                Slider(value: $item.opacity, in: 0.15...1)
                    .frame(width: 72)
                    .accessibilityLabel(L10n.string("image.reference.opacity", "Deckkraft"))
                    .accessibilityIdentifier("image-reference-opacity")
                icon("minus.magnifyingglass", "image.reference.zoomOut", "Verkleinern", "image-reference-zoom-out") {
                    coordinator.zoom(item.id, factor: 0.8)
                }
                icon("plus.magnifyingglass", "image.reference.zoomIn", "Vergrößern", "image-reference-zoom-in") {
                    coordinator.zoom(item.id, factor: 1.25)
                }
                icon("cursorarrow.rays", "image.reference.clickThrough", "Durchklicken", "image-reference-click-through") {
                    item.clicksPassThrough.toggle()
                }
                .foregroundStyle(item.clicksPassThrough ? Color.accentColor : Color.primary)
                .accessibilityValue(item.clicksPassThrough ? L10n.string("common.on", "Ein") : L10n.string("common.off", "Aus"))
                icon(
                    "viewfinder",
                    coordinator.focusedID == item.id ? "image.reference.showAll" : "image.reference.focus",
                    coordinator.focusedID == item.id ? "Alle Referenzen zeigen" : "Nur diese Referenz zeigen",
                    "image-reference-focus"
                ) {
                    coordinator.focus(item.id)
                }.foregroundStyle(coordinator.focusedID == item.id ? Color.accentColor : Color.primary)
                comparisonMenu
                Spacer(minLength: 0)
            }
        }
        .buttonStyle(.borderless)
        .padding(.horizontal, 12).padding(.vertical, 10)
        .background(.regularMaterial)
        .clipShape(RoundedRectangle(cornerRadius: 12))
        .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(.primary.opacity(0.08)))
    }

    private var comparisonMenu: some View {
        HStack(spacing: 8) {
            if item.comparison != nil {
                Button(item.showsComparison ? "B" : "A") { item.showsComparison.toggle() }
                    .font(.caption.monospaced())
                    .accessibilityLabel(L10n.string("image.reference.switchComparison", "Vergleichsbild wechseln"))
                    .accessibilityValue(item.showsComparison ? "B" : "A")
                    .accessibilityIdentifier("image-reference-switch-comparison")
            }
            Menu {
                ForEach(coordinator.items.filter { $0.id != item.id }) { other in
                    Button(other.title) { coordinator.compare(item.id, with: other.id) }
                }
                if item.comparison != nil {
                    Divider()
                    Button(L10n.string("image.reference.alignLeft", "Vergleich nach links")) { item.comparisonOffset.width -= 1 }
                    Button(L10n.string("image.reference.alignRight", "Vergleich nach rechts")) { item.comparisonOffset.width += 1 }
                    Button(L10n.string("image.reference.alignUp", "Vergleich nach oben")) { item.comparisonOffset.height -= 1 }
                    Button(L10n.string("image.reference.alignDown", "Vergleich nach unten")) { item.comparisonOffset.height += 1 }
                    Button(L10n.string("image.reference.endComparison", "Vergleich beenden")) {
                        coordinator.compare(item.id, with: nil)
                    }
                }
            } label: { Image(systemName: "square.on.square") }
            .menuStyle(.borderlessButton)
            .fixedSize()
            .disabled(coordinator.items.count < 2 && item.comparison == nil)
            .help(L10n.string("image.reference.compare", "Mit einer anderen Referenz vergleichen"))
            .accessibilityLabel(L10n.string("image.reference.compare", "Mit einer anderen Referenz vergleichen"))
        }
    }

    private func icon(
        _ symbol: String, _ key: String, _ fallback: String, _ identifier: String,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) { Image(systemName: symbol).frame(width: 18, height: 18) }
            .help(L10n.string(key, fallback))
            .accessibilityLabel(L10n.string(key, fallback))
            .accessibilityIdentifier(identifier)
    }
}
