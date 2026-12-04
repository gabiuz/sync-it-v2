// File generated from Firebase CLI config for project `gpx-lab`.
// ignore_for_file: type=lint
import 'package:firebase_core/firebase_core.dart' show FirebaseOptions;
import 'package:flutter/foundation.dart'
    show defaultTargetPlatform, kIsWeb, TargetPlatform;

/// Default [FirebaseOptions] for use with your Firebase apps.
///
/// Example:
/// ```dart
/// import 'firebase_options.dart';
/// // ...
/// await Firebase.initializeApp(
///   options: DefaultFirebaseOptions.currentPlatform,
/// );
/// ```
class DefaultFirebaseOptions {
  static FirebaseOptions get currentPlatform {
    if (kIsWeb) {
      throw UnsupportedError(
        'DefaultFirebaseOptions have not been configured for web - '
        'you can reconfigure this by running the FlutterFire CLI again.',
      );
    }
    switch (defaultTargetPlatform) {
      case TargetPlatform.android:
        return android;
      case TargetPlatform.iOS:
        return ios;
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

  static const FirebaseOptions android = FirebaseOptions(
    apiKey: 'AIzaSyCn_VmI2Sb-cat-siZZdls_wa2JEBB4kZQ',
    appId: '1:954914179392:android:8213dd0b338034e05312a5',
    messagingSenderId: '954914179392',
    projectId: 'gpx-lab',
    storageBucket: 'gpx-lab.firebasestorage.app',
  );

  static const String googleServerClientId =
      '954914179392-jp9vf11e88o4f3kuc00f0muiqn96fmt2.apps.googleusercontent.com';

  static const FirebaseOptions ios = FirebaseOptions(
    apiKey: 'AIzaSyD5tMEeRwDyt--mFVUBc6kMD2G1ud7JhVI',
    appId: '1:954914179392:ios:abc54a3baf3efb3f5312a5',
    messagingSenderId: '954914179392',
    projectId: 'gpx-lab',
    storageBucket: 'gpx-lab.firebasestorage.app',
    iosClientId:
        '954914179392-kt91l3ca42ku0kkrej962m6lj8hmn3rk.apps.googleusercontent.com',
    iosBundleId: 'com.gabiuz.gpxlab',
  );
}
