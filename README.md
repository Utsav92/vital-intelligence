# Vital Intelligence — Health AI

A native iPhone + Apple Watch wellness app in Swift and SwiftUI. It shows health trends against your own
history, using transparent statistics and a small on-device Core ML demonstration model.

**Not a medical device.** Scores are experimental and unvalidated. Nothing here diagnoses, detects
emergencies or monitors continuously.

## Demo

**[▶ Watch the demo video](Documentation/Demo/vital-demo.mp4)** (4 minutes, no sound): iPhone for the first
two minutes, then Apple Watch. Recorded in the Simulator with synthetic data and sped up to fit.

<p>
  <img src="Documentation/Screenshots/iphone-today.png" width="240" alt="iPhone Today screen with demo data">
  <img src="Documentation/Screenshots/watch-dashboard.png" width="200" alt="Apple Watch dashboard with demo data">
</p>

## Run it

```sh
open VitalIntelligence.xcodeproj     # schemes: VitalIntelligence, VitalIntelligenceWatch
./Scripts/run_demo.sh                # build, install and launch on a paired iPhone + Watch simulator
(cd VitalCore && swift test)         # logic tests on the Mac, a few seconds
```

Simulator builds start in demo mode with 90 days of synthetic data and a permanent **Demo Data** badge.
On a device, first launch asks whether to use Health or demo data.

## Layout

| Path | Contents |
|---|---|
| `VitalCore/Sources/VitalCore` | Models, providers (HealthKit, simulated, preview), analytics, ML, workouts, sync, storage |
| `VitalCore/Sources/VitalUI` | Screens and charts shared by iPhone and Watch |
| `VitalCore/Tests` | Unit tests (also compiled into the `VitalIntelligenceTests` target) |
| `iOSApp`, `WatchApp`, `AppShared` | App entry points, navigation, App Intents |
| `Widgets`, `WatchWidgets` | 5 iPhone widgets; 1 configurable complication with 7 metrics |
| `MLTraining` | Create ML training and evaluation |
| `UITests`, `WatchUITests` | UI automation |
| `Scripts` | Project generator, icon generator, demo launcher |

## Documentation

- [Architecture](Documentation/ARCHITECTURE.md)
- [Build and test results](Documentation/RESULTS.md)
- [Known limitations](Documentation/LIMITATIONS.md)
- [Simulator setup](Documentation/SIMULATOR_SETUP.md)
- [HealthKit setup](Documentation/HEALTHKIT_SETUP.md)
- [Privacy](Documentation/PRIVACY.md)
- [Models](Documentation/MODELS.md)
- [Physical device checklist](Documentation/DEVICE_VALIDATION.md)
- Screenshots in `Documentation/Screenshots`

## Re-recording the demo video

`./Scripts/demo_video/record.sh` records both feature tours and joins them into
`Documentation/Demo/vital-demo.mp4`, at most 2 minutes per device. It needs about 6 GB free and an otherwise quiet Mac.
The tour tests are skipped in normal test runs.
