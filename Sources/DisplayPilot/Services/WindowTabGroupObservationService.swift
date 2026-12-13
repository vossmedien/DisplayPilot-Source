import AppKit
import ApplicationServices
import Foundation

struct WindowTabGroupObservedWindow: @unchecked Sendable, Equatable {
    let element: AXUIElement

    static func == (lhs: Self, rhs: Self) -> Bool {
        CFEqual(lhs.element, rhs.element)
    }
}

enum WindowTabGroupObservationEvent: Equatable, Sendable {
    case focusChanged
    case geometryChanged(
        processIdentifier: pid_t,
        windowID: CGWindowID?,
        observedWindow: WindowTabGroupObservedWindow,
        accessibilityFrame: CGRect?
    )
    case inventoryChanged
}

@MainActor
protocol WindowTabGroupObserving: AnyObject {
    var onEvent: (@MainActor (WindowTabGroupObservationEvent) -> Void)? { get set }
    func reconcile(processIdentifiers: Set<pid_t>)
    func stop()
}

@MainActor
final class WindowTabGroupObservationService: WindowTabGroupObserving {
    struct Entry {
        let observer: AXObserver
        let application: AXUIElement
        let runLoopSource: CFRunLoopSource
    }

    var onEvent: (@MainActor (WindowTabGroupObservationEvent) -> Void)?
    private var entries: [pid_t: Entry] = [:]

    func reconcile(processIdentifiers: Set<pid_t>) {
        for pid in Set(entries.keys).subtracting(processIdentifiers) {
            remove(pid: pid)
        }
        for pid in processIdentifiers.subtracting(Set(entries.keys)) {
            add(pid: pid)
        }
        for pid in processIdentifiers.intersection(Set(entries.keys)) {
            subscribeToWindows(pid: pid)
        }
    }

    func stop() {
        for pid in Array(entries.keys) { remove(pid: pid) }
    }

    private func add(pid: pid_t) {
        var observer: AXObserver?
        let result = AXObserverCreate(pid, Self.callback, &observer)
        guard result == .success, let observer else { return }
        let application = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(application, WindowTargetResolver.interactionMessagingTimeout)
        let source = AXObserverGetRunLoopSource(observer)
        CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes)
        entries[pid] = Entry(observer: observer, application: application, runLoopSource: source)
        subscribe(
            observer,
            element: application,
            notifications: [kAXFocusedWindowChangedNotification, kAXWindowCreatedNotification]
        )
        subscribeToWindows(pid: pid)
    }

    private func subscribeToWindows(pid: pid_t) {
        guard let entry = entries[pid] else { return }
        let windows = WindowTargetResolver.copyWindows(from: entry.application)
        for window in windows where WindowTabGroupWindowEligibility.includes(window) {
            subscribe(
                entry.observer,
                element: window,
                notifications: [
                    kAXMovedNotification,
                    kAXResizedNotification,
                    kAXUIElementDestroyedNotification,
                    kAXWindowMiniaturizedNotification,
                    kAXWindowDeminiaturizedNotification
                ]
            )
        }
    }

    private func subscribe(
        _ observer: AXObserver,
        element: AXUIElement,
        notifications: [String]
    ) {
        let reference = Unmanaged.passUnretained(self).toOpaque()
        for notification in notifications {
            let result = AXObserverAddNotification(
                observer,
                element,
                notification as CFString,
                reference
            )
            guard result == .success || result == .notificationAlreadyRegistered else { continue }
        }
    }

    private func remove(pid: pid_t) {
        guard let entry = entries.removeValue(forKey: pid) else { return }
        CFRunLoopRemoveSource(CFRunLoopGetMain(), entry.runLoopSource, .commonModes)
    }

    private func receive(
        notification: String,
        processIdentifier: pid_t,
        windowID: CGWindowID?,
        observedWindow: WindowTabGroupObservedWindow,
        accessibilityFrame: CGRect?
    ) {
        let event: WindowTabGroupObservationEvent
        switch notification {
        case kAXMovedNotification, kAXResizedNotification:
            event = .geometryChanged(
                processIdentifier: processIdentifier,
                windowID: windowID,
                observedWindow: observedWindow,
                accessibilityFrame: accessibilityFrame
            )
        case kAXFocusedWindowChangedNotification:
            event = .focusChanged
        default:
            event = .inventoryChanged
        }
        onEvent?(event)
    }

    private nonisolated static let callback: AXObserverCallback = { _, element, notification, reference in
        guard let reference else { return }
        let service = Unmanaged<WindowTabGroupObservationService>
            .fromOpaque(reference)
            .takeUnretainedValue()
        let value = notification as String
        let observedWindow = WindowTabGroupObservedWindow(element: element)
        var processIdentifier = pid_t.zero
        _ = AXUIElementGetPid(element, &processIdentifier)
        let observedProcessIdentifier = processIdentifier
        let observedWindowID = AXWindowIdentifierResolver.elementWindowID(for: element)
        let observedAccessibilityFrame: CGRect? = if value == kAXMovedNotification ||
            value == kAXResizedNotification {
            AXWindowHelpers.frame(of: element)
        } else {
            nil
        }
        DispatchQueue.main.async { [weak service] in
            service?.receive(
                notification: value,
                processIdentifier: observedProcessIdentifier,
                windowID: observedWindowID,
                observedWindow: observedWindow,
                accessibilityFrame: observedAccessibilityFrame
            )
        }
    }
}
