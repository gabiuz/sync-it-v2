import 'dart:async';

import 'package:flutter/material.dart';

import '../core/app_preferences.dart';
import '../core/health_workout.dart';
import '../port/auth_port.dart';
import '../port/platform_io_port.dart';
import 'gpx_lab_theme.dart';
import 'onboarding_visuals.dart';

enum _OnboardingStepId {
  welcome,
  unitsAndTheme,
  healthAccess,
  account,
}

/// Adaptive multi-step onboarding wizard for **GPX Lab**.
///
/// Guides athletes through core offline capabilities, unit/theme preferences,
/// optional on-device Health permissions (skipped when [includeHealthStep] is
/// false), and optional GPX Lab Account sign-in with full Guest Mode support.
class OnboardingScreen extends StatefulWidget {
  const OnboardingScreen({
    super.key,
    required this.platformIoPort,
    required this.authPort,
    required this.unitSystem,
    required this.themeMode,
    required this.includeHealthStep,
    this.initialHealthConnected = false,
    this.isReplay = false,
    this.visuals = const OnboardingVisuals(),
    required this.onUnitSystemChanged,
    required this.onThemeModeChanged,
    this.onHealthConnected,
    required this.onComplete,
    required this.onSkip,
  });

  final PlatformIoPort platformIoPort;
  final AuthPort authPort;
  final UnitSystem unitSystem;
  final ThemeMode themeMode;
  final bool includeHealthStep;
  final bool initialHealthConnected;
  final bool isReplay;
  final OnboardingVisuals visuals;
  final ValueChanged<UnitSystem> onUnitSystemChanged;
  final ValueChanged<ThemeMode> onThemeModeChanged;
  final VoidCallback? onHealthConnected;
  final VoidCallback onComplete;
  final VoidCallback onSkip;

  @override
  State<OnboardingScreen> createState() => _OnboardingScreenState();
}

class _OnboardingScreenState extends State<OnboardingScreen> {
  int _currentIndex = 0;
  late UnitSystem _unitSystem;
  late ThemeMode _themeMode;
  late bool _healthConnected;
  bool _isConnectingHealth = false;
  String? _healthStatusMessage;

  late AuthState _authState;
  StreamSubscription<AuthState>? _authSubscription;
  bool _isSigningIn = false;
  String? _accountStatusMessage;
  bool _accountStatusIsError = false;

  List<_OnboardingStepId> get _steps => [
        _OnboardingStepId.welcome,
        _OnboardingStepId.unitsAndTheme,
        if (widget.includeHealthStep) _OnboardingStepId.healthAccess,
        _OnboardingStepId.account,
      ];

  @override
  void initState() {
    super.initState();
    _unitSystem = widget.unitSystem;
    _themeMode = widget.themeMode;
    _healthConnected = widget.initialHealthConnected;
    _subscribeToAuth(widget.authPort);
  }

