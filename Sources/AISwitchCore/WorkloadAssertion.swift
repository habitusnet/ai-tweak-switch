import Foundation
import IOKit.pwr_mgt

/// Process-scoped assertion: never writes persistent pmset preferences.
public final class WorkloadAssertion {
    private var assertion: IOPMAssertionID?
    public var isActive: Bool { assertion != nil }
    public init() {}

    public func start() throws {
        guard assertion == nil else { return }
        var id: IOPMAssertionID = 0
        let result = IOPMAssertionCreateWithName(kIOPMAssertionTypePreventUserIdleSystemSleep as CFString,
                                               IOPMAssertionLevel(kIOPMAssertionLevelOn),
                                               "AI Switch: local inference in progress" as CFString, &id)
        guard result == kIOReturnSuccess else {
            throw ControlError.message("macOS could not create the workload power assertion (\(result)).")
        }
        assertion = id
    }

    public func stop() throws {
        guard let id = assertion else { return }
        guard IOPMAssertionRelease(id) == kIOReturnSuccess else {
            throw ControlError.message("Could not verify release of the workload power assertion. Quit the app to end its process-scoped assertion.")
        }
        assertion = nil
    }

    deinit { if let assertion { IOPMAssertionRelease(assertion) } }
}
