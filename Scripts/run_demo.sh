#!/bin/bash
# Boots a paired iPhone + Apple Watch simulator, builds, installs and launches both apps with demo data.
# Device identifiers are discovered, not assumed.
set -euo pipefail
cd "$(dirname "$0")/.."

read -r WATCH PHONE < <(xcrun simctl list pairs --json | python3 -c '
import json, sys
for p in json.load(sys.stdin)["pairs"].values():
    if p["state"].startswith("(active"):
        print(p["watch"]["udid"], p["phone"]["udid"]); break
')
[ -n "${PHONE:-}" ] || { echo "No active iPhone/Watch simulator pair. See Documentation/SIMULATOR_SETUP.md"; exit 1; }
echo "Phone $PHONE  Watch $WATCH"

for d in "$PHONE" "$WATCH"; do xcrun simctl bootstatus "$d" -b >/dev/null; done
xcodebuild -project VitalIntelligence.xcodeproj -scheme VitalIntelligence \
  -destination "platform=iOS Simulator,id=$PHONE" -derivedDataPath build -quiet build
APP=build/Build/Products/Debug-iphonesimulator/VitalIntelligence.app
xcrun simctl install "$PHONE" "$APP"
xcrun simctl install "$WATCH" "$APP/Watch/VitalIntelligenceWatch.app"
sleep 8
xcrun simctl launch --terminate-running-process "$WATCH" com.vitalintelligence.app.watchkitapp -demo YES -demo
xcrun simctl launch --terminate-running-process "$PHONE" com.vitalintelligence.app -demo YES -demo
# Xcode 27 shows simulators in Device Hub; older Xcode uses Simulator.
open "$(xcode-select -p)/../Applications/DeviceHub.app" 2>/dev/null || open -a Simulator 2>/dev/null || echo "Apps are running; open Device Hub from Xcode to see them."
