#if canImport(ActivityKit)
import ActivityKit
import Foundation

/// The running fast on the Lock Screen and in the Dynamic Island. Shared by the app, which starts, updates and ends it
/// with the fast, and the widget, which draws it. The timer and ring tick by themselves, so nothing is sent while it runs.
struct LeanrFastAttributes: ActivityAttributes {
    struct ContentState: Codable, Hashable {
        var start: Date
        var goalHours: Double

        var goalTime: Date { start.addingTimeInterval(goalHours * 3600) }
        /// "16:8", or "24 h" for a whole day.
        var plan: String {
            let hours = Int(goalHours.rounded())
            return hours >= 24 ? "24 h" : "\(hours):\(24 - hours)"
        }
    }
    /// The fast it's for, so a new fast gets a new one.
    var fastID: String
}
#endif
