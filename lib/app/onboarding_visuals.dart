import 'package:flutter/material.dart';

import 'gpx_lab_theme.dart';

/// Drop-in visual slots for the four **GPX Lab** onboarding steps so custom
/// artwork or illustrations can plug in without modifying onboarding flow logic.
@immutable
class OnboardingVisuals {
  const OnboardingVisuals({
    this.welcomeVisual,
    this.unitsAndThemeVisual,
    this.healthAccessVisual,
    this.accountVisual,
  });

  final WidgetBuilder? welcomeVisual;
  final WidgetBuilder? unitsAndThemeVisual;
  final WidgetBuilder? healthAccessVisual;
  final WidgetBuilder? accountVisual;

  /// Builds the Welcome step visual slot, falling back to a theme-aware
  /// placeholder when [welcomeVisual] is not provided.
  Widget buildWelcomeVisual(BuildContext context) {
    final brand = GpxLabBrandColors.of(context);
    return _buildSlot(
      context,
      slotKey: const Key('onboarding-visual-welcome-slot'),
      placeholderKey: const Key('onboarding-visual-welcome-placeholder'),
      customBuilder: welcomeVisual,
      primaryIcon: Icons.route_rounded,
      secondaryIcon: Icons.tune_rounded,
      accentColor: brand.routeLine,
    );
  }

  /// Builds the Units & Theme step visual slot, falling back to a theme-aware
  /// placeholder when [unitsAndThemeVisual] is not provided.
  Widget buildUnitsAndThemeVisual(BuildContext context) {
    final brand = GpxLabBrandColors.of(context);
    return _buildSlot(
      context,
      slotKey: const Key('onboarding-visual-units-theme-slot'),
      placeholderKey: const Key('onboarding-visual-units-theme-placeholder'),
      customBuilder: unitsAndThemeVisual,
      primaryIcon: Icons.straighten_rounded,
      secondaryIcon: Icons.palette_outlined,
      accentColor: brand.pace,
    );
  }

  /// Builds the Health Access step visual slot, falling back to a theme-aware
  /// placeholder when [healthAccessVisual] is not provided.
  Widget buildHealthAccessVisual(BuildContext context) {
    final brand = GpxLabBrandColors.of(context);
    return _buildSlot(
      context,
      slotKey: const Key('onboarding-visual-health-slot'),
      placeholderKey: const Key('onboarding-visual-health-placeholder'),
      customBuilder: healthAccessVisual,
      primaryIcon: Icons.favorite_rounded,
      secondaryIcon: Icons.monitor_heart_outlined,
      accentColor: brand.heartRate,
    );
  }

  /// Builds the Account step visual slot, falling back to a theme-aware
  /// placeholder when [accountVisual] is not provided.
  Widget buildAccountVisual(BuildContext context) {
    final brand = GpxLabBrandColors.of(context);
    return _buildSlot(
      context,
      slotKey: const Key('onboarding-visual-account-slot'),
      placeholderKey: const Key('onboarding-visual-account-placeholder'),
      customBuilder: accountVisual,
      primaryIcon: Icons.cloud_done_outlined,
      secondaryIcon: Icons.verified_user_outlined,
      accentColor: brand.elevation,
    );
  }

  Widget _buildSlot(
    BuildContext context, {
    required Key slotKey,
    required Key placeholderKey,
    required WidgetBuilder? customBuilder,
    required IconData primaryIcon,
    required IconData secondaryIcon,
    required Color accentColor,
  }) {
    return KeyedSubtree(
      key: slotKey,
      child: customBuilder?.call(context) ??
          _DefaultStepIllustration(
            placeholderKey: placeholderKey,
            primaryIcon: primaryIcon,
            secondaryIcon: secondaryIcon,
            accentColor: accentColor,
          ),
    );
  }
}

class _DefaultStepIllustration extends StatelessWidget {
  const _DefaultStepIllustration({
    required this.placeholderKey,
    required this.primaryIcon,
    required this.secondaryIcon,
    required this.accentColor,
  });

  final Key placeholderKey;
  final IconData primaryIcon;
  final IconData secondaryIcon;
  final Color accentColor;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final isDark = theme.brightness == Brightness.dark;

    return Container(
      key: placeholderKey,
      width: 120,
      height: 104,
      decoration: BoxDecoration(
        color: accentColor.withValues(alpha: isDark ? 0.16 : 0.10),
        borderRadius: BorderRadius.circular(24),
        border: Border.all(
          color: accentColor.withValues(alpha: 0.28),
        ),
      ),
      child: Stack(
        alignment: Alignment.center,
        children: [
          Icon(
            primaryIcon,
            size: 42,
            color: accentColor,
          ),
          Positioned(
            right: 12,
            bottom: 10,
            child: Container(
              width: 32,
              height: 32,
              decoration: BoxDecoration(
                color: colors.surfaceContainerLowest,
                shape: BoxShape.circle,
                border: Border.all(
                  color: colors.outlineVariant,
                ),
              ),
              alignment: Alignment.center,
              child: Icon(
                secondaryIcon,
                size: 18,
                color: accentColor,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
