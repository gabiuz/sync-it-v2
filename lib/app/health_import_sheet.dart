import 'package:flutter/material.dart';

import '../core/core_engine.dart';
import '../port/platform_io_port.dart';
import 'activity_formatters.dart';

/// Opens a modal bottom sheet that checks on-device Health availability,
/// requests read-only permissions, lists recent workouts from Android Health
/// Connect or iOS Apple Health, and returns the user's chosen workout.
Future<HealthWorkoutSummary?> showHealthImportSheet(
  BuildContext context, {
  required PlatformIoPort platformIoPort,
  required UnitSystem unitSystem,
  Duration healthPermissionTimeout = const Duration(seconds: 65),
}) {
  return showModalBottomSheet<HealthWorkoutSummary>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    showDragHandle: true,
    builder: (sheetContext) {
      return _HealthImportSheet(
        platformIoPort: platformIoPort,
        unitSystem: unitSystem,
        healthPermissionTimeout: healthPermissionTimeout,
      );
    },
  );
}

enum _SheetStage {
  loading,
  unavailable,
  updateRequired,
  permissionDenied,
  error,
  ready,
}

class _HealthImportSheet extends StatefulWidget {
  const _HealthImportSheet({
    required this.platformIoPort,
    required this.unitSystem,
    required this.healthPermissionTimeout,
  });

  final PlatformIoPort platformIoPort;
  final UnitSystem unitSystem;
  final Duration healthPermissionTimeout;

  @override
  State<_HealthImportSheet> createState() => _HealthImportSheetState();
}

class _HealthImportSheetState extends State<_HealthImportSheet> {
  _SheetStage _stage = _SheetStage.loading;
  List<HealthWorkoutSummary> _workouts = const [];
  String? _errorMessage;

  @override
  void initState() {
    super.initState();
    _loadWorkouts();
  }

