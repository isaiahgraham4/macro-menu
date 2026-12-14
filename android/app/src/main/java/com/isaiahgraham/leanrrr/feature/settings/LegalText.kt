package com.isaiahgraham.leanrrr.feature.settings

/**
 * The policies are written once, for iOS (ios/MacroMenu/Legal, copied into the assets at build time), and say what the
 * iPhone app does: iCloud, Apple Health, Apple Maps, Siri, Apple Watch, RevenueCat. This turns them into what the Android
 * app does, so the two never drift apart in everything else:
 * - sections about things Android doesn't have are left out,
 * - sections that work differently here (backup, purchases, maps, shared foods) are replaced whole,
 * - sentences that name an Apple service are rewritten,
 * - then PORTING.md's word swaps (Apple Health → Health Connect, iPhone → phone, App Store → Google Play).
 * LegalTextTest fails if an Apple name gets through, which is the sign iOS changed a sentence this doesn't know yet.
 */
object LegalText {
    /** Section headings (without "## ") whose whole section is dropped on Android. */
    private val dropped = setOf("Apple Watch", "Siri and Visual Intelligence", "Age range")

    /** Sections replaced whole: the iOS heading, then the Android heading and body. */
    private val replaced: Map<String, Pair<String, String>> = mapOf(
        "The short version" to ("The short version" to """
- Leanrrr has no account, no ads, no analytics and no tracking. It doesn't use cookies. If you buy Even Leanrrr, Google Play handles the purchase (see Purchases).
- Everything you enter stays on your device and, if you choose, in your own Google account backup and Health Connect. I never receive it.
- The exception is a suggestion you choose to send me. Only the suggestion you type is sent, without your name.
- A few features ask other services for information. They are told only what they need: a barcode number, the words you search for packaged foods, your position for a map search, or the address of a recipe page you ask Leanrrr to load.
""".trim()),
        "iCloud" to ("Google account backup" to """
If backup is on for your phone (in your phone's Settings, under Google or System → Backup), Android keeps a copy of Leanrrr's data in your Google account: your foods, log, meal plans, check-ins, targets, water, body measurements and weigh-ins, and Leanrrr's settings, so a new phone can restore them. Progress photos are never part of it. Google stores that copy under your Google account and I can't see it.
""".trim()),
        "Location" to ("Location" to """
If you allow it, Leanrrr uses your location only while you're using the app, to find nearby restaurants. Your position is sent to a public Overpass server, which searches OpenStreetMap's map data, to find them, and opening hours come from OpenStreetMap. The map itself is drawn from OpenStreetMap's tile servers, which see which part of the map you're looking at. If you search for a suburb or address instead, the words you type are sent to OpenStreetMap's Nominatim search. None of these requests are linked to you.

You can turn location off at any time in the Settings app. Leanrrr works without it, and you can search for a suburb or address instead.
""".trim()),
        "Foods you share" to ("Foods you share" to """
Sharing foods with other Leanrrr users isn't available in the Android app yet, so nothing you add is shared or sent anywhere, and no one else's foods are downloaded. If that changes, this policy will be updated before the app sends anything.
""".trim()),
        "Deleting your data" to ("Deleting your data" to """
- To delete one item, swipe it or tap it and choose Delete.
- Settings → Delete all my data removes everything Leanrrr keeps on this device. Its copy in your Google account backup is replaced the next time your phone backs up. What Leanrrr saved to Health Connect stays there until you remove it in Health Connect → App permissions → Leanrrr.
- Deleting the app removes what's on the device.

Apart from suggestions you sent (which aren't linked to you), I don't hold any of your data, so there's nothing for me to delete on my side. If you have a question, contact me and I'll answer within 30 days.
""".trim()),
        "Purchases" to ("Purchases" to """
Even Leanrrr and the partner colour packs are bought through Google Play. Google handles your payment, including the free trial, and tells Leanrrr, on your device, whether your subscription or trial is active. Google gives me a record of each order (such as the order number, product, price, date and country), but not your payment details, and there's no Leanrrr account. Leanrrr itself doesn't send purchase records anywhere.
""".trim()),
        "Other services" to ("Other services" to """
Leanrrr doesn't sell or share your personal data, and it uses no analytics, advertising or tracking services. The only outside services it contacts are:

- **Google** (United States and elsewhere): Google Play (for Even Leanrrr, the partner packs and promo codes), Health Connect, Android's backup to your Google account and your phone's location service, which are part of your phone and your Google account and are covered by Google's privacy policy.
- **OpenStreetMap** (map data, map tiles, Overpass and Nominatim servers run by volunteers and non-profits, mostly in Europe): receives your position or the place you search for when you use the map, and nothing else.
- **Open Food Facts** (France): receives only a product's barcode number or the words you search for packaged foods. Neither is linked to you.
- **Recipe websites you choose**: when you import a recipe from a link, that website receives the request for the page and nothing else.
- **Supabase** (United States company; the data is stored in Sydney, Australia): hosts Leanrrr's food data (restaurant menus, everyday foods, supermarket foods and US packaged foods by barcode). A few times a day Leanrrr asks it whether that data has changed and, if it has, downloads the new copy; when you scan a barcode, that number is looked up there; suggestions you send are stored there. The requests contain nothing about you or your data beyond the suggestion itself. As with any website, Supabase sees your device's IP address and handles it under Supabase's privacy policy.

Any service that receives data from Leanrrr must protect it at least as well as this policy does. If that ever changes, this policy will be updated before the app sends anything new.
""".trim()),
        "Even Leanrrr, purchases and refunds" to ("Even Leanrrr, purchases and refunds" to """
Leanrrr is free to use. Even Leanrrr is an optional subscription, or a one-off Lifetime purchase, that adds menu scanning, meal planning, importing recipes from a link, custom app colours, colour packs, background tints and app icons, separate macro colours, the Calories & macros and All targets widgets, and choosing your meal and water reminders. Logging, searching, barcode scanning, photos, app shortcuts and your data stay free.

- It's sold through Google Play, which handles payment. In Australia it's A${'$'}5 a week, A${'$'}10 a month or A${'$'}35 a year. The price for your country and the billing period are shown before you buy, and there are no other fees.
- New subscribers get a 7-day free trial. Google Play allows one trial per Google account. You aren't charged during the trial. When it ends, your subscription starts and the price shown at sign-up is charged to your Google Play account, unless you cancel before the trial ends. A cancelled trial stops at the end of its 7 days.
- It renews automatically until you cancel it in Google Play, before the renewal date. Cancelling keeps Even Leanrrr until the end of the period you've paid for.
- Google Play may change the price at renewal and will tell you first. You can cancel before it takes effect.
- Lifetime is paid once, never renews and keeps Even Leanrrr for as long as Leanrrr is offered on Google Play. It can also be given with a Google Play promo code.
- Refunds are handled by Google Play. Request one from your order history at play.google.com.
- If Even Leanrrr ends, the extras go back to their defaults. Everything you've logged and saved stays.
- It's tied to your Google account. "Restore purchases" brings it back on a new {{DEVICE}}.

Nothing in these terms limits your rights under the Australian Consumer Law. That includes a refund or remedy when something has a major fault.
""".trim()),
        "What is shared, and with whom" to ("What is shared, and with whom" to """
- **Google (your Google account backup):** a copy of your log, foods, targets, water, measurements and weigh-ins, only while backup is on for your phone. Google stores it under your Google account; I can't see it.
- **Health Connect:** the food, water and weights you choose to write, only if you connect Health Connect and allow it.
- **Open Food Facts (France):** a product's barcode number, or the words you search for packaged foods, only when you scan or search. Search words could hint at a diet, so nothing linking them to you is sent.
- **Supabase (Leanrrr's food data host; data stored in Sydney, Australia):** a product's barcode number when you scan one, to look it up in the US packaged foods list. Nothing linking it to you is sent.

No one else receives consumer health data. Leanrrr has no affiliates. Google Play, which handles Even Leanrrr purchases, receives purchase records only, never health data.
""".trim()),
    )

