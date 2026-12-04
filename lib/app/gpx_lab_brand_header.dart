import 'package:flutter/material.dart';

import 'gpx_lab_assets.dart';
import 'gpx_lab_theme.dart';

/// Dedicated mascot-first brand header for **GPX Lab**, defaulting to the
/// bundled geometric fox logo mark while accepting an optional custom [logo]
/// override for specialized hero contexts.
class GpxLabBrandHeader extends StatelessWidget {
  const GpxLabBrandHeader({
    super.key,
    this.logo,
    this.title = GpxLabTheme.appName,
    this.subtitle = GpxLabTheme.appTagline,
  });

  final Widget? logo;
  final String title;
  final String subtitle;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;

    return Column(
      key: const Key('brand-header'),
      mainAxisSize: MainAxisSize.min,
      children: [
        KeyedSubtree(
          key: const Key('brand-logo-slot'),
          child: logo ??
              const GpxLabLogoMark(
                key: Key('brand-logo-mark'),
                size: 80,
              ),
        ),
        const SizedBox(height: 16),
        Text(
          title,
          textAlign: TextAlign.center,
          style: theme.textTheme.headlineMedium?.copyWith(
            fontWeight: FontWeight.w800,
            letterSpacing: -0.5,
          ),
        ),
        const SizedBox(height: 8),
        Text(
          subtitle,
          textAlign: TextAlign.center,
          style: theme.textTheme.bodyMedium?.copyWith(
            color: colors.onSurfaceVariant,
          ),
        ),
      ],
    );
  }
}