  Future<void> _loadWorkouts() async {
    setState(() {
      _stage = _SheetStage.loading;
      _errorMessage = null;
    });

    try {
      final availability = await widget.platformIoPort
          .checkHealthAvailability()
          .timeout(const Duration(seconds: 35));
      if (!mounted) return;

      switch (availability) {
        case HealthPlatformAvailability.unavailable:
          setState(() => _stage = _SheetStage.unavailable);
          return;
        case HealthPlatformAvailability.updateRequired:
          setState(() => _stage = _SheetStage.updateRequired);
          return;
        case HealthPlatformAvailability.available:
          break;
      }

      final permission = await widget.platformIoPort
          .requestHealthPermissions()
          .timeout(widget.healthPermissionTimeout);
      if (!mounted) return;

      switch (permission) {
        case HealthPermissionStatus.unavailable:
          setState(() => _stage = _SheetStage.unavailable);
          return;
        case HealthPermissionStatus.denied:
          setState(() => _stage = _SheetStage.permissionDenied);
          return;
        case HealthPermissionStatus.granted:
          break;
      }

      final workouts = await widget.platformIoPort
          .listRecentHealthWorkouts()
          .timeout(const Duration(seconds: 35));
      if (!mounted) return;

      setState(() {
        _workouts = workouts;
        _stage = _SheetStage.ready;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _errorMessage = 'Could not read on-device Health workouts: $e';
        _stage = _SheetStage.error;
      });
    } finally {
      if (mounted && _stage == _SheetStage.loading) {
        setState(() {
          _errorMessage ??= 'Could not read on-device Health workouts.';
          _stage = _SheetStage.error;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final maxHeight = MediaQuery.of(context).size.height * 0.78;

    return ConstrainedBox(
      key: const Key('health-import-sheet'),
      constraints: BoxConstraints(maxHeight: maxHeight),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 0, 12, 8),
            child: Row(
              children: [
                Icon(
                  Icons.monitor_heart_outlined,
                  color: colors.primary,
                  size: 24,
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Import from Health',
                        style: theme.textTheme.titleMedium?.copyWith(
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      Text(
                        '100% local — Health Connect & Apple Health',
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: colors.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ),
                ),
                if (_stage == _SheetStage.ready)
                  IconButton(
                    tooltip: 'Refresh',
                    onPressed: _loadWorkouts,
                    icon: const Icon(Icons.refresh),
                  ),
                IconButton(
                  tooltip: 'Close',
                  onPressed: () => Navigator.of(context).pop(),
                  icon: const Icon(Icons.close),
                ),
              ],
            ),
          ),
          const Divider(height: 1),
          Flexible(child: _buildBody(context)),
        ],
      ),
    );
  }

  Widget _buildBody(BuildContext context) {
    switch (_stage) {
      case _SheetStage.loading:
        return const Padding(
          padding: EdgeInsets.symmetric(vertical: 48, horizontal: 24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              CircularProgressIndicator(),
              SizedBox(height: 16),
              Text('Loading recent on-device Health workouts…'),
            ],
          ),
        );

      case _SheetStage.unavailable:
        return _StatusMessageView(
          icon: Icons.health_and_safety_outlined,
          title: 'On-Device Health Unavailable',
          message:
              'Health Connect (Android) or Apple Health (iOS) is not available '
              'on this device. You can still import .gpx, .tcx, .fit, or .kml '
              'Source Files directly.',
          actionLabel: 'Close',
          onAction: () => Navigator.of(context).pop(),
        );

      case _SheetStage.updateRequired:
        return _StatusMessageView(
          icon: Icons.system_update_outlined,
          title: 'Health Connect Update Required',
          message:
              'Install or update Health Connect from the Play Store, then '
              'enable Huawei Health data sharing to Health Connect to import '
              'workouts locally.',
          actionLabel: 'Try Again',
          actionKey: const Key('health-retry-permission-button'),
          onAction: _loadWorkouts,
        );

      case _SheetStage.permissionDenied:
        return _StatusMessageView(
          icon: Icons.lock_outline,
          title: 'Health Permission Required',
          message:
              'Read-only Health permission was denied. GPX Lab stays 100% '
              'offline and only reads workouts, GPS routes, heart rate, '
              'cadence, distance, and calories on your device.',
          actionLabel: 'Try Again',
          actionKey: const Key('health-retry-permission-button'),
          onAction: _loadWorkouts,
        );

      case _SheetStage.error:
        return _StatusMessageView(
          icon: Icons.error_outline,
          title: 'Unable to Load Workouts',
          message: _errorMessage ?? 'An unexpected Health error occurred.',
          actionLabel: 'Try Again',
          actionKey: const Key('health-retry-permission-button'),
          onAction: _loadWorkouts,
        );

      case _SheetStage.ready:
        if (_workouts.isEmpty) {
          return _StatusMessageView(
            icon: Icons.directions_run_outlined,
            title: 'No Recent Workouts Found',
            message:
                'No workouts were found in on-device Health storage over the '
                'last 30 days. In Huawei Health, enable sharing to Health '
                'Connect (Android) or Apple Health (iOS), then refresh.',
            actionLabel: 'Refresh',
            onAction: _loadWorkouts,
          );
        }
        return ListView.separated(
          shrinkWrap: true,
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
          itemCount: _workouts.length,
          separatorBuilder: (_, _) => const SizedBox(height: 10),
          itemBuilder: (context, index) {
            final workout = _workouts[index];
            return _HealthWorkoutCard(
              workout: workout,
              unitSystem: widget.unitSystem,
              onTap: () => Navigator.of(context).pop(workout),
            );
          },
        );
    }
  }
}

class _StatusMessageView extends StatelessWidget {
  const _StatusMessageView({
    required this.icon,
    required this.title,
    required this.message,
    required this.actionLabel,
    required this.onAction,
    this.actionKey,
  });

  final IconData icon;
  final String title;
  final String message;
  final String actionLabel;
  final VoidCallback onAction;
  final Key? actionKey;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(24, 28, 24, 28),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 52,
            height: 52,
            decoration: BoxDecoration(
              color: colors.primaryContainer,
              borderRadius: BorderRadius.circular(16),
            ),
            child: Icon(icon, color: colors.primary, size: 28),
          ),
          const SizedBox(height: 14),
          Text(
            title,
            textAlign: TextAlign.center,
            style: theme.textTheme.titleMedium?.copyWith(
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 8),
          Text(
            message,
            textAlign: TextAlign.center,
            style: theme.textTheme.bodyMedium?.copyWith(
              color: colors.onSurfaceVariant,
            ),
          ),
          const SizedBox(height: 20),
          FilledButton(
            key: actionKey,
            onPressed: onAction,
            child: Text(actionLabel),
          ),
        ],
      ),
    );
  }
}

