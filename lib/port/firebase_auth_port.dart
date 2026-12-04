import 'dart:async';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/foundation.dart';
import 'package:google_sign_in/google_sign_in.dart';

import '../firebase_options.dart';
import 'auth_port.dart';

/// Production [AuthPort] backed by Firebase Authentication and Google Sign-In.
class FirebaseAuthPort implements AuthPort {
  FirebaseAuthPort({
    FirebaseAuth? firebaseAuth,
    GoogleSignIn? googleSignIn,
    String? iosClientId,
    String? serverClientId,
    this.isHistoryGatingActive = true,
    Duration timeout = const Duration(seconds: 30),
  })  : _auth = firebaseAuth ?? FirebaseAuth.instance,
        _googleSignIn = googleSignIn ?? GoogleSignIn.instance,
        _iosClientId = iosClientId ?? DefaultFirebaseOptions.ios.iosClientId,
        _serverClientId =
            serverClientId ?? DefaultFirebaseOptions.googleServerClientId,
        _timeout = timeout;

  /// Returns a [FirebaseAuthPort] when Firebase is initialized, or a safe
  /// [StubAuthPort] in isolated test environments where `Firebase.initializeApp`
  /// has not been called.
  static AuthPort createDefault() {
    if (Firebase.apps.isEmpty) {
      return const StubAuthPort();
    }
    return FirebaseAuthPort();
  }

  final FirebaseAuth _auth;
  final GoogleSignIn _googleSignIn;
  final String? _iosClientId;
  final String? _serverClientId;
  final Duration _timeout;

  @override
  final bool isHistoryGatingActive;

  Future<void>? _googleInitFuture;

  Future<void> _ensureGoogleSignInInitialized() {
    if (kIsWeb) return Future<void>.value();
    final existing = _googleInitFuture;
    if (existing != null) return existing;
    final future = _googleSignIn
        .initialize(
          clientId: defaultTargetPlatform == TargetPlatform.iOS ||
                  defaultTargetPlatform == TargetPlatform.macOS
              ? _iosClientId
              : null,
          serverClientId: _serverClientId,
        )
        .timeout(_timeout);
    _googleInitFuture = future;
    future.then(
      (_) {},
      onError: (Object _) {
        if (identical(_googleInitFuture, future)) {
          _googleInitFuture = null;
        }
      },
    );
    return future;
  }

  static AuthState _mapState(User? user) {
    if (user == null) return const AuthState.guest();
    return AuthState.signedIn(
      AuthAccount(
        id: user.uid,
        email: user.email,
        displayName: user.displayName,
      ),
    );
  }

  @override
  AuthState get currentState => _mapState(_auth.currentUser);

  @override
  Stream<AuthState> get authStateChanges =>
      _auth.authStateChanges().map(_mapState);

  @override
  Future<AuthSignInResult> signIn() async {
    try {
      if (kIsWeb) {
        final credential = await _auth.signInWithPopup(GoogleAuthProvider());
        if (credential.user == null) {
          return const AuthSignInResult(
            outcome: AuthSignInOutcome.failed,
            message: 'Google Sign-In did not return a user account.',
          );
        }
        return const AuthSignInResult(outcome: AuthSignInOutcome.signedIn);
      }

      await _ensureGoogleSignInInitialized();
      final googleUser = await _googleSignIn.authenticate();
      final idToken = googleUser.authentication.idToken;
      if (idToken == null || idToken.isEmpty) {
        return const AuthSignInResult(
          outcome: AuthSignInOutcome.failed,
          message:
              'Google Sign-In did not return an ID token. Please try again.',
        );
      }

      final credential = GoogleAuthProvider.credential(idToken: idToken);
      final userCredential =
          await _auth.signInWithCredential(credential).timeout(_timeout);
      if (userCredential.user == null) {
        return const AuthSignInResult(
          outcome: AuthSignInOutcome.failed,
          message: 'Google Sign-In did not return a user account.',
        );
      }
      return const AuthSignInResult(outcome: AuthSignInOutcome.signedIn);
    } on TimeoutException {
      return const AuthSignInResult(
        outcome: AuthSignInOutcome.failed,
        message: 'Sign-in timed out. Please check your connection and try again.',
      );
    } on GoogleSignInException catch (e) {
      if (e.code == GoogleSignInExceptionCode.canceled) {
        return const AuthSignInResult(outcome: AuthSignInOutcome.cancelled);
      }
      return AuthSignInResult(
        outcome: AuthSignInOutcome.failed,
        message: _mapGoogleSignInError(e),
      );
    } on FirebaseAuthException catch (e) {
      if (e.code == 'popup-closed-by-user' ||
          e.code == 'cancelled-popup-request') {
        return const AuthSignInResult(outcome: AuthSignInOutcome.cancelled);
      }
      return AuthSignInResult(
        outcome: AuthSignInOutcome.failed,
        message: _mapFirebaseAuthError(e),
      );
    } catch (e) {
      return AuthSignInResult(
        outcome: AuthSignInOutcome.failed,
        message: 'Google Sign-In failed: $e',
      );
    }
  }

  @override
  Future<void> signOut() async {
    if (!kIsWeb) {
      try {
        await _ensureGoogleSignInInitialized();
        await _googleSignIn.signOut().timeout(_timeout);
      } catch (e) {
        debugPrint('Google Sign-In signOut failed: ${e.runtimeType}');
      }
    }
    await _auth.signOut().timeout(_timeout);
  }

  static String _mapGoogleSignInError(GoogleSignInException e) {
    switch (e.code) {
      case GoogleSignInExceptionCode.clientConfigurationError:
        return 'Google Sign-In is not fully configured for this build. '
            'Check your OAuth client ID and Android SHA-1 fingerprint.';
      case GoogleSignInExceptionCode.interrupted:
        return 'Google Sign-In was interrupted. Please try again.';
      default:
        final description = e.description?.trim();
        if (description != null && description.isNotEmpty) {
          return 'Google Sign-In failed: $description';
        }
        return 'Google Sign-In failed. Please check your connection and try again.';
    }
  }

  static String _mapFirebaseAuthError(FirebaseAuthException e) {
    switch (e.code) {
      case 'network-request-failed':
        return 'No internet connection. Connect to sign in with Google.';
      case 'account-exists-with-different-credential':
        return 'An account already exists with the same email using a different sign-in method.';
      case 'user-disabled':
        return 'This account has been disabled.';
      case 'invalid-credential':
        return 'Your Google credentials could not be verified. Please try again.';
      case 'unauthorized-domain':
        return 'This domain is not authorized for Google Sign-In in Firebase Console.';
      default:
        return e.message ?? 'Authentication failed (${e.code}).';
    }
  }
}
