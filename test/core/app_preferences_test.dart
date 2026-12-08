import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:gpx_lab/core/core_engine.dart';

void main() {
  group('AppPreferences Core Engine Seam', () {
    test('defaults to Metric, System theme, onboarding incomplete, and health disconnected', () {
      const prefs = AppPreferences();
      expect(prefs.schemaVersion, AppPreferences.currentSchemaVersion);
      expect(prefs.unitSystem, UnitSystem.metric);
      expect(prefs.themeMode, AppThemeMode.system);
      expect(prefs.onboardingCompleted, isFalse);
      expect(prefs.healthConnected, isFalse);
    });

    test('round-trips full preferences through CoreEngine JSON encode and decode', () {
      const original = AppPreferences(
        unitSystem: UnitSystem.imperial,
        themeMode: AppThemeMode.dark,
        onboardingCompleted: true,
        healthConnected: true,
      );

      final encoded = CoreEngine.encodeAppPreferences(original);
      final decoded = CoreEngine.decodeAppPreferences(encoded);

      expect(decoded, original);
      expect(decoded.hashCode, original.hashCode);

      final map = jsonDecode(encoded) as Map<String, dynamic>;
      expect(map['version'], AppPreferences.currentSchemaVersion);
      expect(map['unitSystem'], 'imperial');
      expect(map['themeMode'], 'dark');
      expect(map['onboardingCompleted'], isTrue);
      expect(map['healthConnected'], isTrue);
    });

    test('falls back to defaults on null, empty, corrupt, or non-object JSON and per-field on partial/invalid values', () {
      expect(CoreEngine.decodeAppPreferences(null), const AppPreferences());
      expect(CoreEngine.decodeAppPreferences(''), const AppPreferences());
      expect(CoreEngine.decodeAppPreferences('   '), const AppPreferences());
      expect(CoreEngine.decodeAppPreferences('not-json'), const AppPreferences());
      expect(CoreEngine.decodeAppPreferences('["array"]'), const AppPreferences());

      final partial = CoreEngine.decodeAppPreferences(
        '{"version":"bad","unitSystem":"imperial","themeMode":"neon","onboardingCompleted":"yes","healthConnected":true}',
      );
      expect(partial.schemaVersion, AppPreferences.currentSchemaVersion);
      expect(partial.unitSystem, UnitSystem.imperial);
      expect(partial.themeMode, AppThemeMode.system);
      expect(partial.onboardingCompleted, isFalse);
      expect(partial.healthConnected, isTrue);
    });

    test('rejects non-positive schema version and preserves valid positive version', () {
      final zeroVersion = CoreEngine.decodeAppPreferences('{"version":0}');
      expect(zeroVersion.schemaVersion, AppPreferences.currentSchemaVersion);

      final negativeVersion = CoreEngine.decodeAppPreferences('{"version":-2}');
      expect(negativeVersion.schemaVersion, AppPreferences.currentSchemaVersion);

      final validVersion = CoreEngine.decodeAppPreferences('{"version":2}');
      expect(validVersion.schemaVersion, 2);
    });

    test('supports copyWith and equality across all fields', () {
      const base = AppPreferences();
      final updated = base.copyWith(
        schemaVersion: 2,
        unitSystem: UnitSystem.imperial,
        themeMode: AppThemeMode.light,
        onboardingCompleted: true,
        healthConnected: true,
      );

      expect(updated.schemaVersion, 2);
      expect(updated.unitSystem, UnitSystem.imperial);
      expect(updated.themeMode, AppThemeMode.light);
      expect(updated.onboardingCompleted, isTrue);
      expect(updated.healthConnected, isTrue);
      expect(updated == base, isFalse);
      expect(base.copyWith(), base);
    });

    test('defaults sticker preferences when omitted from legacy JSON', () {
      const legacyJson =
          '{"version":1,"unitSystem":"imperial","themeMode":"dark","onboardingCompleted":true,"healthConnected":true}';
      final decoded = CoreEngine.decodeAppPreferences(legacyJson);

      expect(decoded.unitSystem, UnitSystem.imperial);
      expect(decoded.stickerInkMode, StickerInkMode.darkBackground);
      expect(decoded.stickerAccent, StickerAccentPreset.skyBlue);
      expect(decoded.stickerShowWatermark, isTrue);
    });

    test('round-trips sticker ink mode, accent preset, and watermark flag', () {
      const prefs = AppPreferences(
        unitSystem: UnitSystem.metric,
        stickerInkMode: StickerInkMode.lightBackground,
        stickerAccent: StickerAccentPreset.orange,
        stickerShowWatermark: false,
      );
      final decoded = CoreEngine.decodeAppPreferences(
        CoreEngine.encodeAppPreferences(prefs),
      );

      expect(decoded, equals(prefs));
      expect(decoded.hashCode, equals(prefs.hashCode));
    });

    test('falls back per-field when sticker preference JSON values are invalid', () {
      const corrupt =
          '{"version":1,"stickerInkMode":"neon","stickerAccent":42,"stickerShowWatermark":"nope"}';
      final decoded = CoreEngine.decodeAppPreferences(corrupt);

      expect(decoded.stickerInkMode, StickerInkMode.darkBackground);
      expect(decoded.stickerAccent, StickerAccentPreset.skyBlue);
      expect(decoded.stickerShowWatermark, isTrue);
    });

    test('supports copyWith and equality for sticker preferences', () {
      const base = AppPreferences();
      final updated = base.copyWith(
        stickerInkMode: StickerInkMode.lightBackground,
        stickerAccent: StickerAccentPreset.emerald,
        stickerShowWatermark: false,
      );

      expect(updated.stickerInkMode, StickerInkMode.lightBackground);
      expect(updated.stickerAccent, StickerAccentPreset.emerald);
      expect(updated.stickerShowWatermark, isFalse);
      expect(updated == base, isFalse);
      expect(
        updated.copyWith(
          stickerInkMode: StickerInkMode.darkBackground,
          stickerAccent: StickerAccentPreset.skyBlue,
          stickerShowWatermark: true,
        ),
        base,
      );
    });
  });
}
