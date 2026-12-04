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
}
