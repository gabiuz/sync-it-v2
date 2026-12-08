import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gpx_lab/app/channel_charts_section.dart';
import 'package:gpx_lab/app/gpx_lab_app.dart';
import 'package:gpx_lab/app/gpx_lab_assets.dart';
import 'package:gpx_lab/app/gpx_lab_brand_header.dart';
import 'package:gpx_lab/app/gpx_lab_theme.dart';
import 'package:gpx_lab/core/core_engine.dart';
import 'package:gpx_lab/port/platform_io_port.dart';

import 'test_helpers.dart';

class _IdleFakePort
    with
        NoOpHealthPortMixin,
        InMemoryAppPreferencesPortMixin,
        NoOpStickerImagePortMixin
    implements PlatformIoPort {
  _IdleFakePort();

  @override
  Future<PickedSourceFile?> pickSourceFile() async => null;

  @override
  Future<List<PickedSourceFile>> pickMultipleSourceFiles() async => const [];

  @override
  Future<bool> saveExportFile({
    required String suggestedFileName,
    required Uint8List bytes,
  }) async =>
      true;

  @override
  Future<void> shareExportFile({
    required String fileName,
    required Uint8List bytes,
  }) async {}

  @override
  Future<bool> isMapTilesAvailable() async => false;

  @override
  Future<void> copyToClipboard(String text) async {}

  @override
  Future<bool> launchExternalUrl(Uri url) async => true;

  @override
  Future<IncomingSourceBatch?> consumeInitialIncomingSources() async => null;

  @override
  Stream<IncomingSourceBatch> get incomingSourceBatches => const Stream.empty();

  @override
  Future<String?> readRecentSessionsIndex({String? accountId}) async => null;

  @override
  Future<void> writeRecentSessionsIndex(
    String json, {
    String? accountId,
  }) async {}

  @override
  Future<void> writeRecentSessionSourceFile({
    required String sessionId,
    required String storedFileName,
    required Uint8List bytes,
    String? accountId,
  }) async {}

  @override
  Future<Uint8List?> readRecentSessionSourceFile({
    required String sessionId,
    required String storedFileName,
    String? accountId,
  }) async =>
      null;

  @override
  Future<void> deleteRecentSessionFiles(
    String sessionId, {
    String? accountId,
  }) async {}

  @override
  Future<void> clearAllRecentSessionFiles({String? accountId}) async {}
}

