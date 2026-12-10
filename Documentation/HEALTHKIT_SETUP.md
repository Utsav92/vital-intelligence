# HealthKit setup

**In the simulator:** turn Demo mode off in Settings, then Allow Health Access. Add records in the
simulator's Health app to see them. Nothing is synthesised outside demo mode.

**On a device**
1. In Xcode, set your team on the app, watch and both widget targets.
2. Change the bundle prefix `com.vitalintelligence.app` and app group
   `group.com.vitalintelligence.app` (`Scripts/generate_project.py`, `Config/*.entitlements`,
   `SettingsStore.appGroup`), then run `python3 Scripts/generate_project.py`.
   Regenerating overwrites signing changes made in Xcode, so set the team afterwards.
3. Capabilities already declared: HealthKit, HealthKit background delivery, App Groups, and the watch
   `workout-processing` background mode.
4. Usage descriptions are in the build settings (`INFOPLIST_KEY_NSHealth…`).

The app requests read access to the types its features use. Write access (workouts, active energy, heart
rate, distance) is requested only on the Watch when a real workout starts.
