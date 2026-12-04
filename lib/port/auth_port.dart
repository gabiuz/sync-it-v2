/// Authentication status for the optional **GPX Lab** account seam.
enum AuthStatus { guest, signedIn }

/// Minimal account identity exposed when signed in through [AuthPort].
class AuthAccount {
  const AuthAccount({
    required this.id,
    this.email,
    this.displayName,
  });

  final String id;
  final String? email;
  final String? displayName;

  /// Human-friendly display label, falling back to email or a generic label.
  String get label {
    final name = displayName?.trim();
    if (name != null && name.isNotEmpty) return name;
    final mail = email?.trim();
    if (mail != null && mail.isNotEmpty) return mail;
    return 'GPX Lab Account';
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
}

/// Immutable authentication state exposed by [AuthPort].
class AuthState {
  const AuthState({
    required this.status,
    this.account,
  });

  const AuthState.guest()
      : status = AuthStatus.guest,
        account = null;

  const AuthState.signedIn(AuthAccount this.account)
      : status = AuthStatus.signedIn;

  final AuthStatus status;
  final AuthAccount? account;

  bool get isSignedIn => status == AuthStatus.signedIn && account != null;
}

/// Outcome of an interactive [AuthPort.signIn] attempt.
enum AuthSignInOutcome { signedIn, cancelled, unavailable, failed }

/// Result returned by [AuthPort.signIn].
class AuthSignInResult {
  const AuthSignInResult({
    required this.outcome,
    this.message,
  });

  final AuthSignInOutcome outcome;
  final String? message;
}

/// Pure-Dart integration port for optional **GPX Lab** authentication.
abstract interface class AuthPort {
  AuthState get currentState;

  /// Broadcasts authentication state transitions.
  ///
  /// Implementations must emit every sign-in, sign-out, and account-change
  /// transition so shell state stays synchronized with [currentState].
  Stream<AuthState> get authStateChanges;

  /// Whether account gating is currently enforced for cloud/history features.
  bool get isHistoryGatingActive;

  Future<AuthSignInResult> signIn();

  /// Signs out of the active account session and returns to Guest Mode.
  Future<void> signOut();
}

/// Default offline-first [AuthPort] implementation used before a real auth
/// provider is wired into `GpxLabApp`.
class StubAuthPort implements AuthPort {
  const StubAuthPort();

  @override
  AuthState get currentState => const AuthState.guest();

  @override
  Stream<AuthState> get authStateChanges => const Stream<AuthState>.empty();

  @override
  bool get isHistoryGatingActive => false;

  @override
  Future<AuthSignInResult> signIn() async => const AuthSignInResult(
        outcome: AuthSignInOutcome.unavailable,
        message:
            'GPX Lab Account sign-in is coming soon. You can continue offline in Guest Mode for now.',
      );

  @override
  Future<void> signOut() async {}
}
