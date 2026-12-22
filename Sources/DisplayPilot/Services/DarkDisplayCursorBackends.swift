import AppKit
import CoreGraphics
import Darwin
import Foundation

/// Optional direct-distribution background cursor path for 0% blackout overlays.
/// Symbols are resolved dynamically via `dlsym` so unsupported macOS releases
/// keep the public overlay cursor shield without crashing or leaking hides.
@MainActor
final class LiveSystemCursorVisibilityController: SystemCursorVisibilityControlling {
    private typealias ConnectionID = UInt32
    private typealias MainConnectionFn = @convention(c) () -> ConnectionID
    private typealias SetPropertyFn = @convention(c) (ConnectionID, ConnectionID, CFString, CFTypeRef) -> CGError

    private struct BackgroundCursorAPI: @unchecked Sendable {
        let connection: ConnectionID
        let setProperty: SetPropertyFn
    }

    private static let backgroundAPI: BackgroundCursorAPI? = {
        guard let handle = dlopen(nil, RTLD_NOW) else { return nil }
        defer { dlclose(handle) }
        guard let connSymbol = dlsym(handle, "CGSMainConnectionID") ?? dlsym(handle, "_CGSDefaultConnection"),
              let propSymbol = dlsym(handle, "CGSSetConnectionProperty")
        else { return nil }
        let connection = unsafeBitCast(connSymbol, to: MainConnectionFn.self)()
        guard connection != 0 else { return nil }
        return BackgroundCursorAPI(
            connection: connection,
            setProperty: unsafeBitCast(propSymbol, to: SetPropertyFn.self)
        )
    }()

    private let stateLock = NSLock()
    private nonisolated(unsafe) var isHidden = false
    private var backgroundCursorEnabled = false

    deinit {
        let shouldShow = stateLock.withLock { () -> Bool in
            let wasHidden = isHidden
            isHidden = false
            return wasHidden
        }
        if shouldShow {
            _ = CGDisplayShowCursor(kCGNullDirectDisplay)
        }
    }

    @discardableResult
    func hideCursor(for displayID: UInt32) -> Bool {
        if stateLock.withLock({ isHidden }) { return true }
        guard enableBackgroundCursorControlIfNeeded() else { return false }
        guard CGDisplayHideCursor(kCGNullDirectDisplay) == .success else { return false }
        stateLock.withLock { isHidden = true }
        return true
    }

    @discardableResult
    func showCursor(for displayID: UInt32) -> Bool {
        let wasHidden = stateLock.withLock { () -> Bool in
            let current = isHidden
            isHidden = false
            return current
        }
        guard wasHidden else { return true }
        return CGDisplayShowCursor(kCGNullDirectDisplay) == .success
    }

    private func enableBackgroundCursorControlIfNeeded() -> Bool {
        if backgroundCursorEnabled { return true }
        guard let api = Self.backgroundAPI,
              api.setProperty(api.connection, api.connection, "SetsCursorInBackground" as CFString, kCFBooleanTrue) == .success
        else { return false }
        backgroundCursorEnabled = true
        return true
    }
}

@MainActor
final class AppKitDarkDisplayCursorMonitor: DarkDisplayCursorMonitoring {
    private static let mask: NSEvent.EventTypeMask = [
        .mouseMoved, .leftMouseDragged, .rightMouseDragged, .otherMouseDragged
    ]

    private final class Resources: @unchecked Sendable {
        var globalMonitor: Any?
        var localMonitor: Any?
        var reconcileTimer: Timer?

        var hasAny: Bool { globalMonitor != nil || localMonitor != nil || reconcileTimer != nil }

        func releaseAll() {
            if let globalMonitor { NSEvent.removeMonitor(globalMonitor); self.globalMonitor = nil }
            if let localMonitor { NSEvent.removeMonitor(localMonitor); self.localMonitor = nil }
            reconcileTimer?.invalidate()
            reconcileTimer = nil
        }
    }

    private let lock = NSLock()
    private nonisolated(unsafe) var resources = Resources()

    deinit {
        let old = lock.withLock { () -> Resources in
            let current = resources
            resources = Resources()
            return current
        }
        guard old.hasAny else { return }
        if Thread.isMainThread { old.releaseAll() } else { DispatchQueue.main.async { old.releaseAll() } }
    }

    func start(onCursorMoved: @escaping @MainActor @Sendable () -> Void) {
        stop()
        let next = Resources()
        next.globalMonitor = NSEvent.addGlobalMonitorForEvents(matching: Self.mask) { _ in
            MainActor.assumeIsolated { onCursorMoved() }
        }
        next.localMonitor = NSEvent.addLocalMonitorForEvents(matching: Self.mask) { event in
            onCursorMoved()
            return event
        }
        let timer = Timer(timeInterval: 0.25, repeats: true) { _ in
            MainActor.assumeIsolated { onCursorMoved() }
        }
        RunLoop.main.add(timer, forMode: .common)
        next.reconcileTimer = timer
        lock.withLock { resources = next }
    }

    func stop() {
        let old = lock.withLock { () -> Resources in
            let current = resources
            resources = Resources()
            return current
        }
        old.releaseAll()
    }
}
