# Build and test results — 10 December 2026

Xcode 27.2 (27B52), Swift 6.4.2, iOS and watchOS 27.2 simulators, Apple silicon Mac.

## Builds
| Build | Result |
|---|---|
| iOS app + embedded watch app + both widget extensions, Debug, simulator | Succeeded |
| Same, Release, generic iOS device, unsigned (`CODE_SIGNING_ALLOWED=NO`) | Succeeded |
| Signed build on a physical iPhone or Watch | **Not done** (no device or team configured) |

## Tests
| Suite | Device | Result |
|---|---|---|
| Unit (47) | macOS via `swift test` | 47 passed |
| Unit (47) + UI (12) | iPhone 18 Pro simulator | 59 passed, 0 skipped |
| Watch UI (4) | Series 12 46 mm simulator | 4 passed |
| Watch UI (4) | SE 3 40 mm simulator | 4 passed (before the final layout and sync fixes) |

iPhone UI tests cover first launch, demo mode, navigation, metric selection, sleep charts, workout
start/pause/resume/save, breathing, notification settings, goals, data deletion, simulator controls,
landscape with light and dark appearance, and the real HealthKit permission sheet with an empty store.

One watch test (`testEveryScreenOpens`) once failed with "Lost connection to the application" shortly
after the watch runtime was installed. No app crash report was written and it passed on later runs.

## Other checks
- **WatchConnectivity, paired simulators:** step goal changed on iPhone arrived on the Watch (12345 read
  back from the watch app's settings).
- **Widgets:** both extensions register with the system. Their on-screen rendering was **not** verified.
- **App Intents:** metadata is extracted at build. Siri/Shortcuts invocation was **not** verified.
- **Notifications:** scheduling rules are unit tested and the settings UI is UI tested. Delivery was
  **not** verified.

## Measurements
- Pattern model inference: about 0.1 ms per prediction (iPhone simulator on the Mac, CPU only).
  This says nothing about Apple Watch speed.
- Model size: `.mlmodel` about 120 KB; compiled `.mlmodelc` about 40 KB on disk.
- Memory, energy and battery use were **not** measured.
