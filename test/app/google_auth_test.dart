import 'dart:async';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gpx_lab/app/gpx_lab_app.dart';
import 'package:gpx_lab/port/auth_port.dart';
import 'package:gpx_lab/port/platform_io_port.dart';

import 'test_helpers.dart';

class _StubIoPort with NoOpHealthPortMixin, InMemoryRecentSessionsPortMixin {
  @override
  Future<PickedSourceFile?> pickSourceFile() async => null;

  @override
  Future<List<PickedSourceFile>> pickMultipleSourceFiles() async => const [];

  @override
  Future<bool> saveExportFile({
    required String suggestedFileName,
    required Uint8List bytes,
  }) async =>
      true;

  @override
  Future<void> shareExportFile({
    required String fileName,
    required Uint8List bytes,
  }) async {}

  @override
  Future<bool> isMapTilesAvailable() async => false;

  @override
  Future<void> copyToClipboard(String text) async {}

  @override
  Future<bool> launchExternalUrl(Uri url) async => true;

  @override
  Future<IncomingSourceBatch?> consumeInitialIncomingSources() async => null;

  @override
  Stream<IncomingSourceBatch> get incomingSourceBatches =>
      const Stream<IncomingSourceBatch>.empty();
}

class _FakeAuthPort implements AuthPort {
  _FakeAuthPort({
    AuthUser? initialUser,
    this.signInUser,
    this.signInError,
    this.cancelSignIn = false,
  }) : _currentUser = initialUser;

  final StreamController<AuthUser?> _controller =
      StreamController<AuthUser?>.broadcast();

  AuthUser? _currentUser;
  final AuthUser? signInUser;
  final Object? signInError;
  final bool cancelSignIn;
  int signInCalls = 0;
  int signOutCalls = 0;

  @override
  AuthUser? get currentUser => _currentUser;

  @override
  Stream<AuthUser?> get authStateChanges => _controller.stream;

  @override
  Future<AuthUser?> signInWithGoogle() async {
    signInCalls++;
    if (signInError != null) {
      throw signInError!;
    }
    if (cancelSignIn) {
      return null;
    }
    _currentUser = signInUser;
    _controller.add(_currentUser);
    return _currentUser;
  }

  @override
  Future<void> signOut() async {
    signOutCalls++;
    _currentUser = null;
    _controller.add(null);
  }

  Future<void> dispose() => _controller.close();
}

void main() {
  const sampleUser = AuthUser(
    uid: 'uid-123',
    email: 'runner@example.com',
    displayName: 'Alex Runner',
    emailVerified: true,
  );

  test('AuthUser derives label and initials from displayName or email', () {
    expect(sampleUser.label, 'Alex Runner');
    expect(sampleUser.initials, 'AR');

    const emailOnly = AuthUser(uid: 'u2', email: 'solo@example.com');
    expect(emailOnly.label, 'solo@example.com');
    expect(emailOnly.initials, 'SE');

    const minimal = AuthUser(uid: 'u3');
    expect(minimal.label, 'Google Account');
    expect(minimal.initials, 'G');
  });

  testWidgets('signs in with Google and signs out from the Account sheet', (
    tester,
  ) async {
    final authPort = _FakeAuthPort(signInUser: sampleUser);
    addTearDown(authPort.dispose);

    await tester.pumpWidget(
      GpxLabApp(
        platformIoPort: _StubIoPort(),
        authPort: authPort,
      ),
    );
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('account-button')), findsOneWidget);
    await tester.tap(find.byKey(const Key('account-button')));
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('google-sign-in-button')), findsOneWidget);
    expect(find.text('Continue with Google'), findsOneWidget);

    await tester.tap(find.byKey(const Key('google-sign-in-button')));
    await tester.pumpAndSettle();

    expect(authPort.signInCalls, 1);
    expect(find.byKey(const Key('signed-in-account-card')), findsOneWidget);
    expect(find.text('Alex Runner'), findsOneWidget);
    expect(find.text('runner@example.com'), findsOneWidget);
    expect(find.byKey(const Key('sign-out-button')), findsOneWidget);

    // Dismiss sheet and verify AppBar shows signed-in user initials badge.
    Navigator.of(tester.element(find.byKey(const Key('sign-out-button'))))
        .pop();
    await tester.pumpAndSettle();
    expect(find.text('AR'), findsOneWidget);

    // Reopen sheet and sign out.
    await tester.tap(find.byKey(const Key('account-button')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('sign-out-button')));
    await tester.pumpAndSettle();

    expect(authPort.signOutCalls, 1);
    expect(find.byKey(const Key('google-sign-in-button')), findsOneWidget);
    expect(find.byKey(const Key('signed-in-account-card')), findsNothing);
  });

  testWidgets('canceled Google Sign-In stays signed out without error banner', (
    tester,
  ) async {
    final authPort = _FakeAuthPort(cancelSignIn: true);
    addTearDown(authPort.dispose);

    await tester.pumpWidget(
      GpxLabApp(
        platformIoPort: _StubIoPort(),
        authPort: authPort,
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const Key('account-button')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('google-sign-in-button')));
    await tester.pumpAndSettle();

    expect(authPort.signInCalls, 1);
    expect(find.byKey(const Key('auth-error-banner')), findsNothing);
    expect(find.byKey(const Key('google-sign-in-button')), findsOneWidget);
  });

  testWidgets('surfaces clear error banner when Google Sign-In fails', (
    tester,
  ) async {
    final authPort = _FakeAuthPort(
      signInError: const AuthFailureException(
        'No internet connection. Connect to sign in with Google.',
        code: 'network-request-failed',
      ),
    );
    addTearDown(authPort.dispose);

    await tester.pumpWidget(
      GpxLabApp(
        platformIoPort: _StubIoPort(),
        authPort: authPort,
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const Key('account-button')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('google-sign-in-button')));
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('auth-error-banner')), findsOneWidget);
    expect(
      find.text('No internet connection. Connect to sign in with Google.'),
      findsOneWidget,
    );
  });

  testWidgets('Settings sheet includes Account section for Google Sign-In', (
    tester,
  ) async {
    final authPort = _FakeAuthPort(initialUser: sampleUser);
    addTearDown(authPort.dispose);

    await tester.pumpWidget(
      GpxLabApp(
        platformIoPort: _StubIoPort(),
        authPort: authPort,
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const Key('settings-button')));
    await tester.pumpAndSettle();

    expect(find.text('Settings'), findsOneWidget);
    expect(find.byKey(const Key('signed-in-account-card')), findsOneWidget);
    expect(find.text('Alex Runner'), findsOneWidget);
  });
}
