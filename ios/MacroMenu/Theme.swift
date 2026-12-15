import SwiftUI
import UIKit

enum AppAppearance: String, CaseIterable, Identifiable {
    case system, light, dark

    static let storageKey = "appearance"
    var id: Self { self }
    var name: String {
        switch self {
        case .system: String(localized: "System", comment: "Appearance setting: follow the device")
        case .light: String(localized: "Light", comment: "Appearance setting")
        case .dark: String(localized: "Dark", comment: "Appearance setting")
        }
    }
    var colorScheme: ColorScheme? {
        switch self {
        case .system: nil
        case .light: .light
        case .dark: .dark
        }
    }
}

enum AppIconTheme: String, CaseIterable, Identifiable {
    /// The icon that follows the person's own appearance: white in light mode, black in dark mode.
    /// The raw value stays "black" so a choice saved by an earlier version still matches.
    case standard = "black"
    case anytime, berry, cream, crimson, forest, latte, midnight, ocean, plum, revved, sage, sanctuary, slate, sunshine, terracotta, warm

    static let storageKey = "appIcon"
    var id: Self { self }
    var name: String { self == .standard ? "Default" : rawValue.capitalized }
    /// The name shown in Settings; `name` builds asset names and stays English.
    var displayName: String {
        switch self {
        case .standard: String(localized: "Default", comment: "App icon name")
        case .anytime: "Anytime"
        case .revved: "Revved"
        case .sanctuary: "Sanctuary"
        case .sunshine: "Sunshine"
        case .berry: String(localized: "Berry", comment: "App icon name")
        case .cream: String(localized: "Cream", comment: "App icon name")
        case .crimson: String(localized: "Crimson", comment: "App icon name")
        case .forest: String(localized: "Forest", comment: "App icon name")
        case .latte: String(localized: "Latte", comment: "App icon name")
        case .midnight: String(localized: "Midnight", comment: "App icon name")
        case .ocean: String(localized: "Ocean", comment: "App icon name")
        case .plum: String(localized: "Plum", comment: "App icon name")
        case .sage: String(localized: "Sage", comment: "App icon name")
        case .slate: String(localized: "Slate", comment: "App icon name")
        case .terracotta: String(localized: "Terracotta", comment: "App icon name")
        case .warm: String(localized: "Warm", comment: "App icon name")
        }
    }
    var previewAsset: String { "IconPreview\(name)" }
    var alternateName: String? { self == .standard ? nil : "AppIcon\(name)" }
}

/// A matching set: app icon, app colour, the three macro colours and a paper tint, applied together from Settings.
/// Built only from `AppAccent` presets, so widgets and the watch show a pack without knowing about it.
/// Classic is the default look and stays free; the rest need Even Leanrrr.
struct ColourPack: Identifiable, Equatable {
    let id: String
    let name: String
    let detail: String
    let icon: AppIconTheme
    let accent: AppAccent
    let protein: AppAccent
    let carbs: AppAccent
    let fat: AppAccent
    let paper: PaperTint

    var isFree: Bool { id == "classic" }

