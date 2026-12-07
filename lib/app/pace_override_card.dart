import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../core/core_engine.dart';
import 'activity_formatters.dart';

/// Input formatter that clamps typed unsigned integers to [max] immediately.
class _MaxIntTextInputFormatter extends TextInputFormatter {
  const _MaxIntTextInputFormatter(this.max);

  final int max;

  @override
  TextEditingValue formatEditUpdate(
    TextEditingValue oldValue,
    TextEditingValue newValue,
  ) {
    if (newValue.text.isEmpty) return newValue;
    final parsed = int.tryParse(newValue.text);
    if (parsed == null) return oldValue;
    if (parsed > max) {
      final clamped = max.toString();
      return TextEditingValue(
        text: clamped,
        selection: TextSelection.collapsed(offset: clamped.length),
      );
    }
    return newValue;
  }
}

/// Card for configuring non-destructive Pace Override in either overall or
/// per-Pace Split mode.
class PaceOverrideCard extends StatelessWidget {
  const PaceOverrideCard({
    super.key,
    required this.isEnabled,
    required this.mode,
    required this.unitSystem,
    required this.overallMinutesController,
    required this.overallSecondsController,
    required this.onModeChanged,
    required this.onOverallPaceChanged,
    required this.onClearOverall,
    required this.splits,
    required this.splitMinutesControllers,
    required this.splitSecondsControllers,
    required this.onSplitPaceChanged,
    required this.onResetSplit,
    required this.onClearAllSplits,
    required this.onResetSplitUnit,
    this.splitDisplayUnits,
    this.effectiveSummary,
    this.hasActiveOverallOverride = false,
    this.hasActiveSplitOverrides = false,
    this.hasSplitUnitMismatch = false,
    this.savedSplitLengthLabel,
    this.currentSplitLengthLabel,
    this.overallPaceErrorText,
    this.splitErrorTexts = const {},
  });

  final bool isEnabled;
  final PaceOverrideMode mode;
  final UnitSystem unitSystem;
  final UnitSystem? splitDisplayUnits;
  final ActivitySummary? effectiveSummary;
  final TextEditingController overallMinutesController;
  final TextEditingController overallSecondsController;
  final ValueChanged<PaceOverrideMode> onModeChanged;
  final VoidCallback onOverallPaceChanged;
  final VoidCallback onClearOverall;
  final bool hasActiveOverallOverride;
  final String? overallPaceErrorText;

  final List<PaceSplit> splits;
  final Map<int, TextEditingController> splitMinutesControllers;
  final Map<int, TextEditingController> splitSecondsControllers;
  final Map<int, String?> splitErrorTexts;
  final ValueChanged<int> onSplitPaceChanged;
  final ValueChanged<int> onResetSplit;
  final VoidCallback onClearAllSplits;
  final VoidCallback onResetSplitUnit;
  final bool hasActiveSplitOverrides;
  final bool hasSplitUnitMismatch;
  final String? savedSplitLengthLabel;
  final String? currentSplitLengthLabel;

  static final List<TextInputFormatter> _minuteFormatters = [
    FilteringTextInputFormatter.digitsOnly,
    LengthLimitingTextInputFormatter(3),
  ];

  static final List<TextInputFormatter> _secondFormatters = [
    FilteringTextInputFormatter.digitsOnly,
    LengthLimitingTextInputFormatter(2),
    const _MaxIntTextInputFormatter(59),
  ];

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;

