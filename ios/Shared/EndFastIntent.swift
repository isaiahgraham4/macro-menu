import AppIntents
import Foundation
#if LEANR_WIDGET
import WidgetKit
#endif

/// The End fast button on the fasting Live Activity. The system runs it in Leanrrr, which ends the fast and with it the
/// Live Activity, so the Lock Screen clears at once. Should it run in the widget instead, the tap is queued like the
/// Fasting widget's button and Leanrrr ends the fast, from the time of the tap, next time it runs.
struct EndFastIntent: LiveActivityIntent {
    static let title: LocalizedStringResource = "End Fast"
    static let description = IntentDescription("Ends the fast you're on.")
    static let isDiscoverable = false
    /// Unlock first, like the Fasting widget's End fast button (`LogAgainIntent`): it changes your fasting history.
    static let authenticationPolicy: IntentAuthenticationPolicy = .requiresAuthentication

    init() {}

    func perform() async throws -> some IntentResult {
        #if LEANR_WIDGET
        QuickLogQueue.add(WidgetCalories.fastEndOption, at: Date())
        for kind in QuickLogQueue.showQueued(WidgetCalories.fastEndOption, at: Date()) { WidgetCenter.shared.reloadTimelines(ofKind: kind) }
        #else
        await AppServices.endFastFromActivity()
        #endif
        return .result()
    }
}
