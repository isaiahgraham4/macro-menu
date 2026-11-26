#!/bin/zsh
# Build every target for the simulator, then sync each target's Localizable.xcstrings with the strings
# the compiler found in that target's source. Run from anywhere; pass a DerivedData path to reuse one.
set -e
cd "$(dirname "$0")/../.."
DD=${1:-$(mktemp -d)/dd}
xcodebuild -project MacroMenu.xcodeproj -scheme MacroMenu -configuration Debug \
  -destination 'generic/platform=iOS Simulator' -derivedDataPath "$DD" build -quiet
I="$DD/Build/Intermediates.noindex/MacroMenu.build"
sync_target() { # <catalog> <target build dir glob>
  local files=( ${~2}/**/*.stringsdata(N) )
  if (( ${#files} )); then
    xcrun xcstringstool sync "$1" --stringsdata $files
    echo "$1: $(python3 -c "import json,sys;print(len(json.load(open(sys.argv[1]))['strings']))" "$1") keys"
  fi
}
sync_target MacroMenu/Localizable.xcstrings "$I/Debug-iphonesimulator/MacroMenu.build"
sync_target LeanrWidgets/Localizable.xcstrings "$I/Debug-iphonesimulator/LeanrWidgets.build"
sync_target LeanrWatch/Localizable.xcstrings "$I/Debug-watchsimulator/LeanrWatch.build"
sync_target LeanrWatchWidgets/Localizable.xcstrings "$I/Debug-watchsimulator/LeanrWatchWidgets.build"