    static let all: [ColourPack] = [
        ColourPack(id: "classic", name: String(localized: "Classic", comment: "Colour pack name"), detail: String(localized: "Emerald with blue, orange and red", comment: "Colour pack description"), icon: .standard, accent: .green, protein: .blue, carbs: .orange, fat: .red, paper: .cream),
        ColourPack(id: "warm", name: String(localized: "Warm", comment: "Colour pack name"), detail: String(localized: "Terracotta, ember and toast", comment: "Colour pack description"), icon: .warm, accent: .orange, protein: .red, carbs: .orange, fat: .brown, paper: .peach),
        ColourPack(id: "crimson", name: String(localized: "Crimson", comment: "Colour pack name"), detail: String(localized: "Deep red with pink and plum", comment: "Colour pack description"), icon: .crimson, accent: .red, protein: .pink, carbs: .orange, fat: .purple, paper: .blush),
        ColourPack(id: "berry", name: String(localized: "Berry", comment: "Colour pack name"), detail: String(localized: "Plum, raspberry and blackcurrant", comment: "Colour pack description"), icon: .berry, accent: .purple, protein: .indigo, carbs: .pink, fat: .purple, paper: .lilac),
        ColourPack(id: "forest", name: String(localized: "Forest", comment: "Colour pack name"), detail: String(localized: "Pine, bark and autumn leaves", comment: "Colour pack description"), icon: .forest, accent: .green, protein: .teal, carbs: .brown, fat: .orange, paper: .moss),
        ColourPack(id: "ocean", name: String(localized: "Ocean", comment: "Colour pack name"), detail: String(localized: "Deep blue, sea glass and dusk", comment: "Colour pack description"), icon: .ocean, accent: .blue, protein: .blue, carbs: .teal, fat: .purple, paper: .mist),
        ColourPack(id: "sage", name: String(localized: "Sage", comment: "Colour pack name"), detail: String(localized: "Soft mint, clay and stone", comment: "Colour pack description"), icon: .sage, accent: .mint, protein: .indigo, carbs: .brown, fat: .graphite, paper: .sage),
        ColourPack(id: "latte", name: String(localized: "Latte", comment: "Colour pack name"), detail: String(localized: "Coffee, caramel and steel", comment: "Colour pack description"), icon: .latte, accent: .brown, protein: .brown, carbs: .orange, fat: .graphite, paper: .oat),
        ColourPack(id: "slate", name: String(localized: "Slate", comment: "Colour pack name"), detail: String(localized: "Quiet grey with the classic macro colours", comment: "Colour pack description"), icon: .slate, accent: .graphite, protein: .blue, carbs: .orange, fat: .red, paper: .fog),
        ColourPack(id: "sunshine", name: "Sunshine", detail: String(localized: "Black, white and bright orange", comment: "Colour pack description"), icon: .sunshine, accent: .sunshine, protein: .sunshine, carbs: .graphite, fat: .brown, paper: .chalk),
        ColourPack(id: "revved", name: "Revved", detail: String(localized: "Red, charcoal and cream", comment: "Colour pack description"), icon: .revved, accent: .revved, protein: .revved, carbs: .graphite, fat: .orange, paper: .linen),
        ColourPack(id: "anytime", name: "Anytime", detail: String(localized: "Purple, charcoal and white", comment: "Colour pack description"), icon: .anytime, accent: .anytime, protein: .anytime, carbs: .graphite, fat: .teal, paper: .frost),
        ColourPack(id: "sanctuary", name: "Sanctuary", detail: String(localized: "Lake blues, pink and cream", comment: "Colour pack description"), icon: .sanctuary, accent: .sanctuary, protein: .lakes, carbs: .bloom, fat: .green, paper: .shore),
    ]

    /// The pack whose settings all match what's stored, or nil when the person has mixed their own.
    /// `paper` is nil when no tint has ever been chosen (packs applied before tints existed still count as that pack).
    static func matching(accent: String, protein: String, carbs: String, fat: String, icon: String, paper: String?) -> ColourPack? {
        all.first {
            $0.accent.rawValue == accent && $0.protein.rawValue == protein && $0.carbs.rawValue == carbs
                && $0.fat.rawValue == fat && $0.icon.rawValue == icon && (paper == nil || $0.paper.rawValue == paper)
        }
    }
}

/// The page colour behind every screen: the order-pad cream, or a faint wash of a pack's colour.
/// Flat colours only (no gradients), each checked so every preset and custom colour still reads at 4.5:1 on it.
/// Oat is the darkest light tint, so `ThemeColour.lightBackground` uses it as the reference.
enum PaperTint: String, CaseIterable, Identifiable {
    case cream, peach, blush, lilac, moss, mist, sage, oat, fog, chalk, linen, frost, shore

    static let storageKey = "paperTint"
    var id: Self { self }
    var name: String {
        switch self {
        case .cream: String(localized: "Cream", comment: "Background tint name")
        case .peach: String(localized: "Peach", comment: "Background tint name")
        case .blush: String(localized: "Blush", comment: "Background tint name")
        case .lilac: String(localized: "Lilac", comment: "Background tint name")
        case .moss: String(localized: "Moss", comment: "Background tint name")
        case .mist: String(localized: "Mist", comment: "Background tint name")
        case .sage: String(localized: "Sage", comment: "Background tint name")
        case .oat: String(localized: "Oat", comment: "Background tint name")
        case .fog: String(localized: "Fog", comment: "Background tint name")
        case .chalk: String(localized: "Chalk", comment: "Background tint name")
        case .linen: String(localized: "Linen", comment: "Background tint name")
        case .frost: String(localized: "Frost", comment: "Background tint name")
        case .shore: String(localized: "Shore", comment: "Background tint name")
        }
    }

