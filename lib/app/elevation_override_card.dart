import 'package:flutter/material.dart';

import 'activity_formatters.dart';

/// Card for configuring non-destructive Elevation Override (Target Elevation Gain
/// scaling and Baseline Altitude Offset) on an Activity.
class ElevationOverrideCard extends StatelessWidget {
  const ElevationOverrideCard({
    super.key,
    required this.gainController,
    required this.offsetController,
    required this.unitSystem,
    required this.isElevationStripped,
    required this.onGainChanged,
    required this.onClearGain,
    required this.onOffsetChanged,
    required this.onClearOffset,
    this.hasGainOverride = false,
    this.hasOffsetOverride = false,
    this.hasActiveOverride = false,
    this.tagBarometricCreator = true,
    this.isDeviceInfoCleared = false,
    this.onTagBarometricCreatorChanged,
    this.gainErrorText,
    this.offsetErrorText,
  });

  final TextEditingController gainController;
  final TextEditingController offsetController;
  final UnitSystem unitSystem;
  final bool isElevationStripped;
  final ValueChanged<String> onGainChanged;
  final VoidCallback onClearGain;
  final ValueChanged<String> onOffsetChanged;
  final VoidCallback onClearOffset;
  final bool hasGainOverride;
  final bool hasOffsetOverride;
  final bool hasActiveOverride;
  final bool tagBarometricCreator;
  final bool isDeviceInfoCleared;
  final ValueChanged<bool>? onTagBarometricCreatorChanged;
  final String? gainErrorText;
  final String? offsetErrorText;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final unitSuffix = elevationUnitLabel(unitSystem);

    return Card(
      key: const Key('elevation-override-card'),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              'Elevation Override',
              style: theme.textTheme.titleSmall,
            ),
            const SizedBox(height: 12),
            TextField(
              key: const Key('edit-elevation-gain-field'),
              controller: gainController,
              onChanged: onGainChanged,
              keyboardType:
                  const TextInputType.numberWithOptions(decimal: true),
              decoration: InputDecoration(
                labelText: 'Target Elevation Gain ($unitSuffix)',
                hintText: 'Leave empty to keep original elevation gain',
                errorText: gainErrorText,
                border: const OutlineInputBorder(),
                suffixIcon: hasGainOverride || gainController.text.isNotEmpty
                    ? IconButton(
                        key: const Key('clear-elevation-gain-button'),
                        tooltip: 'Clear Target Elevation Gain',
                        icon: const Icon(Icons.clear),
                        onPressed: onClearGain,
                      )
                    : null,
              ),
            ),
            const SizedBox(height: 12),
            TextField(
              key: const Key('edit-elevation-offset-field'),
              controller: offsetController,
              onChanged: onOffsetChanged,
              keyboardType: const TextInputType.numberWithOptions(
                signed: true,
                decimal: true,
              ),
              decoration: InputDecoration(
                labelText: 'Baseline Altitude Offset ($unitSuffix)',
                hintText: 'Signed offset, e.g. +25 or -15',
                errorText: offsetErrorText,
                border: const OutlineInputBorder(),
                suffixIcon:
                    hasOffsetOverride || offsetController.text.isNotEmpty
                        ? IconButton(
                            key: const Key('clear-elevation-offset-button'),
                            tooltip: 'Clear Baseline Altitude Offset',
                            icon: const Icon(Icons.clear),
                            onPressed: onClearOffset,
                          )
                        : null,
              ),
            ),
            if (hasActiveOverride) ...[
              const SizedBox(height: 8),
              SwitchListTile(
                key: const Key('elevation-barometric-creator-switch'),
                contentPadding: EdgeInsets.zero,
                dense: true,
                title: const Text('Tag creator with barometer'),
                subtitle: Text(
                  isDeviceInfoCleared
                      ? 'Disabled while Device / Creator Info is cleared.'
                      : isElevationStripped
                          ? 'Inactive while Elevation Channel is stripped.'
                          : 'Appends "with barometer" on GPX and TCX export so Strava honors Elevation Override.',
                ),
                value: tagBarometricCreator,
                onChanged: (isElevationStripped || isDeviceInfoCleared)
                    ? null
                    : onTagBarometricCreatorChanged,
              ),
            ],
            if (isElevationStripped)
              Padding(
                key: const Key('elevation-override-stripped-note'),
                padding: const EdgeInsets.only(top: 12),
                child: Container(
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: colors.tertiaryContainer,
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Row(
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
                          'Elevation Channel stripping is enabled and takes precedence over Elevation Override on export.',
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: colors.onTertiaryContainer,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}
