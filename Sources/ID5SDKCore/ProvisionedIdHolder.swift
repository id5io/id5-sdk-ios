import Foundation

/// The most recently delivered id with the consent it was provisioned under. Written on the
/// provider's work queue, read from any thread.
///
/// The lock guards only the copy or the assignment. Never do I/O or call other code while
/// holding it: `ID5IdProvider.recentId5Id` relies on ``current`` returning immediately.
internal final class ProvisionedIdHolder: @unchecked Sendable {

    typealias Provisioned = (id: ID5Id, consent: Consent)

    private let lock = NSLock()
    private var provisioned: Provisioned?
    private var closed = false

    var current: Provisioned? {
        lock.withLock { provisioned }
    }

    /// No-op after ``close()``.
    func set(_ newValue: Provisioned?) {
        lock.withLock {
            guard !closed else { return }
            provisioned = newValue
        }
    }

    /// Clears the id for good, so a delivery already queued cannot bring it back.
    func close() {
        lock.withLock {
            closed = true
            provisioned = nil
        }
    }
}
