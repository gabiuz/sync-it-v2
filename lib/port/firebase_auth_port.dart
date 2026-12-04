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
  })  : _auth = firebaseAuth ?? FirebaseAuth.instance,
        _googleSignIn = googleSignIn ?? GoogleSignIn.instance,
        _iosClientId = iosClientId ?? DefaultFirebaseOptions.ios.iosClientId,
        _serverClientId =
            serverClientId ?? DefaultFirebaseOptions.googleServerClientId;

  /// Returns a [FirebaseAuthPort] when Firebase is initialized, or a safe
  /// [NoOpAuthPort] in test environments where `Firebase.initializeApp` has
  /// not been called.
  static AuthPort createDefault() {
    if (Firebase.apps.isEmpty) {
      return const NoOpAuthPort();
    }
    return FirebaseAuthPort();
  }

  final FirebaseAuth _auth;
  final GoogleSignIn _googleSignIn;
  final String? _iosClientId;
  final String? _serverClientId;

  Future<void>? _googleInitFuture;

  Future<void> _ensureGoogleSignInInitialized() {
    if (kIsWeb) return Future<void>.value();
    return _googleInitFuture ??= _googleSignIn.initialize(
      clientId: defaultTargetPlatform == TargetPlatform.iOS ||
              defaultTargetPlatform == TargetPlatform.macOS
          ? _iosClientId
          : null,
      serverClientId: _serverClientId,
    );
  }

  static AuthUser? _mapUser(User? user) {
    if (user == null) return null;
    return AuthUser(
      uid: user.uid,
      email: user.email,
      displayName: user.displayName,
      photoUrl: user.photoURL,
      emailVerified: user.emailVerified,
    );
  }

  @override
  AuthUser? get currentUser => _mapUser(_auth.currentUser);

  @override
  Stream<AuthUser?> get authStateChanges =>
      _auth.authStateChanges().map(_mapUser);

  @override
  Future<AuthUser?> signInWithGoogle() async {
    try {
      if (kIsWeb) {
        final credential = await _auth.signInWithPopup(GoogleAuthProvider());
        return _mapUser(credential.user);
      }

      await _ensureGoogleSignInInitialized();
      final googleUser = await _googleSignIn.authenticate();
      final idToken = googleUser.authentication.idToken;
      if (idToken == null || idToken.isEmpty) {
        throw const AuthFailureException(
          'Google Sign-In did not return an ID token. Please try again.',
          code: 'missing-id-token',
        );
      }

      final credential = GoogleAuthProvider.credential(idToken: idToken);
      final userCredential = await _auth.signInWithCredential(credential);
      return _mapUser(userCredential.user);
    } on GoogleSignInException catch (e) {
      if (e.code == GoogleSignInExceptionCode.canceled) {
        return null;
      }
      throw AuthFailureException(
        _mapGoogleSignInError(e),
        code: e.code.name,
      );
    } on FirebaseAuthException catch (e) {
      if (e.code == 'popup-closed-by-user' ||
          e.code == 'cancelled-popup-request') {
        return null;
      }
      throw AuthFailureException(
        _mapFirebaseAuthError(e),
        code: e.code,
      );
    } on AuthFailureException {
      rethrow;
    } catch (e) {
      throw AuthFailureException('Google Sign-In failed: $e');
    }
  }

  @override
  Future<void> signOut() async {
    try {
      if (!kIsWeb) {
        await _ensureGoogleSignInInitialized();
        await _googleSignIn.signOut();
      }
      await _auth.signOut();
    } on FirebaseAuthException catch (e) {
      throw AuthFailureException(_mapFirebaseAuthError(e), code: e.code);
    } catch (e) {
      throw AuthFailureException('Sign-out failed: $e');
    }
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
