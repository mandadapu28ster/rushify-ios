import Foundation
import BackgroundTasks

/// Keeps a user who opens the app about once a month signed in: the system wakes the app now and then, and when the last
/// refresh is more than a week old the refresh token is rotated (rolling 30-day window). Transient failures never sign anyone out.
enum BackgroundRefresh {
    static let identifier = "com.rushify.mobile.refresh"

    /// Must run before the app finishes launching.
    static func register() {
        BGTaskScheduler.shared.register(forTaskWithIdentifier: identifier, using: nil) { task in
            guard let task = task as? BGAppRefreshTask else { task.setTaskCompleted(success: false); return }
            handle(task)
        }
    }

    /// Asks the system for the next run, or does nothing when there is nothing to refresh.
    static func schedule(session: SessionManager, now: Date = Date()) {
        let s = session.current
        guard let when = AuthPolicy.nextBackgroundRun(hasRefreshToken: s.hasRefreshToken, lastRefreshAt: s.lastRefreshAt, now: now) else { return }
        let req = BGAppRefreshTaskRequest(identifier: identifier)
        req.earliestBeginDate = when
        try? BGTaskScheduler.shared.submit(req)        // not allowed in some states (e.g. simulator): the next foreground/background tries again
    }

    private static func handle(_ task: BGAppRefreshTask) {
        let container = AppContainer.shared
        schedule(session: container.session)                        // always plan the next run first
        let work = Task {
            let s = container.session.current
            if AuthPolicy.backgroundRefreshDue(hasRefreshToken: s.hasRefreshToken, lastRefreshAt: s.lastRefreshAt, now: Date()) {
                _ = await container.refresher.refresh()
            }
            schedule(session: container.session)
            task.setTaskCompleted(success: true)
        }
        task.expirationHandler = { work.cancel(); task.setTaskCompleted(success: false) }
    }
}
