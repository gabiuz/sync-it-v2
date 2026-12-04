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
    AuthState initialState = const AuthState.guest(),
    this.signInAccount,
    this.signInResult,
  }) : _currentState = initialState;

  final StreamController<AuthState> _controller =
      StreamController<AuthState>.broadcast();

  AuthState _currentState;
  final AuthAccount? signInAccount;
  final AuthSignInResult? signInResult;
  int signInCalls = 0;
  int signOutCalls = 0;

  @override
  bool get isHistoryGatingActive => true;

  @override
  AuthState get currentState => _currentState;

  @override
  Stream<AuthState> get authStateChanges => _controller.stream;

  @override
  Future<AuthSignInResult> signIn() async {
    signInCalls++;
    if (signInResult != null) {
      return signInResult!;
    }
    final account = signInAccount;
    if (account == null) {
      return const AuthSignInResult(outcome: AuthSignInOutcome.cancelled);
    }
    _currentState = AuthState.signedIn(account);
    _controller.add(_currentState);
    return const AuthSignInResult(outcome: AuthSignInOutcome.signedIn);
  }

  @override
  Future<void> signOut() async {
    signOutCalls++;
    _currentState = const AuthState.guest();
    _controller.add(_currentState);
  }

  Future<void> dispose() => _controller.close();
}

void main() {
  const sampleAccount = AuthAccount(
    id: 'uid-123',
    email: 'runner@example.com',
    displayName: 'Alex Runner',
  );

  test('AuthAccount derives label and initials from displayName or email', () {
    expect(sampleAccount.label, 'Alex Runner');
    expect(sampleAccount.initials, 'AR');

    const emailOnly = AuthAccount(id: 'u2', email: 'solo@example.com');
    expect(emailOnly.label, 'solo@example.com');
    expect(emailOnly.initials, 'SE');

    const minimal = AuthAccount(id: 'u3');
    expect(minimal.label, 'GPX Lab Account');
    expect(minimal.initials, 'G');
  });

  testWidgets('signs in with Google and signs out from the Account sheet', (
    tester,
  ) async {
    final authPort = _FakeAuthPort(signInAccount: sampleAccount);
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

    // Dismiss sheet and verify AppBar shows signed-in account initials badge.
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

  testWidgets('canceled Google Sign-In stays in Guest Mode without error', (
    tester,
  ) async {
    final authPort = _FakeAuthPort(
      signInResult: const AuthSignInResult(outcome: AuthSignInOutcome.cancelled),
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

    expect(authPort.signInCalls, 1);
    expect(find.byKey(const Key('auth-error-banner')), findsNothing);
    expect(find.byKey(const Key('google-sign-in-button')), findsOneWidget);
  });

  testWidgets('surfaces clear error banner when Google Sign-In fails', (
    tester,
  ) async {
    final authPort = _FakeAuthPort(
      signInResult: const AuthSignInResult(
        outcome: AuthSignInOutcome.failed,
        message: 'No internet connection. Connect to sign in with Google.',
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
    final authPort = _FakeAuthPort(
      initialState: const AuthState.signedIn(sampleAccount),
    );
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
