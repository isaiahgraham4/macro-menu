#!/bin/sh
set -eu
cd "$(dirname "$0")/../.."
check_dir=$(mktemp -d /tmp/macromenu-checks.XXXXXX)
trap 'rm -rf "$check_dir"' EXIT
xcrun swiftc -swift-version 6 -parse-as-library ios/MacroMenu/FoodStore.swift ios/Tests/FoodStoreChecks.swift -o "$check_dir/food-checks"
"$check_dir/food-checks"
xcrun swiftc -swift-version 6 -parse-as-library \
  ios/MacroMenu/FoodStore.swift ios/MacroMenu/Models.swift \
  ios/MacroMenu/AppStore.swift ios/MacroMenu/Region.swift ios/MacroMenu/WebBackup.swift \
  ios/Shared/WidgetCalories.swift ios/Shared/AppAccent.swift ios/MacroMenu/WidgetSync.swift \
  ios/MacroMenu/MealFinder.swift ios/MacroMenu/Roulette.swift ios/MacroMenu/LabelParser.swift ios/MacroMenu/MealSwaps.swift ios/MacroMenu/ComboSlot.swift \
  ios/MacroMenu/BarcodeProduct.swift ios/MacroMenu/SharingRules.swift ios/MacroMenu/AgeCategory.swift ios/MacroMenu/Weight.swift ios/MacroMenu/FoodSearch.swift ios/MacroMenu/Assistant.swift ios/MacroMenu/RowFold.swift ios/MacroMenu/Moments.swift ios/MacroMenu/ReviewPrompt.swift ios/MacroMenu/YearReview.swift ios/MacroMenu/MealReminders.swift ios/MacroMenu/LogExport.swift ios/MacroMenu/MenuUpdates.swift ios/MacroMenu/WeeklyReview.swift ios/MacroMenu/Delivery.swift ios/MacroMenu/MealPhoto.swift ios/MacroMenu/PhotoMemory.swift ios/MacroMenu/VisionFoodLabels.swift ios/MacroMenu/MealVision.swift ios/MacroMenu/PremiumAccess.swift ios/MacroMenu/PremiumExtras.swift ios/MacroMenu/ProgressBreakdown.swift ios/MacroMenu/DayBreakdown.swift ios/MacroMenu/Steps.swift ios/MacroMenu/ActiveEnergy.swift ios/MacroMenu/FeatureTips.swift ios/MacroMenu/Water.swift ios/MacroMenu/Fasting.swift ios/MacroMenu/CalorieBank.swift ios/MacroMenu/WaterWeight.swift ios/MacroMenu/BodyMeasurements.swift ios/MacroMenu/ProgressPhotoFiles.swift ios/MacroMenu/CheckIn.swift ios/MacroMenu/MealPlan.swift ios/MacroMenu/FoodPhrase.swift ios/MacroMenu/RecipeImport.swift ios/MacroMenu/Insights.swift ios/MacroMenu/Diet.swift ios/MacroMenu/AskLeanr.swift ios/MacroMenu/Copycat.swift ios/MacroMenu/MenuParser.swift ios/MacroMenu/MenuCookbook.swift ios/MacroMenu/MenuEstimate.swift ios/MacroMenu/ProteinScore.swift ios/WatchShared/WatchSnapshot.swift ios/WatchShared/WatchStorage.swift ios/Tests/BarcodeChecks.swift ios/Tests/MenuScanChecks.swift \
  ios/Tests/AppChecks.swift -o "$check_dir/app-checks"
"$check_dir/app-checks" ios/MacroMenu/MenuData.json
