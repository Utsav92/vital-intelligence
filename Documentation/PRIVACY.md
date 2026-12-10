# Privacy

| | |
|---|---|
| Accessed | HealthKit types you allow; your check-ins, journal, goals and preferences |
| Purpose | Trends, personal baselines and wellness estimates |
| Processing | On device. The code makes no network requests and has no trackers or third-party SDKs |
| Storage | HealthKit stays in Health. App entries in local SwiftData files with file protection, excluded from backup, no CloudKit |
| Between devices | Preferences and two scores over WatchConnectivity. No samples |
| Widgets | A small summary in the app group; real values withheld unless you opt in |
| Export | A JSON file you share yourself |
| Deletion | Settings ▸ Delete app data erases both stores, preferences, widget summary, exports and reminders. It does not touch Apple Health |

The app has no secrets or accounts, so it stores nothing in the Keychain. It writes no health values to
logs. In-app explanation: Settings ▸ Privacy information.

**Before any App Store release:** review Apple's HealthKit guidelines, add a privacy manifest and a hosted
privacy policy, and get regulatory advice on wellness claims.
