# Architecture

```
HealthDataProvider (protocol)
 ├─ HealthKitDataProvider        real records, read-only
 ├─ SimulatedHealthDataProvider  deterministic synthetic records
 └─ PreviewHealthDataProvider
          │ HealthDataset
          ▼
HealthAnalysis.analyze()         pure functions: baselines, scores, insights, forecasts, pattern
          ▼
AppModel (@MainActor @Observable)  state, settings, storage, sync, widget snapshot
          ▼
VitalUI screens ── iOS app / watch app
          └─ WidgetSnapshot (small summary) ── widgets, complications, App Intents
```

Data flows one way. Views read `AppModel` and send changes back through its methods.

**Boundaries that keep demo and real data apart**
- One provider is active at a time; switching modes clears the loaded dataset immediately.
- `LocalStore` has separate `demo.store` and `personal.store` files and refuses a workout whose
  `isSimulated` flag does not match the store.
- The app never writes synthetic records to HealthKit. The only HealthKit write is a real watch workout
  the user chooses to save, and simulator builds always use the simulated workout controller.

**Concurrency.** Swift 6 language mode. Analysis runs off the main actor on value types; delegates
(`WCSession`, `HKWorkoutSession`) hop to the main actor with plain values.

**Sync.** `updateApplicationContext` for settings (latest wins), `transferUserInfo` for the score summary
when it changes, `sendMessage` for workout status (only when reachable). `SyncInbox` rejects duplicates,
stale settings and other schema versions. No health samples are sent; each device reads HealthKit itself.

**Project file.** `Scripts/generate_project.py` writes the `.xcodeproj` using folder-synchronized groups,
so adding a source file needs no regeneration. No third-party dependencies.

Screens are shared in `VitalUI` rather than duplicated into per-feature folders in each app.
