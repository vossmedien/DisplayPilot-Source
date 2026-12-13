import Darwin
import DisplayPilotPowerIPC
import Foundation

do {
    guard geteuid() == 0 else { throw PowerHelperFailure.helperUnavailable }
    let identifier = try PowerHelperIdentity.ownIdentifier()
    guard identifier.hasSuffix(PowerHelperIdentity.helperSuffix) else { throw PowerHelperFailure.signatureInvalid }
    let appIdentifier = String(identifier.dropLast(PowerHelperIdentity.helperSuffix.count))
    let coordinator = PowerLeaseCoordinator()
    let delegate = try PowerHelperListener(coordinator: coordinator, appIdentifier: appIdentifier)
    let listener = NSXPCListener(machServiceName: identifier)
    listener.setConnectionCodeSigningRequirement(try PowerHelperIdentity.requirement(identifier: appIdentifier))
    listener.delegate = delegate
    coordinator.start()
    signal(SIGTERM, SIG_IGN)
    let termination = DispatchSource.makeSignalSource(signal: SIGTERM, queue: .global(qos: .utility))
    termination.setEventHandler { coordinator.terminate { exit(EXIT_SUCCESS) } }
    termination.resume()
    listener.resume()
    withExtendedLifetime((delegate, listener, termination)) { RunLoop.current.run() }
} catch {
    // No caller-controlled data, power-state values or filesystem paths are logged.
    FileHandle.standardError.write(Data("DisplayPilot Power Helper could not start safely.\n".utf8))
    exit(EXIT_FAILURE)
}
