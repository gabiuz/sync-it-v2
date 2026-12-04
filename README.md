# GPX Lab

Offline mobile workbench for inspecting, combining, editing, and exporting fitness activity files (`GPX`, `TCX`, and `FIT`) before uploading them to platforms like Strava.

## Highlights

- **100% Offline & Private**: Parses, blends, stitches, and exports **Source Files** locally on-device with zero backend or account setup.
- **Channel Blending & Sequential Stitching**: Align overlapping sensor **Channels** onto a **Base Timeline** or concatenate back-to-back parts into a single continuous **Activity**.
- **Strava Tax Diagnostics & Distance Override**: Detect downward distance discrepancies and proportionally scale cumulative distance before exporting.
- **Privacy & Channel Stripping**: Selectively strip GPS position, heart rate, cadence, power, elevation, or device info with lossy-export safety rails.

## Development

### Firebase environment setup

Firebase API keys and native Firebase config files are excluded from Git and injected via secret environment variables:

1. Copy `.env.example` to `.env` and fill in `FIREBASE_ANDROID_API_KEY` and `FIREBASE_IOS_API_KEY`.
2. Copy `android/app/google-services.json.example` to `android/app/google-services.json` and replace `__FIREBASE_ANDROID_API_KEY__` (or download directly from Firebase Console).
3. Copy `ios/Runner/GoogleService-Info.plist.example` to `ios/Runner/GoogleService-Info.plist` and replace `__FIREBASE_IOS_API_KEY__` (or download directly from Firebase Console).

Run the app with compile-time env defines:

```bash
flutter run --dart-define-from-file=.env
```

Analyze and test (no secrets required):

```bash
flutter pub get
flutter analyze --no-fatal-infos
flutter test
```
