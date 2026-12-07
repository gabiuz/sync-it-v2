import 'dart:async';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_sign_in/google_sign_in.dart';
import 'package:gpx_lab/port/auth_port.dart';
import 'package:gpx_lab/port/firebase_auth_port.dart';

class _FakeGoogleSignInAuthentication extends Fake
    implements GoogleSignInAuthentication {
  _FakeGoogleSignInAuthentication(this.idToken);

  @override
  final String? idToken;
}

class _FakeGoogleSignInAccount extends Fake implements GoogleSignInAccount {
  _FakeGoogleSignInAccount(this._idToken);

  final String? _idToken;

  @override
  GoogleSignInAuthentication get authentication =>
      _FakeGoogleSignInAuthentication(_idToken);
}

class _FakeGoogleSignIn extends Fake implements GoogleSignIn {
  int initializeCalls = 0;
  int signOutCalls = 0;
  Future<void> Function(int attempt)? onInitialize;
  Future<GoogleSignInAccount> Function()? onAuthenticate;
  Future<void> Function()? onSignOut;

  @override
  Future<void> initialize({
    String? clientId,
    String? serverClientId,
    String? nonce,
    String? hostedDomain,
  }) {
    initializeCalls++;
    final handler = onInitialize;
    if (handler != null) {
      return handler(initializeCalls);
    }
    return Future<void>.value();
  }

  @override
  Future<GoogleSignInAccount> authenticate({
    List<String> scopeHint = const <String>[],
  }) {
    final handler = onAuthenticate;
    if (handler != null) {
      return handler();
    }
    return Future<GoogleSignInAccount>.value(
      _FakeGoogleSignInAccount('fake-id-token'),
    );
  }

  @override
  Future<void> signOut() {
    signOutCalls++;
    final handler = onSignOut;
    if (handler != null) {
      return handler();
    }
    return Future<void>.value();
  }
}

class _FakeUser extends Fake implements User {
  _FakeUser({required this.uid, this.email});

  @override
  final String uid;

  @override
  final String? email;
}

class _FakeUserCredential extends Fake implements UserCredential {
  _FakeUserCredential(this.user);

  @override
  final User? user;
}

class _FakeFirebaseAuth extends Fake implements FirebaseAuth {
  int signInCalls = 0;
  int signOutCalls = 0;
  Future<UserCredential> Function(AuthCredential credential)? onSignIn;
  Future<void> Function()? onSignOut;

  @override
  User? get currentUser => null;

  @override
  Stream<User?> authStateChanges() => const Stream<User?>.empty();

  @override
  Future<UserCredential> signInWithCredential(AuthCredential credential) {
    signInCalls++;
    final handler = onSignIn;
    if (handler != null) {
      return handler(credential);
    }
    return Future<UserCredential>.value(
      _FakeUserCredential(_FakeUser(uid: 'u1', email: 'a@example.com')),
    );
  }

  @override
  Future<void> signOut() {
    signOutCalls++;
    final handler = onSignOut;
    if (handler != null) {
      return handler();
    }
    return Future<void>.value();
  }
}

void main() {
  group('FirebaseAuthPort resilience and timeouts', () {
    test(
      'clears cached initialization future after transient failure so retry succeeds',
      () async {
        final fakeGoogle = _FakeGoogleSignIn()
          ..onInitialize = (attempt) async {
            if (attempt == 1) {
              throw StateError('Transient Play Services init failure');
            }
          };
        final fakeAuth = _FakeFirebaseAuth();
        final port = FirebaseAuthPort(
          firebaseAuth: fakeAuth,
          googleSignIn: fakeGoogle,
          timeout: const Duration(milliseconds: 50),
        );

        final first = await port.signIn();
        expect(first.outcome, AuthSignInOutcome.failed);
        expect(fakeGoogle.initializeCalls, 1);
        expect(fakeAuth.signInCalls, 0);

        // Retry must re-invoke initialize() rather than rethrowing cached error.
        final second = await port.signIn();
        expect(second.outcome, AuthSignInOutcome.signedIn);
        expect(fakeGoogle.initializeCalls, 2);
        expect(fakeAuth.signInCalls, 1);
      },
    );

    test(
      'times out stalled GoogleSignIn.initialize and recovers on retry',
      () async {
        final neverCompletes = Completer<void>();
        final fakeGoogle = _FakeGoogleSignIn()
          ..onInitialize = (attempt) {
            if (attempt == 1) return neverCompletes.future;
            return Future<void>.value();
          };
        final fakeAuth = _FakeFirebaseAuth();
        final port = FirebaseAuthPort(
          firebaseAuth: fakeAuth,
          googleSignIn: fakeGoogle,
          timeout: const Duration(milliseconds: 25),
        );

        final first = await port.signIn();
        expect(first.outcome, AuthSignInOutcome.failed);
        expect(first.message, contains('timed out'));
        expect(fakeGoogle.initializeCalls, 1);

        final second = await port.signIn();
        expect(second.outcome, AuthSignInOutcome.signedIn);
        expect(fakeGoogle.initializeCalls, 2);
      },
    );

    test(
      'times out stalled FirebaseAuth.signInWithCredential cleanly',
      () async {
        final neverCompletes = Completer<UserCredential>();
        final fakeGoogle = _FakeGoogleSignIn();
        final fakeAuth = _FakeFirebaseAuth()
          ..onSignIn = (_) => neverCompletes.future;
        final port = FirebaseAuthPort(
          firebaseAuth: fakeAuth,
          googleSignIn: fakeGoogle,
          timeout: const Duration(milliseconds: 25),
        );

        final result = await port.signIn();
        expect(result.outcome, AuthSignInOutcome.failed);
        expect(result.message, contains('timed out'));
      },
    );

    test(
      'signOut still signs out of Firebase Auth if GoogleSignIn.signOut fails or times out',
      () async {
        final fakeGoogle = _FakeGoogleSignIn()
          ..onSignOut = () async {
            throw StateError('Play Services offline');
          };
        final fakeAuth = _FakeFirebaseAuth();
        final port = FirebaseAuthPort(
          firebaseAuth: fakeAuth,
          googleSignIn: fakeGoogle,
          timeout: const Duration(milliseconds: 25),
        );

        await port.signOut();
        expect(fakeGoogle.signOutCalls, 1);
        expect(fakeAuth.signOutCalls, 1);
      },
    );

    test(
      'signOut times out stalled GoogleSignIn.signOut and still signs out of Firebase Auth',
      () async {
        final fakeGoogle = _FakeGoogleSignIn()
          ..onSignOut = () => Completer<void>().future;
        final fakeAuth = _FakeFirebaseAuth();
        final port = FirebaseAuthPort(
          firebaseAuth: fakeAuth,
          googleSignIn: fakeGoogle,
          timeout: const Duration(milliseconds: 50),
        );

        final sw = Stopwatch()..start();
        await port.signOut();
        sw.stop();

        expect(sw.elapsed, lessThan(const Duration(seconds: 1)));
        expect(fakeGoogle.signOutCalls, 1);
        expect(fakeAuth.signOutCalls, 1);
      },
    );
  });
}
