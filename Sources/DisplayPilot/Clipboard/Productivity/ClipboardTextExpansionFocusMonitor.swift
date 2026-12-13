import ApplicationServices
import Foundation

@MainActor
final class ClipboardTextExpansionFocusMonitor {
    private let onFocusedElementChanged: @MainActor @Sendable () -> Void
    private var observer: AXObserver?
    private var applicationElement: AXUIElement?
    private var runLoopSource: CFRunLoopSource?
    private(set) var processIdentifier: Int32?

    init(onFocusedElementChanged: @escaping @MainActor @Sendable () -> Void) {
        self.onFocusedElementChanged = onFocusedElementChanged
    }

    func start(processIdentifier: Int32) {
        guard self.processIdentifier != processIdentifier else { return }
        stop()
        var createdObserver: AXObserver?
        guard AXObserverCreate(processIdentifier, Self.callback, &createdObserver) == .success,
              let createdObserver
        else { return }

        let application = AXUIElementCreateApplication(processIdentifier)
        let refcon = Unmanaged.passUnretained(self).toOpaque()
        let notifications = [
            kAXFocusedUIElementChangedNotification as String,
            kAXFocusedWindowChangedNotification as String
        ]
        var registeredCount = 0
        for notification in notifications {
            if AXObserverAddNotification(createdObserver, application, notification as CFString, refcon) == .success {
                registeredCount += 1
            }
        }
        guard registeredCount > 0 else { return }

        let source = AXObserverGetRunLoopSource(createdObserver)
        observer = createdObserver
        applicationElement = application
        runLoopSource = source
        self.processIdentifier = processIdentifier
        CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes)
    }

    func stop() {
        if let observer, let applicationElement {
            AXObserverRemoveNotification(
                observer,
                applicationElement,
                kAXFocusedUIElementChangedNotification as CFString
            )
            AXObserverRemoveNotification(
                observer,
                applicationElement,
                kAXFocusedWindowChangedNotification as CFString
            )
        }
        if let runLoopSource {
            CFRunLoopRemoveSource(CFRunLoopGetMain(), runLoopSource, .commonModes)
        }
        observer = nil
        applicationElement = nil
        runLoopSource = nil
        processIdentifier = nil
    }

    private static let callback: AXObserverCallback = { _, _, _, refcon in
        guard let refcon else { return }
        let monitor = Unmanaged<ClipboardTextExpansionFocusMonitor>
            .fromOpaque(refcon)
            .takeUnretainedValue()
        Task { @MainActor [onFocusedElementChanged = monitor.onFocusedElementChanged] in
            onFocusedElementChanged()
        }
    }
}
