import 'package:flutter/material.dart';

import '../core/core_engine.dart';
import '../port/auth_port.dart';
import 'account_sheet.dart';
import 'activity_formatters.dart';
import 'gpx_lab_assets.dart';
import 'gpx_lab_brand_header.dart';
import 'gpx_lab_theme.dart';
import 'quick_guide_sheet.dart';
import 'settings_sheet.dart';

class StartScreen extends StatefulWidget {
  const StartScreen({
    super.key,
    required this.onImportTap,
    this.onHealthImportTap,
    this.onBlendTap,
    this.onStitchTap,
    this.recentSessions = const [],
    this.onOpenSession,
    this.onDeleteSession,
    this.onClearHistory,
    this.unitSystem = UnitSystem.metric,
    this.themeMode = ThemeMode.system,
    this.onUnitSystemChanged,
    this.onThemeModeChanged,
    this.onReplayOnboarding,
    this.authPort,
    this.authState = const AuthState.guest(),
    this.isLoading = false,
    this.errorMessage,
  });

  final VoidCallback onImportTap;
  final VoidCallback? onHealthImportTap;
  final VoidCallback? onBlendTap;
  final VoidCallback? onStitchTap;
  final List<RecentSession> recentSessions;
  final ValueChanged<RecentSession>? onOpenSession;
  final ValueChanged<RecentSession>? onDeleteSession;
  final VoidCallback? onClearHistory;
  final UnitSystem unitSystem;
  final ThemeMode themeMode;
  final ValueChanged<UnitSystem>? onUnitSystemChanged;
  final ValueChanged<ThemeMode>? onThemeModeChanged;
  final VoidCallback? onReplayOnboarding;
  final AuthPort? authPort;
  final AuthState authState;
  final bool isLoading;
  final String? errorMessage;

  @override
  State<StartScreen> createState() => _StartScreenState();
}

