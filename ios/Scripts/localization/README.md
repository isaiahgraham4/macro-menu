# Localization

Leanrrr ships in English (Australia, the development language), US English, French, Spanish, Simplified Chinese and
Hindi (since 26 Nov 2026). Text lives in String Catalogs:

| Catalog | What |
|---|---|
| `MacroMenu/Localizable.xcstrings` | The app (also the Shared/ code compiled into it) |
| `LeanrWidgets/Localizable.xcstrings` | iPhone widgets, Live Activity, Control |
| `LeanrWatch/Localizable.xcstrings`, `LeanrWatchWidgets/Localizable.xcstrings` | Apple Watch app and complications |
| `MacroMenu/InfoPlist.xcstrings` | Permission prompts (camera, Health, location, photos) |
| `MacroMenu/AppShortcuts.xcstrings` | Siri / Shortcuts phrases |

## Writing new code
- Literals in `Text`, `Button`, `Label`, `.navigationTitle`, alerts etc. are picked up automatically.
- Text held in a `String` (enum titles, notices, notification text, component parameters) must be
  `String(localized: "…")`. Write whole sentences with interpolation; never glue translated pieces together.
- Don't localize anything stored, compared or sent (raw values, saved names, AppStorage, CloudKit/Supabase fields,
  parsers). If a stored value is also shown, add a display property (see `Goals.displayName`, `AppIconTheme.displayName`).
- One `%lld` whose wording depends on the count gets plural variants in the catalog (English too).

## Adding translations for new strings
1. `Scripts/localization/sync.sh [derivedDataPath]` builds and syncs every catalog.
2. `python3 Scripts/localization/export_keys.py <dir>` writes the untranslated keys as JSON chunks.
3. Translate each chunk per `STYLE.md` (glossary, tone, plural and specifier rules) into a key → value JSON.
4. `python3 Scripts/localization/check_translations.py <lang> <out.json> <chunks…>` validates it.
5. `python3 Scripts/localization/merge_translations.py <lang> <out.json>` writes it into the catalogs
   (`en` merges only plural objects; `en-US` only lists what differs from Australian English).

## English-only on purpose
- Describe your meal and the meal-photo note take any language: `MealWords.phrases` translates the words into English
  on the iPhone (Translation framework) and reads that, so their hints use sample food in the reader's own language.
  Ask Leanrrr still uses an English parser (`AskLeanr`, `MenuEstimate`), so its hints say "in English" in every
  language and keep English sample text.
- Legal documents, menu and food data, CSV export headers, and AI prompts stay English.
- App Store listing text for each language is in `AppStore/Localized/`; names, subtitles and keywords follow `ASO.md`. App Store Connect has English (Australia, primary), English (U.K.), English (U.S.), English (Canada), French (Canada), Spanish (Mexico), Hindi and Chinese (Simplified) since 26 Nov 2026 (version 1.7). The plain name "Leanrrr" was taken in English (U.S.) and Chinese; the keyword names fixed that.
