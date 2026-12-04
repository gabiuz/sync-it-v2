import 'package:flutter/material.dart';

/// Shows the plain-English **Quick Guide** bottom sheet summarizing the four
/// core **GPX Lab** workflows.
Future<void> showQuickGuideSheet(BuildContext context) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    showDragHandle: true,
    builder: (sheetContext) {
      final theme = Theme.of(sheetContext);
      final textTheme = theme.textTheme;
      final colors = theme.colorScheme;

      return SingleChildScrollView(
        key: const Key('quick-guide-sheet'),
        padding: const EdgeInsets.fromLTRB(20, 4, 20, 24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text('Quick Guide', style: textTheme.titleLarge),
            const SizedBox(height: 4),
            Text(
              'Four ways to inspect, fix, and export your workout files offline.',
              style: textTheme.bodyMedium?.copyWith(
                color: colors.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: 16),
            const _QuickGuideItem(
              icon: Icons.file_open_outlined,
              title: 'Import an Activity File',
              description:
                  'Open a .gpx, .tcx, .fit, or .kml file via + or Share / Open With from another app.',
            ),
            const SizedBox(height: 10),
            const _QuickGuideItem(
              icon: Icons.favorite_outline,
              title: 'Import from Apple Health or Health Connect',
              description:
                  'Pull a recent Health Workout or fill missing heart rate and calories onto an imported file.',
            ),
            const SizedBox(height: 10),
            const _QuickGuideItem(
              icon: Icons.layers_outlined,
              title: 'Combine or Stitch Multiple Files',
              description:
                  'Blend overlapping sensor files onto one timeline, or stitch back-to-back parts into a single activity.',
            ),
            const SizedBox(height: 10),
            const _QuickGuideItem(
              icon: Icons.upload_file_outlined,
              title: 'Fix Strava Tax & Export',
              description:
                  'Adjust distance override, edit title or channels, and save or share a clean Export File for manual upload.',
            ),
          ],
        ),
      );
    },
  );
}

class _QuickGuideItem extends StatelessWidget {
  const _QuickGuideItem({
    required this.icon,
    required this.title,
    required this.description,
  });

  final IconData icon;
  final String title;
  final String description;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;

    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: colors.surfaceContainerLow,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: colors.outlineVariant),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: 36,
            height: 36,
            decoration: BoxDecoration(
              color: colors.primaryContainer,
              borderRadius: BorderRadius.circular(10),
            ),
            alignment: Alignment.center,
            child: Icon(icon, size: 20, color: colors.primary),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: theme.textTheme.titleSmall?.copyWith(
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  description,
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
