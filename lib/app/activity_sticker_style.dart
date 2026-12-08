import 'package:flutter/widgets.dart';
import 'package:phosphoricons_flutter/phosphoricons_flutter.dart';

import '../core/core_engine.dart';

/// Visual polarity, accent color, and watermark settings for rendering an
/// Activity Sticker.
@immutable
class ActivityStickerAppearance {
  const ActivityStickerAppearance({
    this.inkMode = StickerInkMode.darkBackground,
    this.accent = StickerAccentPreset.skyBlue,
    this.showWatermark = true,
  });

  final StickerInkMode inkMode;
  final StickerAccentPreset accent;
  final bool showWatermark;

  ActivityStickerAppearance copyWith({
    StickerInkMode? inkMode,
    StickerAccentPreset? accent,
    bool? showWatermark,
  }) {
    return ActivityStickerAppearance(
      inkMode: inkMode ?? this.inkMode,
      accent: accent ?? this.accent,
      showWatermark: showWatermark ?? this.showWatermark,
    );
  }

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    return other is ActivityStickerAppearance &&
        other.inkMode == inkMode &&
        other.accent == accent &&
        other.showWatermark == showWatermark;
  }

  @override
  int get hashCode => Object.hash(inkMode, accent, showWatermark);
}

/// Maps each canonical [SportType] to its approved Phosphor Regular icon.
IconData sportTypePhosphorIcon(SportType sportType) => switch (sportType) {
      SportType.running => PhosphorIconsRegular.sneakerMove,
      SportType.cycling => PhosphorIconsRegular.bicycle,
      SportType.walking => PhosphorIconsRegular.personSimpleWalk,
      SportType.hiking => PhosphorIconsRegular.personSimpleHike,
      SportType.swimming => PhosphorIconsRegular.personSimpleSwim,
      SportType.other => PhosphorIconsRegular.path,
    };

/// Scoped typography and ink tokens for rendering Activity Stickers in bundled
/// SIL OFL `Inter` with tabular numerals.
@immutable
class ActivityStickerPalette {
  const ActivityStickerPalette({
    required this.inkMode,
    required this.primaryInk,
    required this.mutedInk,
    required this.accentColor,
    required this.dividerColor,
    required this.textShadows,
    required this.routeShadowColor,
  });

  static const String fontFamily = 'Inter';
  static const List<FontFeature> tabularFigures = <FontFeature>[
    FontFeature.tabularFigures(),
  ];

  static const Color darkInkPrimary = Color(0xFFF8FAFC);
  static final Color darkInkMuted =
      const Color(0xFFCBD5E1).withValues(alpha: 0.88);
  static const Color lightInkPrimary = Color(0xFF0F172A);
  static const Color lightInkMuted = Color(0xFF475569);

  static const List<Shadow> _darkInkShadows = <Shadow>[
    Shadow(
      color: Color(0x66000000),
      blurRadius: 6,
      offset: Offset(0, 1),
    ),
  ];

  final StickerInkMode inkMode;
  final Color primaryInk;
  final Color mutedInk;
  final Color accentColor;
  final Color dividerColor;
  final List<Shadow> textShadows;
  final Color? routeShadowColor;

  /// Resolves ink, accent, and shadow tokens from [appearance].
  factory ActivityStickerPalette.fromAppearance(
    ActivityStickerAppearance appearance,
  ) {
    final isDarkBg = appearance.inkMode == StickerInkMode.darkBackground;
    final primary = isDarkBg ? darkInkPrimary : lightInkPrimary;
    final muted = isDarkBg ? darkInkMuted : lightInkMuted;
    final accent = switch (appearance.accent) {
      StickerAccentPreset.skyBlue => const Color(0xFF38BDF8),
      StickerAccentPreset.gpxBlue => const Color(0xFF1D63ED),
      StickerAccentPreset.orange => const Color(0xFFFC4C02),
      StickerAccentPreset.emerald => const Color(0xFF10B981),
      StickerAccentPreset.monochrome => primary,
    };

    return ActivityStickerPalette(
      inkMode: appearance.inkMode,
      primaryInk: primary,
      mutedInk: muted,
      accentColor: accent,
      dividerColor: primary.withValues(alpha: isDarkBg ? 0.35 : 0.22),
      textShadows: isDarkBg ? _darkInkShadows : const <Shadow>[],
      routeShadowColor: isDarkBg ? const Color(0x55000000) : null,
    );
  }

  /// Builds an Activity Sticker [TextStyle] strictly scoped to bundled `Inter`
  /// with `FontFeature.tabularFigures()`.
  TextStyle textStyle({
    required double fontSize,
    FontWeight fontWeight = FontWeight.w700,
    Color? color,
    double? letterSpacing,
    double? height,
  }) {
    return TextStyle(
      fontFamily: fontFamily,
      fontFeatures: tabularFigures,
      fontSize: fontSize,
      fontWeight: fontWeight,
      color: color ?? primaryInk,
      letterSpacing: letterSpacing,
      height: height,
      shadows: textShadows,
    );
  }
}
