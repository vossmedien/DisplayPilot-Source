import AppKit
import SwiftUI

struct WindowInteractiveSnapHUD: View {
    @ObservedObject var session: WindowInteractiveHUDSession
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @FocusState private var hasKeyboardFocus: Bool
    @State private var isRevealed = false
    private var isExpanded: Bool { isRevealed && !session.isDismissing }

    var body: some View {
        GeometryReader { geometry in
            if let presentation = session.presentation {
                let transfers = transferActions(presentation)
                let height = WindowDragSnapOverlayLayout.radialHeight(transferCount: transfers.count)
                let scale = min(geometry.size.width / 400, geometry.size.height / height)
                VStack(spacing: 12) {
                    wheel(presentation)
                    HStack(spacing: 20) {
                        ForEach(Array(supplementaryActions(presentation).enumerated()), id: \.element.id) { index, item in
                            targetButton(item, order: index + 8).frame(width: 86, height: 86)
                        }
                    }
                    Text(presentation.isDragging
                         ? L10n.string("windows.shake.radial.hint", "Loslassen zum Anwenden · Esc zum Abbrechen")
                         : L10n.string("windows.shake.radial.keyboardHint", "Pfeiltasten · Enter zum Anwenden · Esc zum Abbrechen"))
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 6)
                        .background(.regularMaterial, in: Capsule())
                        .opacity(isExpanded ? 1 : 0)
                        .animation(revealAnimation(8), value: isExpanded)
                    if !transfers.isEmpty {
                        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: 3), spacing: 8) {
                            ForEach(Array(transfers.enumerated()), id: \.element.id) { index, item in
                                targetButton(item, isCircular: false, order: index + 11).frame(height: 52)
                            }
                        }
                        .padding(.horizontal, 16)
                    }
                }
                .padding(.top, 16)
                .frame(width: 400, height: height, alignment: .top)
                .scaleEffect(scale, anchor: .topLeading)
                .focusable()
                .focusEffectDisabled()
                .focused($hasKeyboardFocus)
                .onAppear { hasKeyboardFocus = !presentation.isDragging; isRevealed = true }
                .onDisappear { isRevealed = false }
                .onChange(of: presentation.isDragging) { _, isDragging in hasKeyboardFocus = !isDragging }
                .allowsHitTesting(!session.isDismissing)
                .onMoveCommand { direction in
                    let items = allActions(presentation).filter(\.isEnabled)
                    session.selectNextTarget(in: items.map(\.id), backwards: direction == .left || direction == .up)
                }
                .onKeyPress(.return) {
                    guard let item = allActions(presentation).first(where: {
                        $0.id == session.highlightedTargetID && $0.isEnabled
                    }) else { return .ignored }
                    item.action()
                    return .handled
                }
                .onExitCommand(perform: presentation.onClose)
            }
        }
        .coordinateSpace(name: WindowInteractiveHUDFrameKey.coordinateSpace)
        .onPreferenceChange(WindowInteractiveHUDFrameKey.self) { session.updateTargetFrames($0) }
    }

    private func wheel(_ presentation: WindowInteractiveHUDSession.Presentation) -> some View {
        ZStack {
            Circle().fill(.ultraThinMaterial)
                .overlay { Circle().fill(LinearGradient(colors: [.white.opacity(0.12), .clear, .black.opacity(0.16)],
                                                       startPoint: .topLeading, endPoint: .bottomTrailing)) }
                .overlay { Circle().strokeBorder(LinearGradient(colors: [.white.opacity(0.5), .white.opacity(0.06), .white.opacity(0.22)],
                                                               startPoint: .topLeading, endPoint: .bottomTrailing), lineWidth: 0.8) }
                .shadow(color: .black.opacity(0.28), radius: 20, y: 12)
                .scaleEffect(reduceMotion || isExpanded ? 1 : 0.9)
                .opacity(isExpanded ? 1 : 0)
                .animation(revealAnimation(0), value: isExpanded)
            ForEach(Array(spatialActions(presentation).enumerated()), id: \.element.id) { index, item in
                let angle = Double(index) * .pi / 4 - .pi / 2
                Path { path in
                    path.move(to: CGPoint(x: 184 + cos(angle) * 54, y: 184 + sin(angle) * 54))
                    path.addLine(to: CGPoint(x: 184 + cos(angle) * 94, y: 184 + sin(angle) * 94))
                }
                .stroke(session.highlightedTargetID == item.id ? Color.accentColor.opacity(0.5) : .white.opacity(0.07), lineWidth: 1)
                .opacity(isExpanded ? 1 : 0).allowsHitTesting(false)
                .animation(.easeOut(duration: 0.16), value: session.highlightedTargetID)
                .animation(revealAnimation(index), value: isExpanded)
                targetButton(item, revealFrom: CGSize(width: -cos(angle) * 36, height: -sin(angle) * 36), order: index)
                    .frame(width: 86, height: 86)
                    .position(x: 184 + cos(angle) * 134, y: 184 + sin(angle) * 134)
            }
            VStack(spacing: 5) {
                AppIconView(bundleIdentifier: presentation.target.bundleIdentifier, size: 27)
                Text(allActions(presentation).first(where: { $0.id == session.highlightedTargetID })?.title
                     ?? L10n.string("windows.shake.drop.title", "Fensterziel wählen"))
                    .font(.caption.weight(.medium))
                    .multilineTextAlignment(.center)
                    .lineLimit(2)
                    .contentTransition(.identity)
                Button(action: presentation.onClose) {
                    Image(systemName: "xmark").font(.system(size: 10, weight: .semibold))
                        .frame(width: 24, height: 22)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(L10n.string("common.close", "Schließen"))
            }
            .frame(width: 102, height: 102)
            .background(.regularMaterial, in: Circle())
            .overlay { Circle().strokeBorder(.white.opacity(0.22), lineWidth: 0.8) }
            .shadow(color: .black.opacity(0.22), radius: 8, y: 5)
            .opacity(isExpanded ? 1 : 0)
            .animation(revealAnimation(0), value: isExpanded)
        }
        .frame(width: 368, height: 368)
    }

    private func targetButton(_ item: WindowInteractiveHUDAction, isCircular: Bool = true,
                              revealFrom: CGSize = CGSize(width: 0, height: -14), order: Int = 8) -> some View {
        let highlighted = session.highlightedTargetID == item.id
        return Button(action: item.action) {
            VStack(spacing: 5) {
                Image(systemName: item.systemImage).font(.system(size: isCircular ? 20 : 15, weight: .medium))
                Text(item.title).font(.system(size: 10, weight: .medium))
                    .multilineTextAlignment(.center).lineLimit(2)
            }
            .padding(6)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .foregroundStyle(highlighted ? Color.white : Color.primary)
            .background {
                Capsule().fill(.regularMaterial)
                Capsule().fill(LinearGradient(colors: highlighted
                    ? [Color.accentColor, Color.accentColor.opacity(0.72)]
                    : [.white.opacity(0.16), .white.opacity(0.02), .black.opacity(0.12)],
                    startPoint: .topLeading, endPoint: .bottomTrailing))
                Capsule().strokeBorder(LinearGradient(colors: [.white.opacity(highlighted ? 0.9 : 0.48),
                    .white.opacity(0.06), .white.opacity(highlighted ? 0.5 : 0.16)],
                    startPoint: .topLeading, endPoint: .bottomTrailing), lineWidth: highlighted ? 1.2 : 0.8)
            }
            .scaleEffect(highlighted && !reduceMotion ? 1.07 : 1)
            .shadow(color: .black.opacity(0.18), radius: 4, y: 4)
            .shadow(color: highlighted ? Color.accentColor.opacity(0.24) : .clear, radius: 12, y: 3)
            .animation(reduceMotion ? .easeOut(duration: 0.1) : .spring(duration: 0.14, bounce: 0.12), value: highlighted)
            .scaleEffect(reduceMotion || isExpanded ? 1 : (session.isDismissing ? 0.9 : 0.65))
            .offset(reduceMotion || isExpanded ? .zero : revealFrom)
            .opacity(isExpanded ? 1 : 0)
            .animation(revealAnimation(order), value: isExpanded)
            // Animate the visual inside a fixed button and preference frame.
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .disabled(!item.isEnabled || session.isDismissing)
        .opacity(item.isEnabled ? 1 : 0.38)
        .onHover { hovering in
            guard session.presentation?.isDragging == false else { return }
            session.highlightTarget(hovering && item.isEnabled ? item.id : nil)
        }
        .background {
            GeometryReader { geometry in
                Color.clear.preference(key: WindowInteractiveHUDFrameKey.self, value: item.isEnabled
                    ? [item.id: geometry.frame(in: .named(WindowInteractiveHUDFrameKey.coordinateSpace))] : [:])
            }
        }
        .accessibilityIdentifier("window.shake.target.\(item.id)")
    }

    private func revealAnimation(_ order: Int) -> Animation {
        if reduceMotion { return .easeOut(duration: 0.1) }
        if session.isDismissing { return .easeIn(duration: 0.10) }
        return .spring(duration: 0.22, bounce: 0.12).delay(Double(min(order, 10)) * 0.006)
    }

    private func spatialActions(_ p: WindowInteractiveHUDSession.Presentation) -> [WindowInteractiveHUDAction] {
        let zones: [WindowSnapSpatialZone] = [.top, .topRight, .right, .bottomRight, .bottom, .bottomLeft, .left, .topLeft]
        return zones.map { zone in
            WindowInteractiveHUDAction(id: "snap:\(zone.action.rawValue)", title: zone.title,
                systemImage: zone.systemImage, action: { p.onSnap(zone.action) })
        }
    }

    private func supplementaryActions(_ p: WindowInteractiveHUDSession.Presentation) -> [WindowInteractiveHUDAction] {
        [.maximize, .center].map { (action: WindowSnapAction) in
            WindowInteractiveHUDAction(id: "snap:\(action.rawValue)", title: action.title,
                systemImage: action.symbolName, action: { p.onSnap(action) })
        } + [WindowInteractiveHUDAction(id: "undo", title: L10n.string("windows.undo", "Rückgängig"),
                systemImage: "arrow.uturn.backward", isEnabled: p.canUndoTarget, action: { p.onUndo?() })]
    }

    private func transferActions(_ p: WindowInteractiveHUDSession.Presentation) -> [WindowInteractiveHUDAction] {
        p.spaceItems.filter { !$0.isSelected }.map { item in
            WindowInteractiveHUDAction(id: "space:\(item.id)", title: item.title,
                systemImage: "square.stack.3d.up", action: { p.onMoveToSpace(item) })
        } + p.displayItems.filter { !$0.isSelected }.map { item in
            WindowInteractiveHUDAction(id: "display:\(item.id)", title: item.title,
                systemImage: item.isBuiltIn ? "laptopcomputer" : "display", action: { p.onMoveToDisplay(item) })
        }
    }

    private func allActions(_ p: WindowInteractiveHUDSession.Presentation) -> [WindowInteractiveHUDAction] {
        spatialActions(p) + supplementaryActions(p) + transferActions(p)
    }
}

private struct WindowInteractiveHUDAction: Identifiable {
    let id: String
    let title: String
    let systemImage: String
    var isEnabled = true
    let action: () -> Void
}

private struct WindowInteractiveHUDFrameKey: PreferenceKey {
    static let coordinateSpace = "displaypilot.window-interactive-hud"
    static let defaultValue: [String: CGRect] = [:]
    static func reduce(value: inout [String: CGRect], nextValue: () -> [String: CGRect]) {
        value.merge(nextValue(), uniquingKeysWith: { _, new in new })
    }
}
