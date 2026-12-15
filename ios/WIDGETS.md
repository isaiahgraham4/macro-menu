# Calories left widgets

The large “All targets · Premium” Home Screen widget shows calories and every enabled nutrient target (including optional nutrients), with consumed/target values and progress. Missing nutrient data is marked with a plus. It reads the app's shared Premium access flag; the current development `Premium.isUnlocked` stub enables it for testing. Replace that stub with verified purchase entitlement state when subscriptions launch. Older snapshots without access show a locked state until the app syncs. The free calories widget does not read this flag. Both widget kinds reload after relevant saves and target/colour/access changes when the app syncs.

The circular Lock Screen widget displays calories eaten, a compact “cals” and leaf row, then the daily target inside the progress ring.

LeanrWidgets ships inside the app and supports small/medium Home Screen widgets and inline/circular/rectangular Lock Screen widgets. Both targets share `group.com.isaiahgraham.MacroMenu` via `Configuration/Leanr.entitlements`.

All existing Calories left widget sizes are free and must remain available without a Premium subscription. Future premium widgets should use separate widget kinds and their own entitlement checks; do not gate the existing widget or its shared calorie updates. Matching the app's effective accent colour is included in the free widget.

The app and widget use the same `Shared/AppAccent.swift` palette. Changing the app colour publishes the resolved accent alongside calorie totals and requests a widget refresh. Older snapshots without a colour fall back to the standard green. System-rendered Lock Screen and tinted Home Screen appearances may override custom colours.

In the "Calories & macros" and "All targets" widgets, a protein row turns green once the day's protein reaches its target, and carbs and fat turn orange once they go past theirs. Only the text changes; the bars keep your chosen macro colours. The rule is `TargetStatus.of` in `Shared/WidgetCalories.swift` (compared as shown, to a tenth of a gram, so "150 / 150 g" counts as reached), and VoiceOver adds "Goal reached" or "Over target". Other nutrient targets keep their normal colour.

Open Leanrrr once after installing. On Home Screen, long-press a blank area, choose Edit → Add Widget, search Leanrrr, then choose Calories left. On Lock Screen, long-press, choose Customise → Lock Screen, then tap the widget area (or the date row for the inline widget).

The app atomically publishes only the active calorie target and daily calorie totals to the App Group after successful saves. Unlogged meal tray items are excluded. WidgetKit is asked to reload only when these values change. It controls when updates become visible; refreshes aren't guaranteed to be immediate. The extension schedules midnight entries for seven days and requests a new timeline at the next local midnight. Past goal snapshots are not used for today's target, matching TodayView.

If no snapshot is available, widgets prompt the user to open Leanrrr. If calories aren't tracked, they prompt for a target. Above-target totals display a positive amount labelled “Cal over target”. Tapping a widget opens today's log. Widget contents are marked privacy-sensitive for system redaction.

Build the MacroMenu scheme to include the extension. Automatic signing must provision the App Group for both app IDs. `bash ios/Tests/run-checks.sh` checks target selection, portion totals, tray exclusion, missing goals, over-target values and daylight-saving midnight rollover.

## Steps widget

`LeanrStepsWidget` (kind `LeanrSteps`) shows today's steps from Apple Health against the goal set in Settings → Targets → Steps goal. Small has a ring, medium adds the last seven days, and the Lock Screen has circular, rectangular and inline versions. The widget extension never touches HealthKit: the app writes the last week of counts and the goal into the shared snapshot (`WidgetCalories.steps`, `stepGoal`) whenever Health reports new steps (an `HKObserverQuery` with background delivery, hourly at most) and whenever Leanrrr is open. Counts are shown as of that last refresh, and a device that was locked or off may be a little behind. Tapping the widget opens the Progress tab (`leanr://progress`). Disconnecting Apple Health clears the counts from the snapshot.

## Calories burnt widget

`LeanrCaloriesBurntWidget` (kind `LeanrCaloriesBurnt`) shows today's active calories from Apple Health. There's no goal for it, so the ring and the gauge set today against the average of the other days in the last week that have anything recorded, and the caption says that average. Small has a ring, medium adds the last seven days, and the Lock Screen has circular, rectangular and inline versions. As with steps, the extension never touches HealthKit: the app writes the last week into the shared snapshot (`WidgetCalories.activeEnergy`) whenever Leanrrr refreshes calories burnt, and the figure follows the source chosen in Settings → Targets → Calories burnt. Tapping the widget opens the Progress tab. Disconnecting Apple Health clears it.

On Apple Watch, `BurntComplication` (kind `LeanrWatchBurnt`: circular, corner and inline) shows the same day's figure, which the iPhone sends in the watch snapshot (`WatchSnapshot.energy`) and the Today page lists as "Burnt".

## Scan control

`LeanrScanControl` (kind `com.isaiahgraham.MacroMenu.scan`) is a Control, so it can replace the torch or camera at the bottom
of the Lock Screen, sit in Control Centre or go on the Action button. Tapping it runs `ScanBarcodeIntent`
(`Shared/ScanBarcodeIntent.swift`, `openAppWhenRun`), which opens Leanrrr on Today and shows the barcode scanner, logging to
today at the current meal time. Leanrrr closes any sheet that's up first, and the request waits until the scanner is on screen,
so it also works from a cold start. `leanr://scan` does the same.

## Lock Screen calories

A Live Activity (`LeanrDayActivity`, drawn from `LeanrDayAttributes`) shows calories left and protein on the Lock Screen and in the Dynamic Island. It's off until turned on in Settings. Leanrrr updates it on every change and starts it again when opened, because iOS ends one after about 8 hours and only a running app can start one.

# Fasting widget

`LeanrFastingWidget` (kind `LeanrFasting`, free) shows the running fast from Settings → Fasting: a live timer, progress to the goal and when it's reached, with an End fast button. Between fasts it shows the plan (such as 16:8 from 8 pm) and Start fast; once the planned start has passed with no fast started, the medium size also offers "From <planned start>". Families: small, medium, Lock Screen circular, rectangular and inline. Tapping it opens `leanr://fasting`, the fasting page in its own sheet.

The buttons use `LogAgainIntent` like the Water widget: `fast:start`, `fast:start:<seconds since 1970>` and `fast:end` are queued, shown on the widget straight away (`WidgetCalories.applying`) and applied by Leanrrr with `startFast` / `endFast` next time it runs. A fast started from the widget books the goal alert at once when notifications are already allowed and the alert is on. The tracker is for adults only: when the age check says under 18 the widget shows a note and no buttons, and Leanrrr refuses a queued start.
