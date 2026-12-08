import 'dart:convert';

T? _enumByName<T extends Enum>(List<T> values, Object? raw) {
  if (raw is! String) return null;
  for (final value in values) {
    if (value.name == raw) return value;
  }
  return null;
}

/// Display unit system for distances, elevations, and paces.
enum UnitSystem {
  metric,
  imperial,
}

/// User-selected visual theme preference for GPX Lab.
enum AppThemeMode {
  system,
  light,
  dark,
}

/// Ink polarity for rendering an Activity Sticker over dark or light media.
enum StickerInkMode {
  darkBackground,
  lightBackground,
}

/// Accent palette preset for an Activity Sticker route trace and highlights.
enum StickerAccentPreset {
  skyBlue,
  gpxBlue,
  orange,
  emerald,
  monochrome,
}

/// Persistent user preferences for units, theme, onboarding, health sync, and
/// Activity Sticker appearance defaults.
class AppPreferences {
  const AppPreferences({
    this.schemaVersion = currentSchemaVersion,
    this.unitSystem = UnitSystem.metric,
    this.themeMode = AppThemeMode.system,
    this.onboardingCompleted = false,
    this.healthConnected = false,
    this.stickerInkMode = StickerInkMode.darkBackground,
    this.stickerAccent = StickerAccentPreset.skyBlue,
    this.stickerShowWatermark = true,
  });

  /// Current serialization schema version for [AppPreferences].
  static const int currentSchemaVersion = 1;

  final int schemaVersion;
  final UnitSystem unitSystem;
  final AppThemeMode themeMode;
  final bool onboardingCompleted;
  final bool healthConnected;
  final StickerInkMode stickerInkMode;
  final StickerAccentPreset stickerAccent;
  final bool stickerShowWatermark;

  /// Returns a copy of this preferences instance with the specified overrides.
  AppPreferences copyWith({
    int? schemaVersion,
    UnitSystem? unitSystem,
    AppThemeMode? themeMode,
    bool? onboardingCompleted,
    bool? healthConnected,
    StickerInkMode? stickerInkMode,
    StickerAccentPreset? stickerAccent,
    bool? stickerShowWatermark,
  }) {
    return AppPreferences(
      schemaVersion: schemaVersion ?? this.schemaVersion,
      unitSystem: unitSystem ?? this.unitSystem,
      themeMode: themeMode ?? this.themeMode,
      onboardingCompleted: onboardingCompleted ?? this.onboardingCompleted,
      healthConnected: healthConnected ?? this.healthConnected,
      stickerInkMode: stickerInkMode ?? this.stickerInkMode,
      stickerAccent: stickerAccent ?? this.stickerAccent,
      stickerShowWatermark: stickerShowWatermark ?? this.stickerShowWatermark,
    );
  }

  /// Serializes preferences into a JSON-encodable map.
  Map<String, Object?> toJson() => {
        'version': schemaVersion,
        'unitSystem': unitSystem.name,
        'themeMode': themeMode.name,
        'onboardingCompleted': onboardingCompleted,
        'healthConnected': healthConnected,
        'stickerInkMode': stickerInkMode.name,
        'stickerAccent': stickerAccent.name,
        'stickerShowWatermark': stickerShowWatermark,
      };

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    return other is AppPreferences &&
        other.schemaVersion == schemaVersion &&
        other.unitSystem == unitSystem &&
        other.themeMode == themeMode &&
        other.onboardingCompleted == onboardingCompleted &&
        other.healthConnected == healthConnected &&
        other.stickerInkMode == stickerInkMode &&
        other.stickerAccent == stickerAccent &&
        other.stickerShowWatermark == stickerShowWatermark;
  }

  @override
  int get hashCode => Object.hash(
        schemaVersion,
        unitSystem,
        themeMode,
        onboardingCompleted,
        healthConnected,
        stickerInkMode,
        stickerAccent,
        stickerShowWatermark,
      );
}

/// Pure-Dart defensive JSON serialization for [AppPreferences].
class AppPreferencesStore {
  const AppPreferencesStore._();

  /// Encodes [prefs] as a JSON string.
  static String encode(AppPreferences prefs) {
    return jsonEncode(prefs.toJson());
  }

  /// Decodes [rawJson] into [AppPreferences], falling back to defaults on null,
  /// empty, corrupt, or non-object JSON, and per-field for invalid field values.
  static AppPreferences decode(String? rawJson) {
    if (rawJson == null || rawJson.trim().isEmpty) {
      return const AppPreferences();
    }
    try {
      final decoded = jsonDecode(rawJson);
      if (decoded is! Map) {
        return const AppPreferences();
      }

      final rawVersion = decoded['version'];
      final schemaVersion = rawVersion is int && rawVersion > 0
          ? rawVersion
          : AppPreferences.currentSchemaVersion;

      final unitSystem =
          _enumByName(UnitSystem.values, decoded['unitSystem']) ??
              UnitSystem.metric;
      final themeMode =
          _enumByName(AppThemeMode.values, decoded['themeMode']) ??
              AppThemeMode.system;

      final rawOnboarding = decoded['onboardingCompleted'];
      final onboardingCompleted =
          rawOnboarding is bool ? rawOnboarding : false;

      final rawHealth = decoded['healthConnected'];
      final healthConnected = rawHealth is bool ? rawHealth : false;

      final stickerInkMode =
          _enumByName(StickerInkMode.values, decoded['stickerInkMode']) ??
              StickerInkMode.darkBackground;
      final stickerAccent =
          _enumByName(StickerAccentPreset.values, decoded['stickerAccent']) ??
              StickerAccentPreset.skyBlue;

      final rawStickerShowWatermark = decoded['stickerShowWatermark'];
      final stickerShowWatermark =
          rawStickerShowWatermark is bool ? rawStickerShowWatermark : true;

      return AppPreferences(
        schemaVersion: schemaVersion,
        unitSystem: unitSystem,
        themeMode: themeMode,
        onboardingCompleted: onboardingCompleted,
        healthConnected: healthConnected,
        stickerInkMode: stickerInkMode,
        stickerAccent: stickerAccent,
        stickerShowWatermark: stickerShowWatermark,
      );
    } catch (_) {
      return const AppPreferences();
    }
  }
}