class _StartScreenState extends State<StartScreen>
    with SingleTickerProviderStateMixin {
  late final AnimationController _speedDialController;
  late final Animation<double> _expandAnimation;
  bool _isSpeedDialOpen = false;

  @override
  void initState() {
    super.initState();
    _speedDialController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 220),
    );
    _expandAnimation = CurvedAnimation(
      parent: _speedDialController,
      curve: Curves.easeOutCubic,
      reverseCurve: Curves.easeInCubic,
    );
  }

  @override
  void dispose() {
    _speedDialController.dispose();
    super.dispose();
  }

  void _toggleSpeedDial() {
    if (widget.isLoading) return;
    setState(() {
      _isSpeedDialOpen = !_isSpeedDialOpen;
      if (_isSpeedDialOpen) {
        _speedDialController.forward();
      } else {
        _speedDialController.reverse();
      }
    });
  }

  void _closeSpeedDial() {
    if (!_isSpeedDialOpen) return;
    setState(() {
      _isSpeedDialOpen = false;
      _speedDialController.reverse();
    });
  }

  void _selectSpeedDialAction(VoidCallback action) {
    _closeSpeedDial();
    action();
  }

  Future<void> _confirmClearHistory() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) {
        return AlertDialog(
          key: const Key('clear-history-dialog'),
          title: const Text('Clear History?'),
          content: const Text(
            'This removes all saved activities from Activity History and deletes their cached local files.',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(false),
              child: const Text('Cancel'),
            ),
            FilledButton(
              key: const Key('confirm-clear-history-button'),
              onPressed: () => Navigator.of(dialogContext).pop(true),
              child: const Text('Clear'),
            ),
          ],
        );
      },
    );
    if (confirmed == true) {
      widget.onClearHistory?.call();
    }
  }

  void _openSettings() {
    showSettingsSheet(
      context,
      initialUnitSystem: widget.unitSystem,
      initialThemeMode: widget.themeMode,
      onUnitSystemChanged: widget.onUnitSystemChanged ?? (_) {},
      onThemeModeChanged: widget.onThemeModeChanged ?? (_) {},
      onOpenQuickGuide: () => showQuickGuideSheet(context),
      onReplayOnboarding: widget.onReplayOnboarding,
      authPort: widget.authPort,
    );
  }

  void _openAccount() {
    final authPort = widget.authPort;
    if (authPort == null) return;
    showAccountSheet(context, authPort: authPort);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final hasSessions = widget.recentSessions.isNotEmpty;

    return Stack(
      children: [
        Scaffold(
          appBar: AppBar(
            titleSpacing: 16,
            title: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                const GpxLabLogoMark(
                  key: Key('app-bar-brand-logo'),
                  size: 28,
                ),
                const SizedBox(width: 8),
                Text(
                  GpxLabTheme.appName,
                  style: theme.textTheme.titleLarge?.copyWith(
                    fontWeight: FontWeight.w800,
                    letterSpacing: -0.3,
                  ),
                ),
              ],
            ),
            actions: [
              if (hasSessions && widget.onClearHistory != null)
                IconButton(
                  key: const Key('clear-history-button'),
                  tooltip: 'Clear History',
                  onPressed: widget.isLoading ? null : _confirmClearHistory,
                  icon: const Icon(Icons.delete_sweep_outlined),
                ),
              if (widget.authPort != null)
                IconButton(
                  key: const Key('account-button'),
                  tooltip: widget.authState.isSignedIn
                      ? 'Account (${widget.authState.account!.label})'
                      : 'Sign in',
                  onPressed: _openAccount,
                  icon: widget.authState.isSignedIn
                      ? CircleAvatar(
                          radius: 13,
                          backgroundColor:
                              theme.colorScheme.primaryContainer,
                          foregroundColor:
                              theme.colorScheme.onPrimaryContainer,
                          child: Text(
                            widget.authState.account!.initials,
                            style: theme.textTheme.labelSmall?.copyWith(
                              color: theme.colorScheme.onPrimaryContainer,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        )
                      : const Icon(Icons.account_circle_outlined),
                ),
              IconButton(
                key: const Key('help-button'),
                tooltip: 'Quick Guide',
                onPressed: () => showQuickGuideSheet(context),
                icon: const Icon(Icons.help_outline),
              ),
              IconButton(
                key: const Key('settings-button'),
                tooltip: 'Settings',
                onPressed: _openSettings,
                icon: const Icon(Icons.settings_outlined),
              ),
            ],
          ),
          body: SafeArea(
            child: Column(
              children: [
                if (widget.isLoading) const LinearProgressIndicator(minHeight: 2),
                if (widget.errorMessage != null)
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
                    child: _ErrorBanner(message: widget.errorMessage!),
                  ),
                Expanded(
                  child: hasSessions
                      ? _buildSessionsList(context)
                      : _buildEmptyState(context),
                ),
              ],
            ),
          ),
        ),
        if (_isSpeedDialOpen)
          Positioned.fill(
            child: AnimatedBuilder(
              animation: _expandAnimation,
              builder: (context, _) {
                return GestureDetector(
                  key: const Key('speed-dial-scrim'),
                  behavior: HitTestBehavior.opaque,
                  onTap: _closeSpeedDial,
                  child: ColoredBox(
                    color: Colors.black.withValues(
                      alpha: 0.35 * _expandAnimation.value,
                    ),
                  ),
                );
              },
            ),
          ),
        Positioned(
          right: 16,
          bottom: 16,
          child: SafeArea(
            child: _buildSpeedDial(context),
          ),
        ),
      ],
    );
  }

  Widget _buildEmptyState(BuildContext context) {
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(24, 24, 24, 96),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 420),
          child: const GpxLabBrandHeader(
            title: 'No recent activities yet',
            subtitle: 'Tap + to import, blend, or stitch',
          ),
        ),
      ),
    );
  }

  Widget _buildSessionsList(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;

    return ListView.separated(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 96),
      itemCount: widget.recentSessions.length + 1,
      separatorBuilder: (_, index) => SizedBox(height: index == 0 ? 8 : 10),
      itemBuilder: (context, index) {
        if (index == 0) {
          return Padding(
            padding: const EdgeInsets.symmetric(horizontal: 4),
            child: Row(
              children: [
                Text(
                  'Recent Activities',
                  style: theme.textTheme.titleSmall?.copyWith(
                    color: colors.onSurfaceVariant,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(width: 8),
                Text(
                  '${widget.recentSessions.length}/${CoreEngine.maxRecentSessions}',
                  style: theme.textTheme.labelMedium?.copyWith(
                    color: colors.onSurfaceVariant,
                  ),
                ),
              ],
            ),
          );
        }
        final session = widget.recentSessions[index - 1];
        return _RecentSessionCard(
          session: session,
          unitSystem: widget.unitSystem,
          enabled: !widget.isLoading,
          onTap: widget.onOpenSession != null
              ? () => widget.onOpenSession!(session)
              : null,
          onDelete: widget.onDeleteSession != null
              ? () => widget.onDeleteSession!(session)
              : null,
        );
      },
    );
  }

  Widget _buildSpeedDial(BuildContext context) {
    final colors = Theme.of(context).colorScheme;

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.end,
      children: [
        if (_isSpeedDialOpen)
          AnimatedBuilder(
            animation: _expandAnimation,
            builder: (context, child) {
              final value = _expandAnimation.value;
              return Opacity(
                opacity: value.clamp(0.0, 1.0),
                child: Transform.translate(
                  offset: Offset(0, (1 - value) * 20),
                  child: child,
                ),
              );
            },
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                if (widget.onStitchTap != null) ...[
                  _SpeedDialActionItem(
                    actionKey: const Key('stitch-parts-button'),
                    label: 'Stitch Parts',
                    icon: Icons.timeline,
                    onTap: () => _selectSpeedDialAction(widget.onStitchTap!),
                  ),
                  const SizedBox(height: 12),
                ],
                if (widget.onBlendTap != null) ...[
                  _SpeedDialActionItem(
                    actionKey: const Key('blend-channels-button'),
                    label: 'Blend Channels',
                    icon: Icons.layers_outlined,
                    onTap: () => _selectSpeedDialAction(widget.onBlendTap!),
                  ),
                  const SizedBox(height: 12),
                ],
                if (widget.onHealthImportTap != null) ...[
                  _SpeedDialActionItem(
                    actionKey: const Key('import-health-button'),
                    label: 'Import from Health',
                    icon: Icons.monitor_heart_outlined,
                    onTap: () =>
                        _selectSpeedDialAction(widget.onHealthImportTap!),
                  ),
                  const SizedBox(height: 12),
                ],
                _SpeedDialActionItem(
                  actionKey: const Key('import-source-button'),
                  label: 'Import Source File',
                  icon: Icons.file_open_outlined,
                  isPrimary: true,
                  onTap: () => _selectSpeedDialAction(widget.onImportTap),
                ),
                const SizedBox(height: 16),
              ],
            ),
          ),
        FloatingActionButton(
          key: const Key('speed-dial-fab'),
          shape: const CircleBorder(),
          tooltip: _isSpeedDialOpen ? 'Close import menu' : 'Add activity',
          onPressed: widget.isLoading ? null : _toggleSpeedDial,
          child: widget.isLoading
              ? SizedBox(
                  width: 22,
                  height: 22,
                  child: CircularProgressIndicator(
                    strokeWidth: 2.5,
                    color: colors.onPrimaryContainer,
                  ),
                )
              : AnimatedBuilder(
                  animation: _expandAnimation,
                  builder: (context, child) {
                    return Transform.rotate(
                      angle: _expandAnimation.value * 0.7853981633974483, // pi/4
                      child: child,
                    );
                  },
                  child: const Icon(Icons.add, size: 28),
                ),
        ),
      ],
    );
  }
}

