import 'package:flutter/material.dart';

import '../port/auth_port.dart';

/// Shows the Account bottom sheet for signing in with Google or managing the
/// active GPX Lab Account session.
Future<void> showAccountSheet(
  BuildContext context, {
  required AuthPort authPort,
}) {
  return showModalBottomSheet<void>(
    context: context,
    showDragHandle: true,
    isScrollControlled: true,
    useSafeArea: true,
    builder: (sheetContext) {
      return SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 4, 20, 24),
          child: AccountSection(authPort: authPort),
        ),
      );
    },
  );
}

/// Reusable Account panel displaying Google Sign-In when in Guest Mode and
/// account details + Sign Out when signed in.
class AccountSection extends StatefulWidget {
  const AccountSection({
    super.key,
    required this.authPort,
    this.compact = false,
  });

  final AuthPort authPort;
  final bool compact;

  @override
  State<AccountSection> createState() => _AccountSectionState();
}

class _AccountSectionState extends State<AccountSection> {
  bool _isBusy = false;
  String? _errorMessage;

  Future<void> _signInWithGoogle() async {
    if (_isBusy) return;
    setState(() {
      _isBusy = true;
      _errorMessage = null;
    });
    try {
      final result = await widget.authPort.signIn().timeout(
        const Duration(seconds: 35),
      );
      if (!mounted) return;
      if (result.outcome == AuthSignInOutcome.failed ||
          result.outcome == AuthSignInOutcome.unavailable) {
        setState(() {
          _errorMessage = result.message ?? 'Google Sign-In failed.';
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() => _errorMessage = 'Google Sign-In failed: $e');
      }
    } finally {
      if (mounted) {
        setState(() => _isBusy = false);
      }
    }
  }

  Future<void> _signOut() async {
    if (_isBusy) return;
    setState(() {
      _isBusy = true;
      _errorMessage = null;
    });
    try {
      await widget.authPort.signOut().timeout(const Duration(seconds: 35));
    } catch (e) {
      if (mounted) {
        setState(() => _errorMessage = 'Sign-out failed: $e');
      }
    } finally {
      if (mounted) {
        setState(() => _isBusy = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;

    return StreamBuilder<AuthState>(
      stream: widget.authPort.authStateChanges,
      initialData: widget.authPort.currentState,
      builder: (context, snapshot) {
        final authState = snapshot.data ?? const AuthState.guest();
        final account = authState.account;
        return Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              'Account',
              style: widget.compact
                  ? theme.textTheme.titleSmall
                  : theme.textTheme.titleLarge,
            ),
            const SizedBox(height: 8),
            if (_errorMessage != null) ...[
              Container(
                key: const Key('auth-error-banner'),
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: colors.errorContainer,
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Icon(
                      Icons.error_outline,
                      size: 18,
                      color: colors.onErrorContainer,
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        _errorMessage!,
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: colors.onErrorContainer,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 12),
            ],
            if (!authState.isSignedIn || account == null)
              _buildSignedOutCard(context, theme, colors)
            else
              _buildSignedInCard(context, theme, colors, account),
          ],
        );
      },
    );
  }

  Widget _buildSignedOutCard(
    BuildContext context,
    ThemeData theme,
    ColorScheme colors,
  ) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: colors.surfaceContainerLow,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: colors.outlineVariant),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            'Sign in with Google to unlock Activity History and connect your GPX Lab Account. Offline file editing always works in Guest Mode.',
            style: theme.textTheme.bodySmall?.copyWith(
              color: colors.onSurfaceVariant,
            ),
          ),
          const SizedBox(height: 14),
          FilledButton.icon(
            key: const Key('google-sign-in-button'),
            onPressed: _isBusy ? null : _signInWithGoogle,
            icon: _isBusy
                ? SizedBox(
                    width: 18,
                    height: 18,
                    child: CircularProgressIndicator(
                      strokeWidth: 2,
                      color: colors.onPrimary,
                    ),
                  )
                : const _GoogleBadge(),
            label: Text(_isBusy ? 'Signing in…' : 'Continue with Google'),
          ),
        ],
      ),
    );
  }

  Widget _buildSignedInCard(
    BuildContext context,
    ThemeData theme,
    ColorScheme colors,
    AuthAccount account,
  ) {
    return Container(
      key: const Key('signed-in-account-card'),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: colors.surfaceContainerLow,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: colors.outlineVariant),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              CircleAvatar(
                radius: 22,
                backgroundColor: colors.primaryContainer,
                foregroundColor: colors.onPrimaryContainer,
                child: Text(
                  account.initials,
                  style: theme.textTheme.titleSmall?.copyWith(
                    color: colors.onPrimaryContainer,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      account.label,
                      style: theme.textTheme.titleSmall?.copyWith(
                        fontWeight: FontWeight.w600,
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    if (account.email != null &&
                        account.email!.trim().isNotEmpty &&
                        account.email != account.label)
                      Text(
                        account.email!,
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: colors.onSurfaceVariant,
                        ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                  ],
                ),
              ),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                decoration: BoxDecoration(
                  color: colors.primaryContainer,
                  borderRadius: BorderRadius.circular(999),
                ),
                child: Text(
                  'Google',
                  style: theme.textTheme.labelSmall?.copyWith(
                    color: colors.onPrimaryContainer,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
          OutlinedButton.icon(
            key: const Key('sign-out-button'),
            onPressed: _isBusy ? null : _signOut,
            icon: _isBusy
                ? const SizedBox(
                    width: 16,
                    height: 16,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : const Icon(Icons.logout_rounded, size: 18),
            label: Text(_isBusy ? 'Signing out…' : 'Sign Out'),
          ),
        ],
      ),
    );
  }
}

class _GoogleBadge extends StatelessWidget {
  const _GoogleBadge();

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Container(
      width: 20,
      height: 20,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: colors.onPrimary,
        shape: BoxShape.circle,
      ),
      child: Text(
        'G',
        style: TextStyle(
          color: colors.primary,
          fontSize: 13,
          fontWeight: FontWeight.w800,
          height: 1,
        ),
      ),
    );
  }
}
