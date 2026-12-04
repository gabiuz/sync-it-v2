import 'package:flutter/foundation.dart';

/// Authenticated user identity surfaced to the GPX Lab UI layer.
@immutable
class AuthUser {
  const AuthUser({
    required this.uid,
    this.email,
    this.displayName,
    this.photoUrl,
    this.emailVerified = false,
  });

  final String uid;
  final String? email;
  final String? displayName;
  final String? photoUrl;
  final bool emailVerified;

  /// Human-friendly display label, falling back to email or a generic label.
  String get label {
    final name = displayName?.trim();
    if (name != null && name.isNotEmpty) return name;
    final mail = email?.trim();
    if (mail != null && mail.isNotEmpty) return mail;
    return 'Google Account';
  }

  /// Up to two uppercase initials for compact avatar badges.
  String get initials {
    final source = (displayName?.trim().isNotEmpty == true)
        ? displayName!.trim()
        : (email?.trim().isNotEmpty == true ? email!.trim() : 'G');
    final parts = source
        .split(RegExp(r'[\s@._-]+'))
        .where((part) => part.isNotEmpty)
        .toList();
    if (parts.isEmpty) return 'G';
    if (parts.length == 1) {
      return parts.first.substring(0, 1).toUpperCase();
    }
    return '${parts.first[0]}${parts[1][0]}'.toUpperCase();
  }

  @override
  bool operator ==(Object other) {
    return identical(this, other) ||
        other is AuthUser &&
            other.uid == uid &&
            other.email == email &&
            other.displayName == displayName &&
            other.photoUrl == photoUrl &&
            other.emailVerified == emailVerified;
  }

  @override
  int get hashCode =>
      Object.hash(uid, email, displayName, photoUrl, emailVerified);
}

/// User-facing failure raised by authentication operations.
class AuthFailureException implements Exception {
  const AuthFailureException(this.message, {this.code});

  final String message;
  final String? code;

  @override
  String toString() => message;
}

/// Port encapsulating user authentication (Firebase Auth + Google Sign-In).
abstract interface class AuthPort {
  /// Currently signed-in user, or `null` when signed out.
  AuthUser? get currentUser;

  /// Emits whenever authentication state changes.
  Stream<AuthUser?> get authStateChanges;

  /// Starts interactive Google Sign-In.
  ///
  /// Returns the signed-in [AuthUser], or `null` if the user canceled.
  /// Throws [AuthFailureException] on authentication errors.
  Future<AuthUser?> signInWithGoogle();

  /// Signs out of Firebase Authentication and any cached Google session.
  Future<void> signOut();
}

/// Safe fallback [AuthPort] used when Firebase is not initialized (e.g., in
/// isolated unit/widget tests that do not inject a custom [AuthPort]).
class NoOpAuthPort implements AuthPort {
  const NoOpAuthPort();

  @override
  AuthUser? get currentUser => null;

  @override
  Stream<AuthUser?> get authStateChanges => const Stream<AuthUser?>.empty();

  @override
  Future<AuthUser?> signInWithGoogle() async {
    throw const AuthFailureException(
      'Firebase Authentication is not initialized in this environment.',
      code: 'not-initialized',
    );
  }

  @override
  Future<void> signOut() async {}
}
