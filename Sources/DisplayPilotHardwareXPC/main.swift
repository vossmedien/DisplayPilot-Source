import DisplayHardwareIPC
import Foundation

private final class HardwareXPCListenerDelegate: NSObject, NSXPCListenerDelegate {
    private let worker = DisplayHardwareWorker(queues: HardwareBusQueueRegistry())

    func listener(
        _ listener: NSXPCListener,
        shouldAcceptNewConnection newConnection: NSXPCConnection
    ) -> Bool {
        newConnection.exportedInterface = NSXPCInterface(
            with: DisplayHardwareXPCProtocol.self
        )
        newConnection.exportedObject = worker
        newConnection.resume()
        return true
    }
}

private let listenerDelegate = HardwareXPCListenerDelegate()
private let listener = NSXPCListener.service()
listener.delegate = listenerDelegate
listener.resume()
RunLoop.current.run()
