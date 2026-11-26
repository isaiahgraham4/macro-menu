import Foundation

/// When to ask for an App Store rating: right after a moment worth being proud of has finished on screen, once someone
/// has used the app for a while. Apple shows the request at most three times a year and may skip it; these rules keep
/// Leanrrr well inside that, so the ask lands on good days rather than the first one.
enum ReviewPrompt {
    static let lastAskedKey = "leanr.review.lastAsked"
    static let lastVersionKey = "leanr.review.lastVersion"
    /// The App Store page's "Write a Review" sheet, for the row in Settings.
    static let writeReviewURL = URL(string: "https://apps.apple.com/app/id6818394965?action=write-review")!
    static let fewestLoggedDays = 5
    static let daysBetween = 120

    /// A moment that says things are going well. Small or consolation moments don't count.
    static func isProud(_ moment: Moment) -> Bool {
        switch moment {
        case .allTargets, .weighIn, .goalReached, .restaurants, .menuItems, .regular: true
        case .streak(let days): days >= 7
        case .meals(let count): count >= 25
        case .week(_, let onTarget, _): onTarget >= 3
        case .targets, .streakSaved, .steps, .year: false
        }
    }

    static func shouldAsk(after moment: Moment, loggedDays: Int, lastAsked: Date?, lastVersion: String?, version: String,
                          now: Date = Date(), calendar: Calendar = .current) -> Bool {
        guard isProud(moment), loggedDays >= fewestLoggedDays, lastVersion != version else { return false }
        guard let lastAsked else { return true }
        let days = calendar.dateComponents([.day], from: lastAsked, to: now).day ?? 0
        return days >= daysBetween
    }
}

extension AppData {
    /// Days with at least one thing logged.
    var loggedDays: Int { logs.values.filter { !$0.isEmpty }.count }
}
