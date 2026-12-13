import DisplayHardwareIPC
import Foundation

private final class IntentionalHangWorker: NSObject, DisplayHardwareXPCProtocol {
    func perform(_ requestData: Data, withReply reply: @escaping (Data) -> Void) {
        guard let request = try? DisplayHardwareIPCCodec.decode(
            DisplayHardwareRequest.self,
            from: requestData
        ) else {
            reply(Data())
            return
        }
        if request.operation == .probeDisplay {
            return
        }
        let response = DisplayHardwareResponse(requestID: request.id, status: -1007)
        reply((try? DisplayHardwareIPCCodec.encode(response)) ?? Data())
    }

    func health(withReply reply: @escaping (Int32) -> Void) {
        reply(getpid())
    }
}

private final class IntentionalHangListenerDelegate: NSObject, NSXPCListenerDelegate {
    private let worker = IntentionalHangWorker()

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

private let listenerDelegate = IntentionalHangListenerDelegate()
private let listener = NSXPCListener.service()
listener.delegate = listenerDelegate
listener.resume()
RunLoop.current.run()