    private var hex: (light: UInt32, dark: UInt32) {
        switch self {
        case .cream: (0xF6F2EA, 0x121714)
        case .peach: (0xF8EDE2, 0x1A1410)
        case .blush: (0xF8ECEC, 0x1B1113)
        case .lilac: (0xF4ECF3, 0x181119)
        case .moss: (0xEDF1E8, 0x0F1610)
        case .mist: (0xE9F1F3, 0x0D151A)
        case .sage: (0xEEF1EA, 0x121612)
        case .oat: (0xF3ECE2, 0x17130F)
        case .fog: (0xEDEFF1, 0x121418)
        case .chalk: (0xF5F5F3, 0x0D0D0D)
        case .linen: (0xFFFAF3, 0x1A171B)
        case .frost: (0xF6F5FB, 0x14131B)
        case .shore: (0xFBF6EA, 0x0F1620)
        }
    }

    func color(dark: Bool) -> Color {
        let v = dark ? hex.dark : hex.light
        return Color(red: Double(v >> 16 & 0xFF) / 255, green: Double(v >> 8 & 0xFF) / 255, blue: Double(v & 0xFF) / 255)
    }

    /// The tint to draw for a stored choice; cream when Premium is locked or the value is unknown.
    @MainActor static func resolved(_ raw: String) -> PaperTint {
        guard let tint = PaperTint(rawValue: raw), Premium.allows(pack: tint.partnerPack) else { return .cream }
        return tint
    }
}

/// Shared surfaces keep the background consistent in tabs, details and sheets.
struct LeanrList<Content: View>: View {
    @ViewBuilder var content: Content

    var body: some View {
        List { content }
            .scrollContentBackground(.hidden)
            .background { LeanrBackground() }
    }
}

struct LeanrForm<Content: View>: View {
    @ViewBuilder var content: Content

    var body: some View {
        Form { content }
            .scrollContentBackground(.hidden)
            .background { LeanrBackground() }
    }
}

/// Even Leanrrr (called Premium in code): custom app colours, colour packs, background tints and icons, separate macro colours,
/// the Calories & macros and All targets widgets, and choosing which meal reminders you get. Locked users fall back to the
/// defaults; nothing they've logged is affected.
/// The answer comes from StoreKit (see `Purchases`); the screens that read it redraw when it changes.
enum Premium {
    /// Whether Even Leanrrr (the paid subscription) is on sale. While it's false, nothing is locked: every feature is
    /// available to everyone, the Even Leanrrr row and screen are hidden, and StoreKit is never contacted.
    /// Turned on 15 Nov 2026. The subscriptions must exist in App Store Connect (see AppStore/README.md) before a build
    /// with this on goes to review, or the Even Leanrrr screen has nothing to sell.
    static let subscriptionsEnabled = true

    @MainActor static var isUnlocked: Bool {
        guard subscriptionsEnabled else { return true }
        #if DEBUG
        // For testing the unlocked screens without buying: launch with -LeanrForcePremium. Not compiled into releases.
        if ProcessInfo.processInfo.arguments.contains("-LeanrForcePremium") { return true }
        #endif
        return Purchases.shared.isUnlocked
    }

    /// Whether this Apple Account owns a partner colour pack (Sunshine, Revved, Anytime, Sanctuary). Owning it is enough: no Even Leanrrr needed.
    @MainActor static func owns(pack: String) -> Bool {
        guard subscriptionsEnabled else { return true }
        #if DEBUG
        // -LeanrForcePacks unlocks every gym pack for testing. Not compiled into releases.
        if ProcessInfo.processInfo.arguments.contains("-LeanrForcePacks") { return true }
        #endif
        return Purchases.shared.packs.contains(pack)
    }

    /// Whether a look that belongs to `pack` (nil for the everyday ones) can be used: a gym's look needs only that gym's pack,
    /// everything else needs Even Leanrrr.
    @MainActor static func allows(pack: String?) -> Bool {
        pack.map { owns(pack: $0) } ?? isUnlocked
    }