    return Card(
      key: const Key('pace-override-card'),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              'Pace Override',
              style: theme.textTheme.titleSmall,
            ),
            if (!isEnabled)
              Padding(
                key: const Key('pace-override-disabled-hint'),
                padding: const EdgeInsets.only(top: 10),
                child: Container(
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: colors.surfaceContainerHighest,
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Icon(
                        Icons.info_outline,
                        size: 18,
                        color: colors.onSurfaceVariant,
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          'Pace Override requires total distance greater than 0 and at least 2 Trackpoints.',
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: colors.onSurfaceVariant,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            const SizedBox(height: 12),
            SegmentedButton<PaceOverrideMode>(
              key: const Key('pace-override-mode-selector'),
              segments: const [
                ButtonSegment(
                  value: PaceOverrideMode.overall,
                  label: Text('Overall'),
                ),
                ButtonSegment(
                  value: PaceOverrideMode.perSplit,
                  label: Text('Per Pace Split'),
                ),
              ],
              selected: {mode},
              onSelectionChanged: isEnabled
                  ? (selected) {
                      if (selected.isNotEmpty) {
                        onModeChanged(selected.first);
                      }
                    }
                  : null,
            ),
            const SizedBox(height: 14),
            if (mode == PaceOverrideMode.overall)
              _buildOverallSection(context, theme, colors)
            else
              _buildPerSplitSection(context, theme, colors),
          ],
        ),
      ),
    );
  }

  Widget _buildOverallSection(
    BuildContext context,
    ThemeData theme,
    ColorScheme colors,
  ) {
    final showClear = hasActiveOverallOverride ||
        overallMinutesController.text.isNotEmpty ||
        overallSecondsController.text.isNotEmpty;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            Expanded(
              child: TextField(
                key: const Key('pace-overall-min-field'),
                controller: overallMinutesController,
                enabled: isEnabled,
                keyboardType: TextInputType.number,
                inputFormatters: _minuteFormatters,
                onChanged: (_) => onOverallPaceChanged(),
                decoration: const InputDecoration(
                  labelText: 'Minutes',
                  hintText: '0',
                  border: OutlineInputBorder(),
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 8),
              child: Text(
                ':',
                style: theme.textTheme.titleMedium,
              ),
            ),
            Expanded(
              child: TextField(
                key: const Key('pace-overall-sec-field'),
                controller: overallSecondsController,
                enabled: isEnabled,
                keyboardType: TextInputType.number,
                inputFormatters: _secondFormatters,
                onChanged: (_) => onOverallPaceChanged(),
                decoration: const InputDecoration(
                  labelText: 'Seconds',
                  hintText: '00',
                  border: OutlineInputBorder(),
                ),
              ),
            ),
            const SizedBox(width: 8),
            Text(
              paceUnitLabel(unitSystem),
              style: theme.textTheme.bodyMedium?.copyWith(
                color: colors.onSurfaceVariant,
              ),
            ),
            if (showClear)
              IconButton(
                key: const Key('clear-pace-override-button'),
                tooltip: 'Clear Pace Override',
                icon: const Icon(Icons.clear),
                onPressed: isEnabled ? onClearOverall : null,
              ),
          ],
        ),
        if (overallPaceErrorText != null && overallPaceErrorText!.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(top: 6),
            child: Text(
              overallPaceErrorText!,
              key: const Key('pace-overall-error-text'),
              style: theme.textTheme.bodySmall?.copyWith(color: colors.error),
            ),
          ),
      ],
    );
  }

  Widget _buildPerSplitSection(
    BuildContext context,
    ThemeData theme,
    ColorScheme colors,
  ) {
    final effectiveSplitUnits = splitDisplayUnits ?? unitSystem;
    final effectiveSavedLabel = savedSplitLengthLabel ??
        (effectiveSplitUnits == UnitSystem.imperial ? '1 mi' : '1 km');
    final effectiveCurrentLabel = currentSplitLengthLabel ??
        (unitSystem == UnitSystem.imperial ? '1 mi' : '1 km');

    final avgPace = effectiveSummary?.avgPaceSecondsPerKm;
    final avgPaceText = (avgPace != null && avgPace.isFinite && avgPace > 0)
        ? formatPace(avgPace, units: unitSystem)
        : '—';
    final duration = effectiveSummary?.duration;
    final durationText = duration != null ? formatDuration(duration) : '—';

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (hasSplitUnitMismatch)
          Padding(
            key: const Key('pace-split-unit-mismatch-banner'),
            padding: const EdgeInsets.only(bottom: 12),
            child: Container(
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: colors.tertiaryContainer,
                borderRadius: BorderRadius.circular(8),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Icon(
                        Icons.info_outline,
                        size: 18,
                        color: colors.onTertiaryContainer,
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          'Saved Pace Splits use $effectiveSavedLabel slices (current unit is $effectiveCurrentLabel).',
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: colors.onTertiaryContainer,
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  Align(
                    alignment: Alignment.centerRight,
                    child: OutlinedButton(
                      key: const Key('pace-split-reset-unit-button'),
                      onPressed: isEnabled ? onResetSplitUnit : null,
                      child: Text('Switch to $effectiveCurrentLabel'),
                    ),
                  ),
                ],
              ),
            ),
          ),
        Row(
          key: const Key('pace-split-summary-row'),
          children: [
            Expanded(
              child: Text(
                'Avg $avgPaceText • $durationText',
                style: theme.textTheme.bodySmall?.copyWith(
                  color: colors.onSurfaceVariant,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
            if (hasActiveSplitOverrides)
              TextButton.icon(
                key: const Key('clear-all-pace-splits-button'),
                onPressed: isEnabled ? onClearAllSplits : null,
                icon: const Icon(Icons.clear_all, size: 18),
                label: const Text('Clear All'),
              ),
          ],
        ),
        const SizedBox(height: 6),
        if (splits.isEmpty && isEnabled)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 8),
            child: Text(
              'No Pace Splits available for this Activity.',
              style: theme.textTheme.bodySmall?.copyWith(
                color: colors.onSurfaceVariant,
              ),
            ),
          )
        else
          for (final split in splits)
            _buildSplitRow(
              context,
              theme,
              colors,
              split,
              effectiveSplitUnits,
            ),
      ],
    );
  }

  Widget _buildSplitRow(
    BuildContext context,
    ThemeData theme,
    ColorScheme colors,
    PaceSplit split,
    UnitSystem effectiveSplitUnits,
  ) {
    final minController = splitMinutesControllers[split.index];
    final secController = splitSecondsControllers[split.index];
    final errorText = splitErrorTexts[split.index];
    final hasRowText = (minController?.text.isNotEmpty ?? false) ||
        (secController?.text.isNotEmpty ?? false);
    final showReset = split.isOverridden || hasRowText;

    final naturalPace = split.sourcePaceSecondsPerKm;
    final ({int minutes, int seconds})? naturalSplit =
        (naturalPace != null && naturalPace.isFinite && naturalPace > 0)
            ? splitPaceMinutesSeconds(naturalPace, units: effectiveSplitUnits)
            : null;
    final minHint = naturalSplit != null ? '${naturalSplit.minutes}' : '--';
    final secHint = naturalSplit != null
        ? naturalSplit.seconds.toString().padLeft(2, '0')
        : '--';

    return Padding(
      key: Key('pace-split-row-${split.index}'),
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Split ${split.index}',
                      style: theme.textTheme.bodyMedium?.copyWith(
                        fontWeight: split.isOverridden
                            ? FontWeight.w600
                            : FontWeight.w500,
                      ),
                    ),
                    Text(
                      formatDistance(
                        split.distanceMeters,
                        units: effectiveSplitUnits,
                      ),
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: colors.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              ),
              SizedBox(
                width: 54,
                child: TextField(
                  key: Key('pace-split-${split.index}-min-field'),
                  controller: minController,
                  enabled: isEnabled,
                  keyboardType: TextInputType.number,
                  inputFormatters: _minuteFormatters,
                  textAlign: TextAlign.center,
                  onChanged: (_) => onSplitPaceChanged(split.index),
                  decoration: InputDecoration(
                    isDense: true,
                    contentPadding: const EdgeInsets.symmetric(
                      horizontal: 6,
                      vertical: 10,
                    ),
                    hintText: minHint,
                    border: const OutlineInputBorder(),
                  ),
                ),
              ),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 4),
                child: Text(':', style: theme.textTheme.bodyMedium),
              ),
              SizedBox(
                width: 54,
                child: TextField(
                  key: Key('pace-split-${split.index}-sec-field'),
                  controller: secController,
                  enabled: isEnabled,
                  keyboardType: TextInputType.number,
                  inputFormatters: _secondFormatters,
                  textAlign: TextAlign.center,
                  onChanged: (_) => onSplitPaceChanged(split.index),
                  decoration: InputDecoration(
                    isDense: true,
                    contentPadding: const EdgeInsets.symmetric(
                      horizontal: 6,
                      vertical: 10,
                    ),
                    hintText: secHint,
                    border: const OutlineInputBorder(),
                  ),
                ),
              ),
              const SizedBox(width: 6),
              Text(
                paceUnitLabel(effectiveSplitUnits),
                style: theme.textTheme.bodySmall?.copyWith(
                  color: colors.onSurfaceVariant,
                ),
              ),
              if (showReset)
                IconButton(
                  key: Key('pace-split-${split.index}-reset-button'),
                  tooltip: 'Reset Split ${split.index}',
                  padding: EdgeInsets.zero,
                  constraints: const BoxConstraints.tightFor(
                    width: 32,
                    height: 32,
                  ),
                  icon: const Icon(Icons.refresh, size: 18),
                  onPressed: isEnabled ? () => onResetSplit(split.index) : null,
                )
              else
                const SizedBox(width: 32),
            ],
          ),
          if (errorText != null && errorText.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 4),
              child: Text(
                errorText,
                style: theme.textTheme.bodySmall?.copyWith(color: colors.error),
              ),
            ),
        ],
      ),
    );
  }
}
