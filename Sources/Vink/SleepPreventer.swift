import Foundation
import IOKit.pwr_mgt

/// Prevents macOS idle system sleep via IOKit power assertions while at least
/// one AI coding agent or scheduled workflow is actively running.
@MainActor
final class SleepPreventer {
    static let shared = SleepPreventer()

    private var assertionID: IOPMAssertionID = 0
    private var isHoldingAssertion = false

    private init() {}

    func update(shouldKeepAwake: Bool) {
        if shouldKeepAwake && !isHoldingAssertion {
            let reason = "Vink: AI coding agent is running" as CFString
            let result = IOPMAssertionCreateWithName(
                kIOPMAssertionTypePreventUserIdleSystemSleep as CFString,
                IOPMAssertionLevel(kIOPMAssertionLevelOn),
                reason,
                &assertionID
            )
            if result == kIOReturnSuccess {
                isHoldingAssertion = true
            }
        } else if !shouldKeepAwake && isHoldingAssertion {
            IOPMAssertionRelease(assertionID)
            assertionID = 0
            isHoldingAssertion = false
        }
    }
}
