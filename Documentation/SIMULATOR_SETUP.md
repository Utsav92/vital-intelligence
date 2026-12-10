# Simulator setup

1. Install Xcode, then the watch runtime if missing (about 4 GB download):
   `xcodebuild -downloadPlatform watchOS`
2. Check devices and pairs: `xcrun simctl list devices available` and `xcrun simctl list pairs`.
   Xcode normally creates pairs. If not: `xcrun simctl pair <watch-udid> <phone-udid>`.
3. `./Scripts/run_demo.sh`

Run tests (substitute your identifiers):
```sh
xcodebuild -project VitalIntelligence.xcodeproj -scheme VitalIntelligence \
  -destination 'platform=iOS Simulator,id=<phone>' -parallel-testing-enabled NO test
xcodebuild -project VitalIntelligence.xcodeproj -scheme VitalIntelligenceWatch \
  -destination 'platform=watchOS Simulator,id=<watch>' -parallel-testing-enabled NO test
```
Boot the simulator and give it a minute first. A cold boot can make the first HealthKit request or app
launch fail.

**Demo launch arguments:** `-demo YES -demo` forces demo mode; `-screen <name>` opens a screen
(iPhone: today, health, trends, coach, settings; Watch: wellness, heart, hrv, recovery, sleep, activity,
workout, breathe, strain, respiratory, journal, settings); `-profile <name>` picks a simulation profile
(for example `reducedRecovery`, `poorSleep`, `elevatedRestingHR`, `longRun`, `missingData`).
Profiles can also be changed in Settings ▸ Simulator controls.