void main() {
  group('GpxLabAssets', () {
    testWidgets(
      'every bundled asset in GpxLabAssets resolves as a valid SVG from rootBundle',
      (tester) async {
        expect(GpxLabAssets.allBundledAssets, isNotEmpty);
        expect(GpxLabAssets.allBundledAssets, contains(GpxLabAssets.logo));
        expect(GpxLabAssets.allBundledAssets, contains(GpxLabAssets.logoDark));
        expect(GpxLabAssets.onboardingDir, 'assets/onboarding/');

        for (final assetPath in GpxLabAssets.allBundledAssets) {
          final svg = await rootBundle.loadString(assetPath);
          expect(svg.length, greaterThan(128), reason: '$assetPath should not be empty');
          expect(svg.trimLeft().startsWith('<svg'), isTrue, reason: '$assetPath must start with <svg');
          expect(svg, contains('</svg>'), reason: '$assetPath must be a complete SVG document');
        }
      },
    );

    testWidgets('GpxLabLogoMark renders cleanly in both light and dark themes', (tester) async {
      for (final theme in [GpxLabTheme.light(), GpxLabTheme.dark()]) {
        await tester.pumpWidget(
          MaterialApp(
            theme: theme,
            home: const Scaffold(
              body: Center(child: GpxLabLogoMark(size: 72)),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.byType(GpxLabLogoMark), findsOneWidget);
        expect(tester.takeException(), isNull);
      }
    });
  });

  group('GpxLabTheme & GpxLabBrandColors', () {
    test('builds light and dark Material 3 themes seeded with #1D63ED and cool-slate surfaces', () {
      final light = GpxLabTheme.light();
      final dark = GpxLabTheme.dark();

      expect(light.useMaterial3, isTrue);
      expect(light.brightness, Brightness.light);
      expect(light.colorScheme.primary, const Color(0xFF1D63ED));
      expect(light.colorScheme.surface, const Color(0xFFF8FAFC));
      // Cool-slate tint: blue channel exceeds red channel on surfaces.
      expect(light.colorScheme.surface.b, greaterThan(light.colorScheme.surface.r));
      expect(
        light.colorScheme.surfaceContainerLow.b,
        greaterThan(light.colorScheme.surfaceContainerLow.r),
      );

      expect(dark.useMaterial3, isTrue);
      expect(dark.brightness, Brightness.dark);
      expect(dark.colorScheme.surface, const Color(0xFF0B1120));
      expect(dark.colorScheme.surface.b, greaterThan(dark.colorScheme.surface.r));

      // Custom seed hex can drop in cleanly via seedColor parameter.
      final reseeded = GpxLabTheme.light(seedColor: const Color(0xFF0EA5E9));
      expect(reseeded.colorScheme.primary, isNot(equals(const Color(0xFF1D63ED))));
    });

    test('exposes harmonized map and Channel chart accents across light and dark modes', () {
      final lightBrand = GpxLabTheme.light().extension<GpxLabBrandColors>()!;
      final darkBrand = GpxLabTheme.dark().extension<GpxLabBrandColors>()!;

      for (final palette in [lightBrand, darkBrand]) {
        // Coral-red heart rate
        expect(palette.heartRate.r, greaterThan(palette.heartRate.b));
        expect(palette.heartRate.r, greaterThan(palette.heartRate.g));

        // Cobalt / sky-blue route and pace
        expect(palette.routeLine.b, greaterThan(palette.routeLine.r));
        expect(palette.pace.b, greaterThan(palette.pace.r));

        // Teal elevation
        expect(palette.elevation.g, greaterThan(palette.elevation.r));
        expect(palette.elevation.b, greaterThan(palette.elevation.r));
      }

      // ThemeExtension copyWith and lerp round-trip cleanly.
      final mid = lightBrand.lerp(darkBrand, 0.5);
      expect(mid.routeLine, Color.lerp(lightBrand.routeLine, darkBrand.routeLine, 0.5));
      final overridden = lightBrand.copyWith(routeLine: const Color(0xFF2563EB));
      expect(overridden.routeLine, const Color(0xFF2563EB));
      expect(overridden.heartRate, lightBrand.heartRate);
    });

    testWidgets('ChannelChartsSection applies harmonized GpxLabBrandColors in light and dark themes', (tester) async {
      const geometry = ActivityDisplayGeometry(
        routePoints: [],
        heartRateSeries: [
          ChartSample(distanceMeters: 0, elapsedSeconds: 0, value: 145),
          ChartSample(distanceMeters: 500, elapsedSeconds: 150, value: 162),
        ],
        elevationSeries: [
          ChartSample(distanceMeters: 0, elapsedSeconds: 0, value: 12),
          ChartSample(distanceMeters: 500, elapsedSeconds: 150, value: 28),
        ],
        paceSeries: [
          ChartSample(distanceMeters: 0, elapsedSeconds: 0, value: 300),
          ChartSample(distanceMeters: 500, elapsedSeconds: 150, value: 285),
        ],
        sourceTrackpointCount: 2,
      );

      for (final theme in [GpxLabTheme.light(), GpxLabTheme.dark()]) {
        final expected = theme.extension<GpxLabBrandColors>()!;
        await tester.pumpWidget(
          MaterialApp(
            theme: theme,
            home: const Scaffold(
              body: SingleChildScrollView(
                child: ChannelChartsSection(geometry: geometry),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        final hrIcon = tester.widget<Icon>(
          find.descendant(
            of: find.byKey(const Key('chart-heart-rate')),
            matching: find.byIcon(Icons.favorite_outline),
          ),
        );
        final eleIcon = tester.widget<Icon>(
          find.descendant(
            of: find.byKey(const Key('chart-elevation')),
            matching: find.byIcon(Icons.terrain_outlined),
          ),
        );
        final paceIcon = tester.widget<Icon>(
          find.descendant(
            of: find.byKey(const Key('chart-pace')),
            matching: find.byIcon(Icons.speed_outlined),
          ),
        );

        expect(hrIcon.color, expected.heartRate);
        expect(eleIcon.color, expected.elevation);
        expect(paceIcon.color, expected.pace);
      }
    });
  });

  group('GpxLabApp & GpxLabBrandHeader', () {
    testWidgets(
      'GpxLabApp renders mascot-first logo in StartScreen AppBar and brand header across light and dark modes',
      (tester) async {
        await tester.pumpWidget(
          GpxLabApp(platformIoPort: _IdleFakePort()),
        );
        await tester.pumpAndSettle();

        final app = tester.widget<MaterialApp>(find.byType(MaterialApp));
        expect(app.title, 'GPX Lab');
        expect(app.theme?.colorScheme.primary, const Color(0xFF1D63ED));
        expect(app.darkTheme?.colorScheme.surface, const Color(0xFF0B1120));

        expect(find.byType(GpxLabBrandHeader), findsOneWidget);
        expect(find.byKey(const Key('brand-header')), findsOneWidget);
        expect(find.byKey(const Key('brand-logo-slot')), findsOneWidget);
        expect(find.byKey(const Key('brand-logo-mark')), findsOneWidget);
        expect(find.byKey(const Key('brand-persona-slot')), findsNothing);
        expect(
          find.descendant(
            of: find.byType(AppBar),
            matching: find.byKey(const Key('app-bar-brand-logo')),
          ),
          findsOneWidget,
        );
        expect(
          find.descendant(
            of: find.byType(AppBar),
            matching: find.byIcon(Icons.route_rounded),
          ),
          findsNothing,
        );
        expect(find.text('GPX Lab'), findsOneWidget);
        expect(tester.takeException(), isNull);

        // Switch to Dark theme via Settings and verify mascot logo stays clean.
        await tester.tap(find.byKey(const Key('settings-button')));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Dark'));
        await tester.pumpAndSettle();
        Navigator.of(tester.element(find.text('Dark'))).pop();
        await tester.pumpAndSettle();

        expect(find.byKey(const Key('brand-logo-mark')), findsOneWidget);
        expect(
          find.descendant(
            of: find.byType(AppBar),
            matching: find.byKey(const Key('app-bar-brand-logo')),
          ),
          findsOneWidget,
        );
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'GpxLabBrandHeader renders mascot-first default logo in light and dark themes and supports custom logo override',
      (tester) async {
        for (final theme in [GpxLabTheme.light(), GpxLabTheme.dark()]) {
          await tester.pumpWidget(
            MaterialApp(
              theme: theme,
              home: const Scaffold(
                body: GpxLabBrandHeader(),
              ),
            ),
          );
          await tester.pumpAndSettle();

          expect(find.byKey(const Key('brand-logo-slot')), findsOneWidget);
          expect(find.byKey(const Key('brand-logo-mark')), findsOneWidget);
          expect(find.byKey(const Key('brand-logo-placeholder')), findsNothing);
          expect(find.byKey(const Key('brand-persona-slot')), findsNothing);
          expect(tester.takeException(), isNull);
        }

        await tester.pumpWidget(
          MaterialApp(
            theme: GpxLabTheme.light(),
            home: const Scaffold(
              body: GpxLabBrandHeader(
                logo: SizedBox(
                  key: Key('custom-brand-logo'),
                  width: 56,
                  height: 56,
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.byKey(const Key('custom-brand-logo')), findsOneWidget);
        expect(find.byKey(const Key('brand-logo-mark')), findsNothing);
        expect(find.byKey(const Key('brand-persona-slot')), findsNothing);
        expect(find.text('GPX Lab'), findsOneWidget);
      },
    );
  });
}