class _SpeedDialActionItem extends StatelessWidget {
  const _SpeedDialActionItem({
    required this.actionKey,
    required this.label,
    required this.icon,
    required this.onTap,
    this.isPrimary = false,
  });

  final Key actionKey;
  final String label;
  final IconData icon;
  final VoidCallback onTap;
  final bool isPrimary;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;

    return Material(
      color: isPrimary ? colors.primary : colors.surfaceContainerLowest,
      elevation: 4,
      shadowColor: Colors.black.withValues(alpha: 0.25),
      borderRadius: BorderRadius.circular(28),
      child: InkWell(
        key: actionKey,
        borderRadius: BorderRadius.circular(28),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                icon,
                size: 20,
                color: isPrimary ? colors.onPrimary : colors.primary,
              ),
              const SizedBox(width: 10),
              Text(
                label,
                style: theme.textTheme.labelLarge?.copyWith(
                  color: isPrimary ? colors.onPrimary : colors.onSurface,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _RecentSessionCard extends StatelessWidget {
  const _RecentSessionCard({
    required this.session,
    required this.unitSystem,
    required this.enabled,
    this.onTap,
    this.onDelete,
  });

  final RecentSession session;
  final UnitSystem unitSystem;
  final bool enabled;
  final VoidCallback? onTap;
  final VoidCallback? onDelete;

  static const _months = [
    'Jan',
    'Feb',
    'Mar',
    'Apr',
    'May',
    'Jun',
    'Jul',
    'Aug',
    'Sep',
    'Oct',
    'Nov',
    'Dec',
  ];

  static String _formatDate(DateTime dateTime) {
    final utc = dateTime.toUtc();
    final month = _months[utc.month - 1];
    return '$month ${utc.day}, ${utc.year}';
  }

  static IconData _iconForSport(SportType sport) {
    switch (sport) {
      case SportType.running:
        return Icons.directions_run_rounded;
      case SportType.cycling:
        return Icons.directions_bike_rounded;
      case SportType.walking:
        return Icons.directions_walk_rounded;
      case SportType.hiking:
        return Icons.hiking_rounded;
      case SportType.swimming:
        return Icons.pool_rounded;
      case SportType.other:
        return Icons.route_rounded;
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final modeBadge = session.mode.badgeLabel;

    final Color statusBg;
    final Color statusFg;
    switch (session.status) {
      case RecentSessionStatus.exported:
        statusBg = colors.primaryContainer;
        statusFg = colors.onPrimaryContainer;
      case RecentSessionStatus.edited:
        statusBg = colors.tertiaryContainer;
        statusFg = colors.onTertiaryContainer;
      case RecentSessionStatus.imported:
        statusBg = colors.surfaceContainerHigh;
        statusFg = colors.onSurfaceVariant;
    }

    return Card(
      key: Key('recent-session-card-${session.id}'),
      margin: EdgeInsets.zero,
      color: colors.surfaceContainerLowest,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: BorderSide(color: colors.outlineVariant.withValues(alpha: 0.7)),
      ),
      child: InkWell(
        borderRadius: BorderRadius.circular(16),
        onTap: enabled ? onTap : null,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(14, 12, 8, 12),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                width: 42,
                height: 42,
                decoration: BoxDecoration(
                  color: colors.primaryContainer,
                  borderRadius: BorderRadius.circular(12),
                ),
                alignment: Alignment.center,
                child: Icon(
                  _iconForSport(session.sportType),
                  color: colors.primary,
                  size: 22,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      session.title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.titleSmall?.copyWith(
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Wrap(
                      spacing: 10,
                      runSpacing: 4,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        Text(
                          _formatDate(session.activityStartTime),
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: colors.onSurfaceVariant,
                          ),
                        ),
                        Text(
                          formatDistance(
                            session.distanceMeters,
                            units: unitSystem,
                          ),
                          style: theme.textTheme.bodySmall?.copyWith(
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        Text(
                          formatDuration(session.duration),
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: colors.onSurfaceVariant,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 6,
                      runSpacing: 4,
                      children: [
                        if (modeBadge != null)
                          _SessionPill(
                            label: modeBadge,
                            backgroundColor: colors.secondaryContainer,
                            foregroundColor: colors.onSecondaryContainer,
                          ),
                        _SessionPill(
                          label: session.statusLabel,
                          backgroundColor: statusBg,
                          foregroundColor: statusFg,
                        ),
                      ],
                    ),
                  ],
                ),
              ),
              if (onDelete != null)
                IconButton(
                  key: Key('delete-session-${session.id}'),
                  tooltip: 'Delete session',
                  onPressed: enabled ? onDelete : null,
                  icon: Icon(
                    Icons.delete_outline,
                    size: 20,
                    color: colors.onSurfaceVariant,
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _SessionPill extends StatelessWidget {
  const _SessionPill({
    required this.label,
    required this.backgroundColor,
    required this.foregroundColor,
  });

  final String label;
  final Color backgroundColor;
  final Color foregroundColor;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: backgroundColor,
        borderRadius: BorderRadius.circular(999),
      ),
      child: Text(
        label,
        style: Theme.of(context).textTheme.labelSmall?.copyWith(
              color: foregroundColor,
              fontWeight: FontWeight.w600,
            ),
      ),
    );
  }
}

class _ErrorBanner extends StatelessWidget {
  const _ErrorBanner({required this.message});

  final String message;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    return Card(
      margin: EdgeInsets.zero,
      color: colors.errorContainer,
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(Icons.error_outline, color: colors.onErrorContainer),
            const SizedBox(width: 12),
            Expanded(
              child: Text(
                message,
                style: theme.textTheme.bodyMedium?.copyWith(
                  color: colors.onErrorContainer,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