    /// Whether a gym look should be offered at all: the gym's pack, colours, icon and background stay out of Settings until the
    /// pack is owned. Redeeming the gym's code (Settings > Redeem a code, or the gym's QR link) is the way in.
    @MainActor static func shows(pack: String?) -> Bool {
        pack.map { owns(pack: $0) } ?? true
    }

    /// Whether a stored colour choice (preset or custom "#RRGGBB") can be drawn.
    @MainActor static func allows(colour raw: String?) -> Bool {
        guard let raw else { return false }
        return allows(pack: AppAccent(rawValue: raw)?.partnerPack)
    }

    /// The macro colours to draw with: the chosen ones this person can use, the defaults for the rest.
    /// An owned gym pack's own three macro colours count as usable together, even the everyday ones in it, so the pack
    /// works in full without Even Leanrrr.
    @MainActor static func macroChoices(_ protein: String?, _ carbs: String?, _ fat: String?) -> [String: String] {
        let chosen = ["p": protein, "c": carbs, "f": fat].compactMapValues { $0 }
        if let pack = ColourPack.all.first(where: { $0.partner != nil && $0.protein.rawValue == protein && $0.carbs.rawValue == carbs && $0.fat.rawValue == fat }),
           let partner = pack.partner, owns(pack: partner.pack) {
            return chosen
        }
        return chosen.filter { allows(colour: $0.value) }
    }
}

/// Which gym pack a colour, icon or background belongs to, so it stays locked without that pack.
extension AppAccent {
    var partnerPack: String? {
        switch self {
        case .lakes, .bloom: "sanctuary"
        default: PartnerPacks.partner(pack: rawValue)?.pack
        }
    }
}
extension AppIconTheme {
    var partnerPack: String? { PartnerPacks.partner(pack: rawValue)?.pack }

    /// Back to the default icon when the one in use is no longer allowed (Even Leanrrr ended, or a gym pack is gone),
    /// as Android does.
    @MainActor static func resetIfLocked() {
        let saved = AppIconTheme(rawValue: UserDefaults.standard.string(forKey: storageKey) ?? "") ?? .standard
        let inUse = allCases.first { $0.alternateName == UIApplication.shared.alternateIconName } ?? .standard
        // A partner icon needs only its pack; the rest need Even Leanrrr.
        guard [saved, inUse].contains(where: { $0 != .standard && !Premium.allows(pack: $0.partnerPack) }) else { return }
        UserDefaults.standard.set(standard.rawValue, forKey: storageKey)
        if inUse != .standard { UIApplication.shared.setAlternateIconName(nil) }
    }
}
extension PaperTint {
    var partnerPack: String? {
        switch self {
        case .chalk: "sunshine"
        case .linen: "revved"
        case .frost: "anytime"
        case .shore: "sanctuary"
        default: nil
        }
    }
}
extension ColourPack {
    var partner: PartnerPacks.Partner? { PartnerPacks.partner(pack: id) }
    /// Locked packs open Even Leanrrr; a gym pack opens its own screen (its code or its own purchase unlocks it).
    @MainActor var isLocked: Bool { !isFree && !Premium.allows(pack: partner?.pack) }
}

/// The app's primary colour, chosen in Settings. Stored under the "accent" key.
extension AppAccent {
    /// The colour to use for a stored choice, honouring the Premium lock.
    @MainActor static func resolved(_ raw: String) -> AppAccent {
        guard Premium.allows(colour: raw) else { return standard }
        return AppAccent(rawValue: raw) ?? standard
    }

    /// The colour to draw with, including a custom "#RRGGBB" choice, honouring the Premium lock.
    @MainActor static func resolvedColor(_ raw: String) -> Color {
        Premium.allows(colour: raw) ? ThemeColour.color(raw, fallback: standard) : standard.color
    }

    /// The stored value to hand to widgets and the Live Activity: the choice itself, or green when locked or unreadable.
    @MainActor static func resolvedRaw(_ raw: String) -> String {
        Premium.allows(colour: raw) && ThemeColour.isValid(raw) ? raw : standard.rawValue
    }
}

extension ThemeColour {
    /// A picked colour as "#RRGGBB" in sRGB, for storing.
    static func hex(from color: Color) -> String {
        var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        UIColor(color).getRed(&r, green: &g, blue: &b, alpha: &a)
        return hex(r: Double(r), g: Double(g), b: Double(b))
    }
}