class _HealthWorkoutCard extends StatelessWidget {
  const _HealthWorkoutCard({
    required this.workout,
    required this.unitSystem,
    required this.onTap,
  });

  final HealthWorkoutSummary workout;
  final UnitSystem unitSystem;
  final VoidCallback onTap;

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

  static String _formatDate(DateTime dt) {
    final utc = dt.toUtc();
    return '${_months[utc.month - 1]} ${utc.day}, ${utc.year}';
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

  static String _channelChipLabel(Channel channel) {
    switch (channel) {
      case Channel.gps:
        return 'GPS';
      case Channel.elevation:
        return 'Ele';
      case Channel.distance:
        return 'Dist';
      case Channel.heartRate:
        return 'HR';
      case Channel.cadence:
        return 'Cad';
      case Channel.power:
        return 'Pwr';
      case Channel.temperature:
        return 'Temp';
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final displayTitle =
        (workout.title != null && workout.title!.trim().isNotEmpty)
            ? workout.title!.trim()
            : workout.sportType.displayName;

    return Card(
      key: Key('health-workout-card-${workout.id}'),
      margin: EdgeInsets.zero,
      color: colors.surfaceContainerLowest,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: BorderSide(color: colors.outlineVariant.withValues(alpha: 0.7)),
      ),
      child: InkWell(
        borderRadius: BorderRadius.circular(16),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(14),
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
                  _iconForSport(workout.sportType),
                  color: colors.primary,
                  size: 22,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            displayTitle,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: theme.textTheme.titleSmall?.copyWith(
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                        if (workout.sourceAppName != null &&
                            workout.sourceAppName!.isNotEmpty) ...[
                          const SizedBox(width: 8),
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 8,
                              vertical: 2,
                            ),
                            decoration: BoxDecoration(
                              color: colors.secondaryContainer,
                              borderRadius: BorderRadius.circular(999),
                            ),
                            child: Text(
                              workout.sourceAppName!,
                              style: theme.textTheme.labelSmall?.copyWith(
                                color: colors.onSecondaryContainer,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                        ],
                      ],
                    ),
                    const SizedBox(height: 4),
                    Wrap(
                      spacing: 10,
                      runSpacing: 4,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        if (workout.title != null &&
                            workout.title!.trim().isNotEmpty)
                          Text(
                            workout.sportType.displayName,
                            style: theme.textTheme.bodySmall?.copyWith(
                              color: colors.primary,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        Text(
                          _formatDate(workout.startTime),
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: colors.onSurfaceVariant,
                          ),
                        ),
                        Text(
                          formatDuration(workout.duration),
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: colors.onSurfaceVariant,
                          ),
                        ),
                        if (workout.distanceMeters != null &&
                            workout.distanceMeters! > 0)
                          Text(
                            formatDistance(
                              workout.distanceMeters!,
                              units: unitSystem,
                            ),
                            style: theme.textTheme.bodySmall?.copyWith(
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        if (workout.calories != null && workout.calories! > 0)
                          Text(
                            '${workout.calories} kcal',
                            style: theme.textTheme.bodySmall?.copyWith(
                              color: colors.onSurfaceVariant,
                            ),
                          ),
                      ],
                    ),
                    if (workout.availableChannels.isNotEmpty) ...[
                      const SizedBox(height: 8),
                      Wrap(
                        spacing: 6,
                        runSpacing: 4,
                        children: [
                          for (final channel in workout.availableChannels)
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 7,
                                vertical: 2,
                              ),
                              decoration: BoxDecoration(
                                color: colors.surfaceContainerHigh,
                                borderRadius: BorderRadius.circular(999),
                              ),
                              child: Text(
                                _channelChipLabel(channel),
                                style: theme.textTheme.labelSmall?.copyWith(
                                  color: colors.onSurfaceVariant,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ),
                        ],
                      ),
                    ],
                  ],
                ),
              ),
              const SizedBox(width: 4),
              Icon(
                Icons.chevron_right_rounded,
                color: colors.onSurfaceVariant,
              ),
            ],
          ),
        ),
      ),
    );
  }
}
