// Firebase platform configuration for project `gpx-lab`.
// API keys are injected at compile time via `--dart-define` /
// `--dart-define-from-file=.env` so no Google API keys are committed to Git.
// ignore_for_file: type=lint
import 'package:firebase_core/firebase_core.dart' show FirebaseOptions;
import 'package:flutter/foundation.dart'
    show defaultTargetPlatform, kIsWeb, TargetPlatform;

/// Default [FirebaseOptions] for use with your Firebase apps.
///
/// Provide the Firebase API keys at build/run time:
/// ```bash
/// flutter run --dart-define-from-file=.env
/// ```
/// or pass `--dart-define=FIREBASE_ANDROID_API_KEY=...` /
/// `--dart-define=FIREBASE_IOS_API_KEY=...`.
class DefaultFirebaseOptions {
  static const String androidApiKeyEnv = 'FIREBASE_ANDROID_API_KEY';
  static const String iosApiKeyEnv = 'FIREBASE_IOS_API_KEY';

  static const String _androidApiKey = String.fromEnvironment(androidApiKeyEnv);
  static const String _iosApiKey = String.fromEnvironment(iosApiKeyEnv);

  static FirebaseOptions get currentPlatform {
    if (kIsWeb) {
      throw UnsupportedError(
        'DefaultFirebaseOptions have not been configured for web - '
        'you can reconfigure this by running the FlutterFire CLI again.',
      );
    }
    switch (defaultTargetPlatform) {
      case TargetPlatform.android:
        return requireConfigured(android, envVarName: androidApiKeyEnv);
      case TargetPlatform.iOS:
        return requireConfigured(ios, envVarName: iosApiKeyEnv);
      case TargetPlatform.macOS:
        throw UnsupportedError(
          'DefaultFirebaseOptions have not been configured for macos - '
          'you can reconfigure this by running the FlutterFire CLI again.',
        );
      case TargetPlatform.windows:
        throw UnsupportedError(
          'DefaultFirebaseOptions have not been configured for windows - '
          'you can reconfigure this by running the FlutterFire CLI again.',
        );
      case TargetPlatform.linux:
        throw UnsupportedError(
          'DefaultFirebaseOptions have not been configured for linux - '
          'you can reconfigure this by running the FlutterFire CLI again.',
        );
      default:
        throw UnsupportedError(
          'DefaultFirebaseOptions are not supported for this platform.',
        );
    }
  }

  /// Ensures [options] contains a non-empty API key injected via [envVarName].
  static FirebaseOptions requireConfigured(
    FirebaseOptions options, {
    required String envVarName,
  }) {
    if (options.apiKey.trim().isEmpty) {
      throw StateError(
        'Missing $envVarName compile-time environment variable. '
        'Run Flutter with `--dart-define-from-file=.env` or '
        '`--dart-define=$envVarName=<your-key>` (see .env.example).',
      );
    }
    return options;
  }

  static const FirebaseOptions android = FirebaseOptions(
    apiKey: _androidApiKey,
    appId: '1:954914179392:android:8213dd0b338034e05312a5',
    messagingSenderId: '954914179392',
    projectId: 'gpx-lab',
    storageBucket: 'gpx-lab.firebasestorage.app',
  );

  static const String googleServerClientId =
      '954914179392-jp9vf11e88o4f3kuc00f0muiqn96fmt2.apps.googleusercontent.com';

  static const FirebaseOptions ios = FirebaseOptions(
    apiKey: _iosApiKey,
    appId: '1:954914179392:ios:abc54a3baf3efb3f5312a5',
    messagingSenderId: '954914179392',
    projectId: 'gpx-lab',
    storageBucket: 'gpx-lab.firebasestorage.app',
    iosClientId:
        '954914179392-kt91l3ca42ku0kkrej962m6lj8hmn3rk.apps.googleusercontent.com',
    iosBundleId: 'com.gabiuz.gpxlab',
  );
}
