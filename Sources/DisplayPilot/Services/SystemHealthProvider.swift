import Foundation

@MainActor
protocol SystemHealthProviding: AnyObject {
    func start(
        demand: SystemHealthDemand,
        onUpdate: @escaping @MainActor (SystemHealthSnapshot) -> Void
    )
    func stop()
}

/// Kept separate from the production provider contract so synthetic values can
/// only be surfaced by an explicitly constructed internal UI-QA provider.
@MainActor
protocol SystemHealthQAInjecting: AnyObject {
    var canInjectQABatteryCrossing: Bool { get }

    @discardableResult
    func injectQABatteryCrossing() -> Bool
}
