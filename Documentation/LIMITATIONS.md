# Known limitations

**Not verified**
- Nothing has run on physical hardware: real sensors, a live `HKWorkoutSession`, haptics, background
  delivery, battery use and performance are untested.
- HealthKit queries were exercised only against an empty simulator store. Unit conversion, source merging
  and sleep parsing of real records need a device with history.
- Widget and complication rendering, Siri/Shortcuts and notification delivery.

**Not implemented**
- Core Motion and Core Location are not used directly; steps and distance come from HealthKit. No workout
  route maps.
- AVFoundation: no audio guidance.
- No beat-to-beat intervals, so no RMSSD.
- The anchored query exists in the HealthKit provider, but the app reloads 90 days rather than applying
  increments. There is no caching of derived summaries between launches.
- On the Watch, the ECG view is reached through Heart.
- Interactive chart selection is on iPhone full-size charts only.
- English only. Dynamic Type and VoiceOver have labels but no dedicated audit or automated test.

**Behaviour to know about**
- Read permission cannot be detected, so empty results are shown as "no data".
- The ECG view downsamples for display.
- Widget values for real data are hidden unless enabled in Settings; WidgetKit decides refresh timing.
- Data export contains daily summaries, workouts, check-ins and journal, not raw samples.
- Demo data stops at the current time of day, so today's totals are small in the morning.
