import Foundation
import UIKit
import ID5SDKCore

/// Example `RefreshGate` for integrators using UIKit / SwiftUI: emits
/// `onRefreshAllowed` when any UIScene enters the foreground, `onRefreshBlocked`
/// when all scenes enter the background. The SDK uses these signals to schedule
/// or suspend its `scheduledAuto` refresh — refreshes never fire while the app
/// is backgrounded.
///
/// Symmetric to Android's `ProcessLifecycleRefreshGate`. Lives in the sample app
/// rather than the SDK so the integrator owns lifecycle observation.
public final class ScenePhaseRefreshGate: RefreshGate, @unchecked Sendable {

    private let lock = NSLock()
    private weak var listener: (any RefreshGateListener)?
    private var observers: [NSObjectProtocol] = []

    public init() {}

    public func register(_ listener: any RefreshGateListener) {
        lock.lock()
        self.listener = listener
        lock.unlock()

        let center = NotificationCenter.default
        let foregroundObserver = center.addObserver(
            forName: UIScene.willEnterForegroundNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            self?.notifyAllowed()
        }
        let backgroundObserver = center.addObserver(
            forName: UIScene.didEnterBackgroundNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            self?.notifyBlocked()
        }

        lock.lock()
        observers = [foregroundObserver, backgroundObserver]
        lock.unlock()

        // Emit the initial state based on the current application activation level.
        if currentlyForeground() {
            listener.onRefreshAllowed()
        } else {
            listener.onRefreshBlocked()
        }
    }

    public func release() {
        lock.lock()
        let captured = observers
        observers.removeAll()
        listener = nil
        lock.unlock()
        for observer in captured {
            NotificationCenter.default.removeObserver(observer)
        }
    }

    private func notifyAllowed() {
        lock.lock(); let listener = self.listener; lock.unlock()
        listener?.onRefreshAllowed()
    }

    private func notifyBlocked() {
        lock.lock(); let listener = self.listener; lock.unlock()
        listener?.onRefreshBlocked()
    }

    private func currentlyForeground() -> Bool {
        // UIApplication.shared.applicationState is unreliable at startup; check connected
        // scenes' activation state instead. If any scene is active or foreground-inactive,
        // treat the app as foreground.
        let scenes = UIApplication.shared.connectedScenes
        return scenes.contains { $0.activationState == .foregroundActive || $0.activationState == .foregroundInactive }
    }
}