    /** Sentences that name an Apple service, rewritten for Android. Applied before the word swaps. */
    private val sentences = listOf(
        // Privacy policy
        "never leaves your device except through Apple's own Health sync" to "never leaves your device through Leanrrr. Other apps can only read it in Health Connect if you allow them there",
        "These figures are never saved in Leanrrr's data, its iCloud copy or its exports." to "These figures are never saved in Leanrrr's data, its backup or its exports.",
        ", using Apple Intelligence where your {{DEVICE}} has it and Apple's built-in image recognition otherwise." to ".",
        ", using Apple Intelligence where your {{DEVICE}} has it and Leanrrr's own reading otherwise. Both happen on your device." to ", using Leanrrr's own reading. It happens on your device.",
        ", using Apple Intelligence where your {{DEVICE}} has it and Leanrrr's own reading otherwise. Both happen on your device, and" to ", using Leanrrr's own reading. It happens on your device, and",
        "Saying it uses your keyboard's dictation, which Apple's privacy policy covers." to "Saying it uses your keyboard's voice typing, which your keyboard maker's privacy policy covers.",
        "They are never uploaded, never part of the iCloud copy, backups or exports Leanrrr makes," to "They are never uploaded, never part of Leanrrr's Google account backup or the backups and exports Leanrrr makes,",
        " Your {{DEVICE}}'s own backup may include them, like any app's files." to "",
        "The only thing Leanrrr collects from anyone is a food they choose to share, as described under Foods you share." to
            "The only thing Leanrrr collects from anyone is a suggestion they choose to send, as described under Suggestions.",
        "Your data is protected by your device's encryption and your Apple Account." to "Your data is protected by your device's encryption and your screen lock.",
        // Terms of use
        "Apple's standard Licensed Application End User License Agreement also applies." to "Google Play's Terms of Service also apply.",
        "Opening hours are shown in Apple Maps' place card and come from Apple." to "Opening hours come from OpenStreetMap, which volunteers keep up to date, so they can be wrong.",
        " Where the law requires apps to check age, such as for new Apple Accounts in Texas, Leanrrr asks the App Store for your age range and can't be used if it's under 13." to "",
        // Consumer health data policy
        "in your own iCloud if sync is on, and in Apple Health only if you connect it." to "in your Google account backup if backup is on for your phone, and in Health Connect only if you connect it.",
        "turn off iCloud sync or disconnect Apple Health in Settings, or turn off sharing for a food. You can also remove Leanrrr's Health access in the Health app." to
            "turn off backup in your phone's Settings, or disconnect Health Connect in Leanrrr's Settings. You can also remove Leanrrr's access in Health Connect → App permissions.",
        "removes everything on this {{DEVICE}} and in its iCloud copy and takes down any foods you shared. It can also remove what Leanrrr wrote to Apple Health." to
            "removes everything on this {{DEVICE}}, and its copy in your Google account backup is replaced the next time your phone backs up. Remove what Leanrrr wrote to Health Connect in Health Connect → App permissions → Leanrrr.",
    )

    /** PORTING.md's words, last. */
    private val words = listOf("Apple Health" to "Health Connect", "iPhone" to "phone", "App Store" to "Google Play")

    /** Every rewritten source sentence, so a test can tell when iOS has changed one. */
    val knownSentences: List<String> get() = sentences.map { it.first }
    val replacedSections: Set<String> get() = replaced.keys

    fun android(text: String): String {
        val out = StringBuilder()
        var skipping = false
        for (line in text.lines()) {
            if (line.startsWith("## ")) {
                val heading = line.removePrefix("## ").trim()
                val swap = replaced[heading]
                skipping = heading in dropped || swap != null
                if (heading in dropped) continue
                if (swap != null) { out.append("## ").append(swap.first).append("\n\n").append(swap.second).append("\n\n"); continue }
            }
            if (!skipping) out.append(line).append('\n')
        }
        var result = out.toString()
        for ((from, to) in sentences) result = result.replace(from, to)
        for ((from, to) in words) result = result.replace(from, to)
        return result.replace(Regex("\n{3,}"), "\n\n").trim() + "\n"
    }
}