  @override
  void didUpdateWidget(covariant OnboardingScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.unitSystem != widget.unitSystem) {
      _unitSystem = widget.unitSystem;
    }
    if (oldWidget.themeMode != widget.themeMode) {
      _themeMode = widget.themeMode;
    }
    if (oldWidget.initialHealthConnected != widget.initialHealthConnected) {
      _healthConnected = widget.initialHealthConnected;
    }
    if (oldWidget.authPort != widget.authPort) {
      _authSubscription?.cancel();
      _accountStatusMessage = null;
      _accountStatusIsError = false;
      _subscribeToAuth(widget.authPort);
    }
    final maxIndex = _steps.length - 1;
    if (_currentIndex > maxIndex) {
      _currentIndex = maxIndex;
    }
  }

  @override
  void dispose() {
    _authSubscription?.cancel();
    super.dispose();
  }

  void _subscribeToAuth(AuthPort authPort) {
    _authState = authPort.currentState;
    _authSubscription = authPort.authStateChanges.listen(
      (nextState) {
        if (!mounted) return;
        setState(() {
          _authState = nextState;
          if (nextState.isSignedIn) {
            _accountStatusMessage = null;
            _accountStatusIsError = false;
          }
        });
      },
      onError: (Object e) =>
          debugPrint('Onboarding auth stream error: ${e.runtimeType}'),
    );
  }

  void _goBack() {
    if (_currentIndex <= 0) return;
    setState(() => _currentIndex--);
  }

  void _goNextOrComplete() {
    final steps = _steps;
    if (_currentIndex >= steps.length - 1) {
      widget.onComplete();
      return;
    }
    setState(() => _currentIndex++);
  }

  Future<void> _handleConnectHealth() async {
    if (_isConnectingHealth || _healthConnected) return;
    setState(() {
      _isConnectingHealth = true;
      _healthStatusMessage = null;
    });

    try {
      final availability =
          await widget.platformIoPort.checkHealthAvailability();
      if (!mounted) return;

      switch (availability) {
        case HealthPlatformAvailability.updateRequired:
          setState(() {
            _healthStatusMessage =
                'Health Connect needs an update before connecting. You can still import files normally and update later.';
          });
          return;
        case HealthPlatformAvailability.unavailable:
          setState(() {
            _healthStatusMessage =
                'On-device Health storage is unavailable on this device. You can still import files normally.';
          });
          return;
        case HealthPlatformAvailability.available:
          break;
      }

      final permissionStatus =
          await widget.platformIoPort.requestHealthPermissions();
      if (!mounted) return;

      switch (permissionStatus) {
        case HealthPermissionStatus.granted:
          setState(() {
            _healthConnected = true;
            _healthStatusMessage = null;
          });
          widget.onHealthConnected?.call();
        case HealthPermissionStatus.denied:
          setState(() {
            _healthStatusMessage =
                'Health permission was denied. You can still import files normally and connect Health later.';
          });
        case HealthPermissionStatus.unavailable:
          setState(() {
            _healthStatusMessage =
                'Health permissions are unavailable right now. You can still import files normally.';
          });
      }
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _healthStatusMessage =
            'Could not connect to Health right now. You can still import files normally and try again later.';
      });
    } finally {
      if (mounted) {
        setState(() => _isConnectingHealth = false);
      }
    }
  }

  Future<void> _handleSignIn() async {
    if (_isSigningIn || _authState.isSignedIn) return;
    setState(() {
      _isSigningIn = true;
      _accountStatusMessage = null;
      _accountStatusIsError = false;
    });

    try {
      final result = await widget.authPort.signIn().timeout(
        const Duration(seconds: 35),
      );
      if (!mounted) return;

      final latestState = widget.authPort.currentState;
      if (result.outcome == AuthSignInOutcome.signedIn ||
          latestState.isSignedIn) {
        setState(() {
          _authState = latestState;
          _accountStatusMessage = null;
          _accountStatusIsError = false;
        });
        return;
      }

      switch (result.outcome) {
        case AuthSignInOutcome.unavailable:
          setState(() {
            _accountStatusMessage = result.message ??
                'GPX Lab Account sign-in is coming soon. You can continue offline in Guest Mode for now.';
            _accountStatusIsError = false;
          });
        case AuthSignInOutcome.cancelled:
          setState(() {
            _accountStatusMessage = result.message ??
                'Sign-in was cancelled. You can continue offline in Guest Mode.';
            _accountStatusIsError = false;
          });
        case AuthSignInOutcome.failed:
          setState(() {
            _accountStatusMessage = result.message ??
                'Sign-in failed. You can continue offline in Guest Mode and try again later.';
            _accountStatusIsError = true;
          });
        case AuthSignInOutcome.signedIn:
          break;
      }
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _accountStatusMessage =
            'Could not sign in right now. You can continue offline in Guest Mode and try again later.';
        _accountStatusIsError = true;
      });
    } finally {
      if (mounted) {
        setState(() => _isSigningIn = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final steps = _steps;
    final step = steps[_currentIndex];
    final isLastStep = _currentIndex == steps.length - 1;
    final nextLabel = !isLastStep
        ? 'Next'
        : (_authState.isSignedIn
            ? 'Finish Setup'
            : 'Continue without an account');

    return Scaffold(
      key: const Key('onboarding-screen'),
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 480),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _buildTopBar(context, steps.length),
                Expanded(
                  child: SingleChildScrollView(
                    padding: const EdgeInsets.fromLTRB(20, 12, 20, 20),
                    child: _buildStepBody(context, step),
                  ),
                ),
                _buildBottomBar(context, nextLabel),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildTopBar(BuildContext context, int totalSteps) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final progress = (_currentIndex + 1) / totalSteps;

    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 12, 12, 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  'Step ${_currentIndex + 1} of $totalSteps',
                  key: const Key('onboarding-step-indicator'),
                  style: theme.textTheme.labelLarge?.copyWith(
                    color: colors.onSurfaceVariant,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
              TextButton(
                key: const Key('onboarding-skip-button'),
                onPressed: widget.onSkip,
                child: const Text('Skip'),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Padding(
            padding: const EdgeInsets.only(right: 8),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(999),
              child: LinearProgressIndicator(
                value: progress,
                minHeight: 6,
                backgroundColor: colors.surfaceContainerHigh,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildStepBody(BuildContext context, _OnboardingStepId step) {
    switch (step) {
      case _OnboardingStepId.welcome:
        return _buildWelcomeStep(context);
      case _OnboardingStepId.unitsAndTheme:
        return _buildUnitsAndThemeStep(context);
      case _OnboardingStepId.healthAccess:
        return _buildHealthAccessStep(context);
      case _OnboardingStepId.account:
        return _buildAccountStep(context);
    }
  }

  Widget _buildWelcomeStep(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final brand = GpxLabBrandColors.of(context);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Center(child: widget.visuals.buildWelcomeVisual(context)),
        const SizedBox(height: 24),
        Text(
          'Welcome to GPX Lab',
          style: theme.textTheme.headlineSmall?.copyWith(
            fontWeight: FontWeight.w700,
          ),
          textAlign: TextAlign.center,
        ),
        const SizedBox(height: 8),
        Text(
          'Clean up and combine your workout files offline before you upload them.',
          style: theme.textTheme.bodyMedium?.copyWith(
            color: colors.onSurfaceVariant,
          ),
          textAlign: TextAlign.center,
        ),
        const SizedBox(height: 24),
        _CapabilityRow(
          icon: Icons.straighten_rounded,
          accentColor: brand.pace,
          title: 'Fix distance & Strava Tax',
          subtitle:
              'Correct short workout distances so your target milestone counts.',
        ),
        const SizedBox(height: 12),
        _CapabilityRow(
          icon: Icons.merge_type_rounded,
          accentColor: brand.routeLine,
          title: 'Combine or stitch workout files',
          subtitle:
              'Join split recordings or blend GPS routes with heart rate.',
        ),
        const SizedBox(height: 12),
        _CapabilityRow(
          icon: Icons.favorite_rounded,
          accentColor: brand.heartRate,
          title: 'Pull Health workouts & heart rate',
          subtitle:
              'Bring in workouts or fill missing heart rate and calories from Health.',
        ),
        const SizedBox(height: 12),
        _CapabilityRow(
          icon: Icons.ios_share_rounded,
          accentColor: brand.elevation,
          title: 'Export clean files offline',
          subtitle:
              'Save or share finished workout files straight from your device.',
        ),
      ],
    );
  }

  Widget _buildUnitsAndThemeStep(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Center(child: widget.visuals.buildUnitsAndThemeVisual(context)),
        const SizedBox(height: 24),
        Text(
          'Units & Theme',
          style: theme.textTheme.headlineSmall?.copyWith(
            fontWeight: FontWeight.w700,
          ),
          textAlign: TextAlign.center,
        ),
        const SizedBox(height: 8),
        Text(
          'Choose how distances, elevation, and pace appear, and set your preferred look.',
          style: theme.textTheme.bodyMedium?.copyWith(
            color: colors.onSurfaceVariant,
          ),
          textAlign: TextAlign.center,
        ),
        const SizedBox(height: 24),
        Text(
          'Display Units',
          style: theme.textTheme.titleSmall?.copyWith(
            fontWeight: FontWeight.w600,
          ),
        ),
        const SizedBox(height: 4),
        Text(
          _unitSystem == UnitSystem.metric
              ? 'km, m, min/km'
              : 'mi, ft, min/mi',
          style: theme.textTheme.bodySmall?.copyWith(
            color: colors.onSurfaceVariant,
          ),
        ),
        const SizedBox(height: 10),
        SegmentedButton<UnitSystem>(
          key: const Key('onboarding-units-selector'),
          segments: const [
            ButtonSegment<UnitSystem>(
              value: UnitSystem.metric,
              label: Text('Metric'),
            ),
            ButtonSegment<UnitSystem>(
              value: UnitSystem.imperial,
              label: Text('Imperial'),
            ),
          ],
          selected: {_unitSystem},
          onSelectionChanged: (selection) {
            if (selection.isEmpty) return;
            final next = selection.first;
            setState(() => _unitSystem = next);
            widget.onUnitSystemChanged(next);
          },
        ),
        const SizedBox(height: 24),
        Text(
          'Theme',
          style: theme.textTheme.titleSmall?.copyWith(
            fontWeight: FontWeight.w600,
          ),
        ),
        const SizedBox(height: 10),
        SegmentedButton<ThemeMode>(
          key: const Key('onboarding-theme-selector'),
          segments: const [
            ButtonSegment<ThemeMode>(
              value: ThemeMode.system,
              label: Text('System'),
            ),
            ButtonSegment<ThemeMode>(
              value: ThemeMode.light,
              label: Text('Light'),
            ),
            ButtonSegment<ThemeMode>(
              value: ThemeMode.dark,
              label: Text('Dark'),
            ),
          ],
          selected: {_themeMode},
          onSelectionChanged: (selection) {
            if (selection.isEmpty) return;
            final next = selection.first;
            setState(() => _themeMode = next);
            widget.onThemeModeChanged(next);
          },
        ),
      ],
    );
  }

  Widget _buildHealthAccessStep(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final brand = GpxLabBrandColors.of(context);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Center(child: widget.visuals.buildHealthAccessVisual(context)),
        const SizedBox(height: 24),
        Text(
          'Health Access',
          style: theme.textTheme.headlineSmall?.copyWith(
            fontWeight: FontWeight.w700,
          ),
          textAlign: TextAlign.center,
        ),
        const SizedBox(height: 8),
        Text(
          'Optionally connect on-device Health so you can import a Health Workout or fill in missing heart rate and calories.',
          style: theme.textTheme.bodyMedium?.copyWith(
            color: colors.onSurfaceVariant,
          ),
          textAlign: TextAlign.center,
        ),
        const SizedBox(height: 24),
        if (_healthConnected)
          _StatusCard(
            key: const Key('onboarding-health-status'),
            icon: Icons.check_circle_rounded,
            accentColor: brand.routeStart,
            title: 'Health connected',
            message:
                'Connected to your device Health storage. You can import workouts and heart rate anytime.',
          )
        else ...[
          FilledButton.tonalIcon(
            key: const Key('onboarding-connect-health-button'),
            onPressed: _isConnectingHealth ? null : _handleConnectHealth,
            icon: _isConnectingHealth
                ? const SizedBox(
                    width: 18,
                    height: 18,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : const Icon(Icons.favorite_outline_rounded),
            label: Text(
              _isConnectingHealth ? 'Connecting...' : 'Connect Health Access',
            ),
          ),
          if (_healthStatusMessage != null) ...[
            const SizedBox(height: 16),
            _StatusCard(
              key: const Key('onboarding-health-status'),
              icon: Icons.info_outline_rounded,
              accentColor: colors.primary,
              title: 'Health Access optional',
              message: _healthStatusMessage!,
            ),
          ],
        ],
      ],
    );
  }

  Widget _buildAccountStep(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final brand = GpxLabBrandColors.of(context);
    final account = _authState.account;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Center(child: widget.visuals.buildAccountVisual(context)),
        const SizedBox(height: 24),
        Text(
          'GPX Lab Account',
          style: theme.textTheme.headlineSmall?.copyWith(
            fontWeight: FontWeight.w700,
          ),
          textAlign: TextAlign.center,
        ),
        const SizedBox(height: 8),
        Text(
          'Guest Mode works 100% offline on your device. Signing in with a GPX Lab Account unlocks persistent Activity History across sessions.',
          style: theme.textTheme.bodyMedium?.copyWith(
            color: colors.onSurfaceVariant,
          ),
          textAlign: TextAlign.center,
        ),
        const SizedBox(height: 24),
        if (_authState.isSignedIn && account != null)
          _StatusCard(
            key: const Key('onboarding-account-status'),
            icon: Icons.verified_user_rounded,
            accentColor: brand.routeStart,
            title: (account.displayName?.trim().isNotEmpty ?? false)
                ? account.displayName!.trim()
                : ((account.email?.trim().isNotEmpty ?? false)
                    ? account.email!.trim()
                    : 'Signed in'),
            message: (account.displayName?.trim().isNotEmpty ?? false) &&
                    (account.email?.trim().isNotEmpty ?? false)
                ? '${account.email!} · Persistent Activity History enabled.'
                : 'Signed in to GPX Lab Account. Persistent Activity History enabled.',
          )
        else ...[
          OutlinedButton.icon(
            key: const Key('onboarding-sign-in-button'),
            onPressed: _isSigningIn ? null : _handleSignIn,
            icon: _isSigningIn
                ? const SizedBox(
                    width: 18,
                    height: 18,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : const Icon(Icons.person_outline_rounded),
            label: Text(
              _isSigningIn ? 'Signing in...' : 'Sign in / Create Account',
            ),
          ),
          if (_accountStatusMessage != null) ...[
            const SizedBox(height: 16),
            _StatusCard(
              key: const Key('onboarding-account-status'),
              icon: _accountStatusIsError
                  ? Icons.error_outline_rounded
                  : Icons.info_outline_rounded,
              accentColor:
                  _accountStatusIsError ? colors.error : colors.primary,
              title: _accountStatusIsError
                  ? 'Sign-in unavailable'
                  : 'Guest Mode ready',
              message: _accountStatusMessage!,
            ),
          ],
        ],
      ],
    );
  }

  Widget _buildBottomBar(BuildContext context, String nextLabel) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 8, 20, 16),
      child: Row(
        children: [
          if (_currentIndex > 0) ...[
            OutlinedButton(
              key: const Key('onboarding-back-button'),
              onPressed: _goBack,
              child: const Text('Back'),
            ),
            const SizedBox(width: 12),
          ],
          Expanded(
            child: FilledButton(
              key: const Key('onboarding-next-button'),
              onPressed: _goNextOrComplete,
              child: Text(
                nextLabel,
                textAlign: TextAlign.center,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _CapabilityRow extends StatelessWidget {
  const _CapabilityRow({
    required this.icon,
    required this.accentColor,
    required this.title,
    required this.subtitle,
  });

  final IconData icon;
  final Color accentColor;
  final String title;
  final String subtitle;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;

    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: colors.surfaceContainerLow,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: colors.outlineVariant),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: 36,
            height: 36,
            decoration: BoxDecoration(
              color: accentColor.withValues(alpha: 0.14),
              borderRadius: BorderRadius.circular(10),
            ),
            alignment: Alignment.center,
            child: Icon(icon, size: 20, color: accentColor),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: theme.textTheme.titleSmall?.copyWith(
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  subtitle,
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: colors.onSurfaceVariant,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _StatusCard extends StatelessWidget {
  const _StatusCard({
    super.key,
    required this.icon,
    required this.accentColor,
    required this.title,
    required this.message,
  });

  final IconData icon;
  final Color accentColor;
  final String title;
  final String message;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;

    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: accentColor.withValues(alpha: 0.10),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: accentColor.withValues(alpha: 0.30)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, color: accentColor, size: 22),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: theme.textTheme.titleSmall?.copyWith(
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  message,
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: colors.onSurfaceVariant,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
