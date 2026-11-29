import Foundation
import WatchKit

/// Keeps the app (and its Bluetooth link) running with the wrist down by
/// holding an extended runtime session. watchOS caps one session at an hour.
final class SessionKeeper: NSObject, ObservableObject, WKExtendedRuntimeSessionDelegate {
    @Published var running = false
    @Published var note = ""

    var onWillExpire: (() -> Void)?
    /// The hour ran out. A new session can start right away if the app is on screen.
    var onExpired: (() -> Void)?

    private var session: WKExtendedRuntimeSession?
    /// When `start` was last called on a session that has not answered yet.
    /// A second session asked for in that gap would replace the first one and
    /// be refused by watchOS, leaving the app with no session it knows about.
    private var startingAt: Date?

    func start() {
        if let since = startingAt, Date().timeIntervalSince(since) < 10 {
            return
        }
        if let current = session, current.state == .running || current.state == .scheduled {
            return
        }
        let fresh = WKExtendedRuntimeSession()
        fresh.delegate = self
        session = fresh
        startingAt = Date()
        fresh.start()
    }

    func stop() {
        session?.invalidate()
    }

    func extendedRuntimeSessionDidStart(_ extendedRuntimeSession: WKExtendedRuntimeSession) {
        DispatchQueue.main.async {
            guard self.session === extendedRuntimeSession else { return }
            self.startingAt = nil
            self.running = true
            self.note = ""
        }
    }

    func extendedRuntimeSessionWillExpire(_ extendedRuntimeSession: WKExtendedRuntimeSession) {
        DispatchQueue.main.async {
            self.onWillExpire?()
        }
    }

    func extendedRuntimeSession(_ extendedRuntimeSession: WKExtendedRuntimeSession,
                                didInvalidateWith reason: WKExtendedRuntimeSessionInvalidationReason,
                                error: Error?) {
        DispatchQueue.main.async {
            // An older session ending says nothing about the one held now.
            guard self.session === extendedRuntimeSession else { return }
            self.session = nil
            self.startingAt = nil
            self.running = false
            switch reason {
            case .expired:
                self.note = "The hour is up. Open the app to carry on."
            case .sessionInProgress:
                self.note = "Background session refused: another one is running."
            case .resignedFrontmost:
                self.note = "Background session ended: another app came to the front."
            case .suppressedBySystem:
                self.note = "Background session stopped by watchOS (Low Power Mode?)."
            case .error:
                self.note = "Background session failed: " + (error?.localizedDescription ?? "no reason given")
            default:
                self.note = error?.localizedDescription ?? ""
            }
            if reason == .expired {
                self.onExpired?()
            }
        }
    }
}
