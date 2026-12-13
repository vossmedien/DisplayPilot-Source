import AppKit
import SwiftUI

struct ClipboardShelfScopeBar: View {
    @ObservedObject var store: ClipboardShelfStore
    let editCollection: (ClipboardCollection) -> Void
    let deleteCollection: (ClipboardCollection) -> Void
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var collectionDropFrames: [String: CGRect] = [:]
    @State private var externallyTargetedCollectionID: String?
    private let dropCoordinateSpace = "clipboard.shelf.scope-drop"

    var body: some View {
        HStack(spacing: 5) {
            navigationButton(.previous, systemImage: "chevron.left")

            ScrollViewReader { proxy in
                ScrollView(.horizontal) {
                    LazyHStack(spacing: 5) {
                        ForEach(store.scopeOptions) { option in
                            ClipboardShelfScopeChip(
                                option: option,
                                isSelected: option.scope == store.scope,
                                isExternallyDropTargeted: option.collection.map {
                                    $0.id == externallyTargetedCollectionID
                                } ?? false,
                                stackRemainingCount: option.scope == .stack
                                    ? store.activeStack?.remainingCount
                                    : nil,
                                select: { store.selectScope(option.scope) },
                                assign: { payload, collectionID, copying in
                                    Task { await store.assign(payload, to: collectionID, copying: copying) }
                                },
                                reorder: { payload, targetID in
                                    Task { await store.reorderCollection(payload, before: targetID) }
                                },
                                editCollection: editCollection,
                                deleteCollection: deleteCollection,
                                moveToProtectedArea: { payload in
                                    store.moveSelectionToProtectedArea(itemIDs: payload.itemIDs)
                                },
                                moveToHistory: { payload in
                                    store.moveToHistory(recordIDs: payload.protectedRecordIDs)
                                }
                            )
                                .id(option.id)
                                .background {
                                    if let collectionID = option.collection?.id {
                                        GeometryReader { geometry in
                                            Color.clear.preference(
                                                key: ClipboardShelfCollectionFramePreferenceKey.self,
                                                value: [
                                                    collectionID: geometry.frame(
                                                        in: .named(dropCoordinateSpace)
                                                    )
                                                ]
                                            )
                                        }
                                    }
                                }
                            if option.collection?.id == store.collections.last?.id {
                                ClipboardCollectionEndDropTarget(
                                    isHorizontal: true
                                ) { payload in
                                    Task { await store.reorderCollection(payload, before: nil) }
                                }
                            }
                        }
                    }
                    .padding(.horizontal, 2)
                    .coordinateSpace(name: dropCoordinateSpace)
                    .onPreferenceChange(ClipboardShelfCollectionFramePreferenceKey.self) {
                        collectionDropFrames = $0
                    }
                    .onDrop(
                        of: [ClipboardDragPayload.contentType],
                        delegate: ClipboardShelfScopeBarDropDelegate(
                            frames: collectionDropFrames,
                            targetedCollectionID: $externallyTargetedCollectionID,
                            assign: { payload, collectionID, copying in
                                Task { await store.assign(payload, to: collectionID, copying: copying) }
                            },
                            reorder: { payload, collectionID in
                                Task { await store.reorderCollection(payload, before: collectionID) }
                            }
                        )
                    )
                }
                .scrollIndicators(.hidden)
                .onChange(of: store.scope) { _, scope in
                    if reduceMotion {
                        proxy.scrollTo(scope, anchor: .center)
                    } else {
                        withAnimation(.snappy(duration: 0.14)) {
                            proxy.scrollTo(scope, anchor: .center)
                        }
                    }
                }
            }

            navigationButton(.next, systemImage: "chevron.right")
            ClipboardShelfDeletionControls(store: store)
        }
        .padding(.horizontal, 10)
        .frame(height: ClipboardShelfMetrics.scopeBarHeight)
        .background(.black.opacity(0.08))
        .accessibilityElement(children: .contain)
        .accessibilityLabel(L10n.format(
            "clipboard.shelf.scope.current",
            "Bereiche. Aktiv: %@",
            store.selectedScopeOption.title
        ))
        .accessibilityHint(L10n.string("clipboard.shelf.scope.help", "Mit Ctrl-Tab den Bereich wechseln"))
    }

