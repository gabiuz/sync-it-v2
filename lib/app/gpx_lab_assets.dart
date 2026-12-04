import 'package:flutter/material.dart';
import 'package:flutter_svg/flutter_svg.dart';

/// Centralized registry of GPX Lab bundled visual assets and reserved
/// onboarding asset namespaces.
abstract final class GpxLabAssets {
  /// Primary mascot-first vector logo for light cool-slate surfaces (`#F8FAFC`).
  static const String logo = 'assets/branding/gpx_lab_logo.svg';

  /// Theme-adapted mascot-first vector logo for dark cool-slate surfaces (`#0B1120`).
  static const String logoDark = 'assets/branding/gpx_lab_logo_dark.svg';

  /// Reserved onboarding asset directory for upcoming `OnboardingVisuals` artwork.
  static const String onboardingDir = 'assets/onboarding/';

  /// Every runtime-bundled visual asset path; verified against `rootBundle` in tests.
  static const List<String> allBundledAssets = <String>[
    logo,
    logoDark,
  ];
}

/// Renders GPX Lab's mascot-first geometric fox logo mark, automatically
/// adapting stroke contrast for light and dark themes.
class GpxLabLogoMark extends StatelessWidget {
  const GpxLabLogoMark({
    super.key,
    this.size = 72,
    this.semanticLabel = 'GPX Lab logo',
  });

  final double size;
  final String semanticLabel;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return SvgPicture.asset(
      isDark ? GpxLabAssets.logoDark : GpxLabAssets.logo,
      width: size,
      height: size,
      fit: BoxFit.contain,
      semanticsLabel: semanticLabel,
    );
  }
}
