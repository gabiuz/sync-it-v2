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

/// Persistent user preferences for units, theme, onboarding, and health sync.
class AppPreferences {
  const AppPreferences({
    this.schemaVersion = currentSchemaVersion,
    this.unitSystem = UnitSystem.metric,
    this.themeMode = AppThemeMode.system,
    this.onboardingCompleted = false,
    this.healthConnected = false,
  });

  /// Current serialization schema version for [AppPreferences].
  static const int currentSchemaVersion = 1;

  final int schemaVersion;
  final UnitSystem unitSystem;
  final AppThemeMode themeMode;
  final bool onboardingCompleted;
  final bool healthConnected;

  /// Returns a copy of this preferences instance with the specified overrides.
  AppPreferences copyWith({
    int? schemaVersion,
    UnitSystem? unitSystem,
    AppThemeMode? themeMode,
    bool? onboardingCompleted,
    bool? healthConnected,
  }) {
    return AppPreferences(
      schemaVersion: schemaVersion ?? this.schemaVersion,
      unitSystem: unitSystem ?? this.unitSystem,
      themeMode: themeMode ?? this.themeMode,
      onboardingCompleted: onboardingCompleted ?? this.onboardingCompleted,
      healthConnected: healthConnected ?? this.healthConnected,
    );
  }

  /// Serializes preferences into a JSON-encodable map.
  Map<String, Object?> toJson() => {
        'version': schemaVersion,
        'unitSystem': unitSystem.name,
        'themeMode': themeMode.name,
        'onboardingCompleted': onboardingCompleted,
        'healthConnected': healthConnected,
      };

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    return other is AppPreferences &&
        other.schemaVersion == schemaVersion &&
        other.unitSystem == unitSystem &&
        other.themeMode == themeMode &&
        other.onboardingCompleted == onboardingCompleted &&
        other.healthConnected == healthConnected;
  }

  @override
  int get hashCode => Object.hash(
        schemaVersion,
        unitSystem,
        themeMode,
        onboardingCompleted,
        healthConnected,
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

      return AppPreferences(
        schemaVersion: schemaVersion,
        unitSystem: unitSystem,
        themeMode: themeMode,
        onboardingCompleted: onboardingCompleted,
        healthConnected: healthConnected,
      );
    } catch (_) {
      return const AppPreferences();
    }
  }
}
