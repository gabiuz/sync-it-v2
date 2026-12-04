import 'package:firebase_core/firebase_core.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gpx_lab/firebase_options.dart';

void main() {
  group('DefaultFirebaseOptions', () {
    test('requireConfigured throws a clear StateError when apiKey is empty', () {
      const unconfigured = FirebaseOptions(
        apiKey: '',
        appId: '1:954914179392:android:8213dd0b338034e05312a5',
        messagingSenderId: '954914179392',
        projectId: 'gpx-lab',
      );

      expect(
        () => DefaultFirebaseOptions.requireConfigured(
          unconfigured,
          envVarName: DefaultFirebaseOptions.androidApiKeyEnv,
        ),
        throwsA(
          isA<StateError>().having(
            (e) => e.message,
            'message',
            allOf(
              contains('FIREBASE_ANDROID_API_KEY'),
              contains('--dart-define-from-file=.env'),
            ),
          ),
        ),
      );
    });

    test('requireConfigured returns options when apiKey is provided', () {
      const configured = FirebaseOptions(
        apiKey: 'injected-test-key',
        appId: '1:954914179392:ios:abc54a3baf3efb3f5312a5',
        messagingSenderId: '954914179392',
        projectId: 'gpx-lab',
      );

      final result = DefaultFirebaseOptions.requireConfigured(
        configured,
        envVarName: DefaultFirebaseOptions.iosApiKeyEnv,
      );

      expect(result, same(configured));
    });

    test('non-secret Firebase project metadata remains intact', () {
      expect(DefaultFirebaseOptions.android.projectId, 'gpx-lab');
      expect(DefaultFirebaseOptions.ios.projectId, 'gpx-lab');
      expect(DefaultFirebaseOptions.ios.iosBundleId, 'com.gabiuz.gpxlab');
      expect(DefaultFirebaseOptions.googleServerClientId, isNotEmpty);
    });
  });
}
