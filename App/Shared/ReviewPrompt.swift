import Foundation

/// Asks for an App Store rating after the user has had a few clean runs,
/// at most once per app version. The system decides whether it is shown.
enum ReviewPrompt {
    static let cleanRunsKey = "cleanRunCount"
    private static let askedVersionKey = "reviewAskedVersion"
    private static let threshold = 3

    static func recordCleanRun() {
        let defaults = UserDefaults.standard
        defaults.set(defaults.integer(forKey: cleanRunsKey) + 1, forKey: cleanRunsKey)
    }

    static func shouldAsk(afterCleanRuns runs: Int) -> Bool {
        runs >= threshold && UserDefaults.standard.string(forKey: askedVersionKey) != currentVersion
    }

    static func markAsked() {
        UserDefaults.standard.set(currentVersion, forKey: askedVersionKey)
    }

    private static var currentVersion: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? ""
    }
}
