import Foundation
import Observation
import StoreKit
import UserNotifications

/// Whether this Apple Account has Leanr Premium, from StoreKit 2.
/// Only transactions Apple has signed count, and the answer is worked out on the device. Leanr never sees payment details.
@MainActor @Observable
final class Purchases {
    static let shared = Purchases()

    /// Read by the screens through `Premium.isUnlocked`; being observable, they redraw when it changes.
    private(set) var isUnlocked: Bool
    private(set) var entitlement: PremiumAccess.Entitlement?
    /// The gym colour packs this Apple Account owns (see `PartnerPacks`), read through `Premium.owns(pack:)`.
    private(set) var packs: Set<String>
    /// True once StoreKit has answered at least once this launch.
    private(set) var checked = false
    /// Called when Premium turns on or off, so widgets and reminders can follow.
    var onChange: (() -> Void)?

    private var listener: Task<Void, Never>?

    private init() {
        let remembered = PremiumAccess.load()
        entitlement = remembered
        isUnlocked = PremiumAccess.isRemembered(remembered, now: Date())
        packs = PartnerPacks.load()
    }

    /// Starts listening for purchases, renewals and refunds, including ones made outside the app. Safe to call again.
    func start() {
        guard listener == nil else { return }
        listener = Task { [weak self] in
            for await update in Transaction.updates {
                if case .verified(let transaction) = update { await transaction.finish() }
                await self?.refresh()
            }
        }
        Task { await refresh() }
    }

    /// Asks StoreKit what this Apple Account is entitled to now.
    func refresh() async {
        var active: [PremiumAccess.Entitlement] = []
        var owned: Set<String> = []
        for await result in Transaction.currentEntitlements {
            guard case .verified(let transaction) = result else { continue }
            // A gym pack: bought on its own, or Even Leanrrr bought with the gym's offer code.
            let codeOffer = transaction.offer?.type == .code ? transaction.offer?.id : nil
            if let pack = PartnerPacks.pack(productID: transaction.productID, codeOffer: codeOffer, revoked: transaction.revocationDate != nil) {
                owned.insert(pack)
            }
            guard PremiumAccess.isActive(productID: transaction.productID, expires: transaction.expirationDate,
                                         revoked: transaction.revocationDate != nil, now: Date()) else { continue }
            let trial = transaction.offer?.type == .introductory && transaction.offer?.paymentMode == .freeTrial
            active.append(.init(productID: transaction.productID, expires: transaction.expirationDate, renews: nil, trial: trial))
        }
        var best = PremiumAccess.best(active)
        if var found = best { found.renews = await willRenew(found.productID); best = found }
        apply(best, packs: owned)
    }

    /// Asks Apple to sync purchases, for "Restore purchases" after a new phone or a reinstall.
    func restore() async throws {
        try await StoreKit.AppStore.sync()
        await refresh()
        await RevenueCatLink.sync()
    }

    private func willRenew(_ productID: String) async -> Bool? {
        guard let product = try? await Product.products(for: [productID]).first,
              let statuses = try? await product.subscription?.status else { return nil }
        for status in statuses {
            if case .verified(let info) = status.renewalInfo { return info.willAutoRenew }
        }
        return nil
    }

    private func apply(_ best: PremiumAccess.Entitlement?, packs owned: Set<String>) {
        checked = true
        let wasUnlocked = isUnlocked
        let hadPacks = packs
        entitlement = best
        isUnlocked = best != nil
        packs = owned
        PremiumAccess.save(best)
        PartnerPacks.save(owned)
        // Every answer from StoreKit rebooks (or clears) the trial reminder, so cancelling, converting early or
        // starting a trial anywhere in the app keeps it right.
        Task { await TrialReminderBooking.sync(best) }
        if wasUnlocked != isUnlocked || hadPacks != owned { onChange?() }
    }
}

/// Books the day 5 trial reminder (see `TrialReminder`) as a local notification. Never asks for permission itself:
/// the paywall asks when the trial starts, so a refresh in the background can't put up a prompt out of nowhere.
enum TrialReminderBooking {
    static func sync(_ entitlement: PremiumAccess.Entitlement?, now: Date = Date()) async {
        let center = UNUserNotificationCenter.current()
        center.removePendingNotificationRequests(withIdentifiers: [TrialReminder.id])
        guard let fire = TrialReminder.fireDate(for: entitlement, now: now), let entitlement, let ends = entitlement.expires,
              ![.denied, .notDetermined].contains(await center.notificationSettings().authorizationStatus) else { return }
        await book(at: fire, ends: ends, price: await price(entitlement.productID))
    }

    /// "A$35.00/year", or nil when the App Store doesn't answer.
    static func price(_ productID: String) async -> String? {
        guard let product = try? await Product.products(for: [productID]).first else { return nil }
        guard let period = product.subscription?.subscriptionPeriod else { return product.displayPrice }
        let weekly = period.unit == .week || (period.unit == .day && period.value == 7)
        let unit: String = switch period.unit {
        case _ where weekly: String(localized: "week")
        case .year: String(localized: "year")
        case .month: String(localized: "month")
        default: String(localized: "day")
        }
        return "\(product.displayPrice)/\(unit)"
    }

    static func book(at fire: Date, ends: Date, price: String?) async {
        let content = UNMutableNotificationContent()
        content.title = TrialReminder.title
        content.body = TrialReminder.body(price: price, ends: ends)
        content.sound = .default
        let parts = Calendar.current.dateComponents([.year, .month, .day, .hour, .minute, .second], from: fire)
        try? await UNUserNotificationCenter.current().add(UNNotificationRequest(
            identifier: TrialReminder.id, content: content,
            trigger: UNCalendarNotificationTrigger(dateMatching: parts, repeats: false)))
    }
}