    private func navigationButton(
        _ direction: ClipboardShelfNavigationDirection,
        systemImage: String
    ) -> some View {
        Button { store.cycleScope(direction) } label: {
            Image(systemName: systemImage)
                .font(.system(size: 12.5, weight: .semibold))
                .frame(width: 28, height: 32)
        }
        .buttonStyle(.plain)
        .disabled(store.scopeOptions.count < 2)
        .help(direction == .previous
              ? L10n.string("clipboard.shelf.scope.previous", "Vorheriger Bereich (Ctrl-Umschalt-Tab)")
              : L10n.string("clipboard.shelf.scope.next", "Nächster Bereich (Ctrl-Tab)"))
        .accessibilityLabel(direction == .previous
                            ? L10n.string("clipboard.shelf.scope.previous", "Vorheriger Bereich (Ctrl-Umschalt-Tab)")
                            : L10n.string("clipboard.shelf.scope.next", "Nächster Bereich (Ctrl-Tab)"))
    }
}

private struct ClipboardShelfCollectionFramePreferenceKey: PreferenceKey {
    static let defaultValue: [String: CGRect] = [:]

    static func reduce(value: inout [String: CGRect], nextValue: () -> [String: CGRect]) {
        value.merge(nextValue(), uniquingKeysWith: { _, newer in newer })
    }
}

private struct ClipboardShelfScopeBarDropDelegate: DropDelegate {
    let frames: [String: CGRect]
    @Binding var targetedCollectionID: String?
    let assign: (ClipboardLibraryDragPayload, String, Bool) -> Void
    let reorder: (ClipboardCollectionDragPayload, String?) -> Void

    func validateDrop(info: DropInfo) -> Bool {
        info.hasItemsConforming(to: [ClipboardDragPayload.contentType]) &&
            targetCollectionID(at: info.location) != nil
    }

    func dropEntered(info: DropInfo) {
        updateTarget(at: info.location)
    }

    func dropUpdated(info: DropInfo) -> DropProposal? {
        updateTarget(at: info.location)
        return DropProposal(operation: .move)
    }

    func dropExited(info: DropInfo) {
        targetedCollectionID = nil
    }

    func performDrop(info: DropInfo) -> Bool {
        guard let collectionID = targetCollectionID(at: info.location) else {
            targetedCollectionID = nil
            return false
        }
        targetedCollectionID = nil
        DisplayPilotLog.clipboard.notice(
            "Clipboard shelf scope-bar fallback drop received providers=\(info.itemProviders(for: [ClipboardDragPayload.contentType]).count, privacy: .public)"
        )
        let copying = NSEvent.modifierFlags.contains(.option)
        return ClipboardDragPayload.loadFirst(
            from: info.itemProviders(for: [ClipboardDragPayload.contentType])
        ) { payload in
            if let entryPayload = payload?.entryPayload, !entryPayload.isEmpty {
                assign(entryPayload, collectionID, copying)
            } else if let collectionPayload = payload?.collectionPayload {
                reorder(collectionPayload, collectionID)
            }
        }
    }

    private func updateTarget(at location: CGPoint) {
        targetedCollectionID = targetCollectionID(at: location)
    }

    private func targetCollectionID(at location: CGPoint) -> String? {
        let combinedBounds = frames.values.reduce(nil as CGRect?) { partial, frame in
            partial.map { $0.union(frame) } ?? frame
        }
        guard let combinedBounds,
              combinedBounds.insetBy(dx: -7, dy: -8).contains(location)
        else {
            return nil
        }
        return frames.min {
            abs($0.value.midX - location.x) < abs($1.value.midX - location.x)
        }?.key
    }
}
