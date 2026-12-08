import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gpx_lab/app/activity_sticker_style.dart';
import 'package:gpx_lab/app/activity_sticker_widgets.dart';
import 'package:gpx_lab/core/core_engine.dart';
import 'package:phosphoricons_flutter/phosphoricons_flutter.dart';

ActivityStickerData _buildStickerData({
  String title = 'Morning Run',
  SportType sportType = SportType.running,
  UnitSystem unitSystem = UnitSystem.metric,
  double distanceMeters = 5010.0,
  Duration duration = const Duration(minutes: 35),
  double? avgPaceSecondsPerKm = 419.0,
  double? avgSpeedMetersPerSecond = 5010.0 / 2100.0,
  bool? usesSpeedMetric,
  double? elevationGainMeters = 6.0,
  int? calories = 287,
  int? effectiveAvgHeartRateBpm = 159,
  bool hasRealHeartRate = true,
  List<StickerNormalizedPoint>? normalizedRoute,
  double routeAspectRatio = 0.85,
  List<StickerSplitBar>? splitBars,
}) {
  final route = normalizedRoute ??
      const <StickerNormalizedPoint>[
        StickerNormalizedPoint(0.15, 0.2),
        StickerNormalizedPoint(0.35, 0.15),
        StickerNormalizedPoint(0.45, 0.4),
        StickerNormalizedPoint(0.65, 0.12),
        StickerNormalizedPoint(0.85, 0.35),
        StickerNormalizedPoint(0.6, 0.85),
        StickerNormalizedPoint(0.15, 0.82),
        StickerNormalizedPoint(0.15, 0.2),
      ];
  final splits = splitBars ??
      const <StickerSplitBar>[
        StickerSplitBar(
          splitNumber: 1,
          paceSecondsPerUnit: 426,
          barFraction: 0.65,
          isFastest: false,
        ),
        StickerSplitBar(
          splitNumber: 2,
          paceSecondsPerUnit: 426,
          barFraction: 0.65,
          isFastest: false,
        ),
        StickerSplitBar(
          splitNumber: 3,
          paceSecondsPerUnit: 435,
          barFraction: 0.50,
          isFastest: false,
        ),
        StickerSplitBar(
          splitNumber: 4,
          paceSecondsPerUnit: 424,
          barFraction: 0.70,
          isFastest: false,
        ),
        StickerSplitBar(
          splitNumber: 5,
          paceSecondsPerUnit: 385,
          barFraction: 1.0,
          isFastest: true,
        ),
      ];
  final statuses = <ActivityStickerTemplate, StickerTemplateStatus>{
    for (final template in ActivityStickerTemplate.values)
      template: StickerTemplateStatus(
        template: template,
        isEligible: true,
      ),
  };

  return ActivityStickerData(
    title: title,
    sportType: sportType,
    unitSystem: unitSystem,
    startTime: DateTime.utc(2026, 11, 18, 5, 55),
    distanceMeters: distanceMeters,
    duration: duration,
    avgPaceSecondsPerKm: avgPaceSecondsPerKm,
    avgSpeedMetersPerSecond: avgSpeedMetersPerSecond,
    usesSpeedMetric: usesSpeedMetric ?? (sportType == SportType.cycling),
    elevationGainMeters: elevationGainMeters,
    calories: calories,
    effectiveAvgHeartRateBpm: effectiveAvgHeartRateBpm,
    hasRealHeartRate: hasRealHeartRate,
    normalizedRoute: route,
    routeAspectRatio: routeAspectRatio,
    splitBars: splits,
    templateStatuses: statuses,
  );
}

void main() {
  group('ActivityStickerStyle', () {
    test('maps all 6 SportTypes to expected Phosphor Regular icons', () {
      expect(
        sportTypePhosphorIcon(SportType.running),
        PhosphorIconsRegular.sneakerMove,
      );
      expect(
        sportTypePhosphorIcon(SportType.cycling),
        PhosphorIconsRegular.bicycle,
      );
      expect(
        sportTypePhosphorIcon(SportType.walking),
        PhosphorIconsRegular.personSimpleWalk,
      );
      expect(
        sportTypePhosphorIcon(SportType.hiking),
        PhosphorIconsRegular.personSimpleHike,
      );
      expect(
        sportTypePhosphorIcon(SportType.swimming),
        PhosphorIconsRegular.personSimpleSwim,
      );
      expect(
        sportTypePhosphorIcon(SportType.other),
        PhosphorIconsRegular.path,
      );
    });

    test('resolves ink polarity and accent preset colors accurately', () {
      const darkSky = ActivityStickerAppearance(
        inkMode: StickerInkMode.darkBackground,
        accent: StickerAccentPreset.skyBlue,
      );
      final darkPalette = ActivityStickerPalette.fromAppearance(darkSky);
      expect(darkPalette.primaryInk, const Color(0xFFF8FAFC));
      expect(darkPalette.accentColor, const Color(0xFF38BDF8));
      expect(darkPalette.textShadows, isNotEmpty);

      const lightMono = ActivityStickerAppearance(
        inkMode: StickerInkMode.lightBackground,
        accent: StickerAccentPreset.monochrome,
      );
      final lightPalette = ActivityStickerPalette.fromAppearance(lightMono);
      expect(lightPalette.primaryInk, const Color(0xFF0F172A));
      expect(lightPalette.mutedInk, const Color(0xFF475569));
      expect(lightPalette.accentColor, const Color(0xFF0F172A));
      expect(lightPalette.textShadows, isEmpty);
    });
  });

  group('ActivityStickerView', () {
    testWidgets(
      'renders all 10 Activity Sticker templates with Inter font and Phosphor Regular icons',
      (tester) async {
        final data = _buildStickerData();
        const iconTemplates = <ActivityStickerTemplate>{
          ActivityStickerTemplate.horizontalThreeStatStrip,
          ActivityStickerTemplate.telemetrySixGrid,
          ActivityStickerTemplate.routeThreeStatBar,
          ActivityStickerTemplate.bigHeroMetric,
        };

        for (final template in ActivityStickerTemplate.values) {
          await tester.pumpWidget(
            WidgetsApp(
              color: const Color(0xFF000000),
              builder: (context, _) => Center(
                child: ActivityStickerView(
                  template: template,
                  data: data,
                ),
              ),
            ),
          );
          await tester.pumpAndSettle();

          expect(
            tester.takeException(),
            isNull,
            reason: 'Template $template should render without overflow or errors',
          );

          final textWidgets = tester.widgetList<Text>(find.byType(Text));
          expect(
            textWidgets,
            isNotEmpty,
            reason: 'Template $template should render text metrics',
          );
          for (final textWidget in textWidgets) {
            expect(
              textWidget.style?.fontFamily,
              'Inter',
              reason: 'Template $template text "${textWidget.data}" must use Inter',
            );
            expect(
              textWidget.style?.fontFeatures,
              contains(const FontFeature.tabularFigures()),
              reason:
                  'Template $template text "${textWidget.data}" must enable tabular figures',
            );
          }

          if (iconTemplates.contains(template)) {
            expect(
              find.byWidgetPredicate(
                (widget) =>
                    widget is Icon &&
                    widget.icon == PhosphorIconsRegular.sneakerMove,
              ),
              findsOneWidget,
              reason: 'Template $template should render Phosphor Regular sneakerMove',
            );
          }

          if (template == ActivityStickerTemplate.paceSplitBars) {
            expect(find.text('KM Splits'), findsOneWidget);
            expect(find.text('7:06'), findsNWidgets(2));
            expect(find.text('6:25'), findsOneWidget);
          } else if (template == ActivityStickerTemplate.bigHeroMetric) {
            expect(find.text('5.01'), findsOneWidget);
            expect(find.text('KILOMETERS'), findsOneWidget);
          } else {
            expect(find.text('5.01 km'), findsOneWidget);
          }
        }
      },
    );

    testWidgets(
      'switches cycling stickers to Speed and bicycle icon',
      (tester) async {
        final metricCycling = _buildStickerData(
          title: 'Morning Ride',
          sportType: SportType.cycling,
          unitSystem: UnitSystem.metric,
          distanceMeters: 30000.0,
          duration: const Duration(hours: 1),
          avgPaceSecondsPerKm: 120.0,
          avgSpeedMetersPerSecond: 30000.0 / 3600.0,
          usesSpeedMetric: true,
        );

        await tester.pumpWidget(
          WidgetsApp(
            color: const Color(0xFF000000),
            builder: (context, _) => Center(
              child: ActivityStickerView(
                template: ActivityStickerTemplate.telemetrySixGrid,
                data: metricCycling,
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text('Speed'), findsOneWidget);
        expect(find.text('Pace'), findsNothing);
        expect(find.text('30.0 km/h'), findsOneWidget);
        expect(
          find.byWidgetPredicate(
            (widget) =>
                widget is Icon && widget.icon == PhosphorIconsRegular.bicycle,
          ),
          findsOneWidget,
        );

        final imperialCycling = _buildStickerData(
          title: 'Evening Ride',
          sportType: SportType.cycling,
          unitSystem: UnitSystem.imperial,
          distanceMeters: 16093.44,
          duration: const Duration(minutes: 40),
          avgPaceSecondsPerKm: 149.13,
          avgSpeedMetersPerSecond: 16093.44 / 2400.0,
          usesSpeedMetric: true,
        );

        await tester.pumpWidget(
          WidgetsApp(
            color: const Color(0xFF000000),
            builder: (context, _) => Center(
              child: ActivityStickerView(
                template: ActivityStickerTemplate.horizontalThreeStatStrip,
                data: imperialCycling,
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text('Speed'), findsOneWidget);
        expect(find.text('15.0 mph'), findsOneWidget);
        expect(find.text('10.00 mi'), findsOneWidget);
      },
    );

    testWidgets(
      'omits missing optional stats cleanly with zero -- placeholders',
      (tester) async {
        final minimalData = _buildStickerData(
          elevationGainMeters: null,
          calories: null,
          effectiveAvgHeartRateBpm: null,
          hasRealHeartRate: false,
        );

        for (final template in const [
          ActivityStickerTemplate.telemetrySixGrid,
          ActivityStickerTemplate.cleanSixStatStack,
          ActivityStickerTemplate.sixStatOverRoute,
          ActivityStickerTemplate.splitRouteStats,
          ActivityStickerTemplate.bigHeroMetric,
        ]) {
          await tester.pumpWidget(
            WidgetsApp(
              color: const Color(0xFF000000),
              builder: (context, _) => Center(
                child: ActivityStickerView(
                  template: template,
                  data: minimalData,
                ),
              ),
            ),
          );
          await tester.pumpAndSettle();

          expect(find.text('--'), findsNothing);
          expect(find.textContaining('--'), findsNothing);
          expect(find.text('Cal'), findsNothing);
          expect(find.text('Elev Gain'), findsNothing);
          expect(find.text('Avg HR'), findsNothing);
          expect(find.text('35m 0s'), findsOneWidget);
        }
      },
    );

    testWidgets(
      'renders degenerate collinear GPS route safely with no NaN paint error',
      (tester) async {
        final collinearData = _buildStickerData(
          normalizedRoute: const <StickerNormalizedPoint>[
            StickerNormalizedPoint(0.0, 0.5),
            StickerNormalizedPoint(0.5, 0.5),
            StickerNormalizedPoint(1.0, 0.5),
          ],
          routeAspectRatio: ActivityStickerData.maxRouteAspectRatio,
        );

        for (final template in const [
          ActivityStickerTemplate.routeThreeStatBar,
          ActivityStickerTemplate.splitRouteStats,
          ActivityStickerTemplate.verticalStackRoute,
          ActivityStickerTemplate.sixStatOverRoute,
        ]) {
          await tester.pumpWidget(
            WidgetsApp(
              color: const Color(0xFF000000),
              builder: (context, _) => Center(
                child: ActivityStickerView(
                  template: template,
                  data: collinearData,
                ),
              ),
            ),
          );
          await tester.pumpAndSettle();

          expect(
            tester.takeException(),
            isNull,
            reason: 'Collinear route on $template must not throw paint error',
          );
        }
      },
    );

    testWidgets(
      'toggles watermark visibility and dark/light ink polarity',
      (tester) async {
        final data = _buildStickerData();

        await tester.pumpWidget(
          WidgetsApp(
            color: const Color(0xFF000000),
            builder: (context, _) => Center(
              child: ActivityStickerView(
                template: ActivityStickerTemplate.horizontalThreeStatStrip,
                data: data,
                appearance: const ActivityStickerAppearance(
                  inkMode: StickerInkMode.darkBackground,
                  accent: StickerAccentPreset.skyBlue,
                  showWatermark: false,
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text('GPX LAB'), findsNothing);
        expect(find.byType(StickerBrandLockup), findsNothing);

        await tester.pumpWidget(
          WidgetsApp(
            color: const Color(0xFF000000),
            builder: (context, _) => Center(
              child: ActivityStickerView(
                template: ActivityStickerTemplate.horizontalThreeStatStrip,
                data: data,
                appearance: const ActivityStickerAppearance(
                  inkMode: StickerInkMode.lightBackground,
                  accent: StickerAccentPreset.orange,
                  showWatermark: true,
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text('GPX LAB'), findsOneWidget);
        expect(find.byType(StickerBrandLockup), findsOneWidget);

        final valueText = tester.widget<Text>(find.text('5.01 km'));
        expect(valueText.style?.color, const Color(0xFF0F172A));
        expect(valueText.style?.shadows, isEmpty);
      },
    );

    testWidgets(
      'switches paceSplitBars to two columns when split count exceeds threshold',
      (tester) async {
        final longSplits = List<StickerSplitBar>.generate(
          16,
          (index) => StickerSplitBar(
            splitNumber: index + 1,
            paceSecondsPerUnit: 300.0 + index * 3,
            barFraction: 1.0 - index * 0.04,
            isFastest: index == 0,
          ),
        );
        final marathonData = _buildStickerData(
          distanceMeters: 16000,
          duration: const Duration(hours: 1, minutes: 25),
          splitBars: longSplits,
        );

        expect(marathonData.useTwoColumnSplits, isTrue);

        await tester.pumpWidget(
          WidgetsApp(
            color: const Color(0xFF000000),
            builder: (context, _) => Center(
              child: ActivityStickerView(
                template: ActivityStickerTemplate.paceSplitBars,
                data: marathonData,
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(tester.takeException(), isNull);
        expect(find.text('1'), findsOneWidget);
        expect(find.text('16'), findsOneWidget);
      },
    );

    testWidgets(
      'minimalCornerBar caps footer width and ellipsizes very long titles without overflow',
      (tester) async {
        final shortTitleData = _buildStickerData(title: 'Run');
        final longTitleData = _buildStickerData(
          title:
              'Ultra Long Ridge Crest Marathon Training Loop With Extra Mileage Around The Entire Bay Area',
        );

        await tester.pumpWidget(
          WidgetsApp(
            color: const Color(0xFF000000),
            builder: (context, _) => Center(
              child: FittedBox(
                fit: BoxFit.contain,
                child: ActivityStickerView(
                  template: ActivityStickerTemplate.minimalCornerBar,
                  data: shortTitleData,
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        final shortStickerSize = tester.getSize(
          find.byType(ActivityStickerView),
        );

        await tester.pumpWidget(
          WidgetsApp(
            color: const Color(0xFF000000),
            builder: (context, _) => Center(
              child: FittedBox(
                fit: BoxFit.contain,
                child: ActivityStickerView(
                  template: ActivityStickerTemplate.minimalCornerBar,
                  data: longTitleData,
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(tester.takeException(), isNull);
        final longStickerSize = tester.getSize(
          find.byType(ActivityStickerView),
        );
        expect(longStickerSize.width, shortStickerSize.width);

        final footerFinder = find.textContaining('ULTRA LONG RIDGE CREST');
        expect(tester.getSize(footerFinder).width, lessThanOrEqualTo(280.0));
        final footerWidget = tester.widget<Text>(footerFinder);
        expect(footerWidget.maxLines, 1);
        expect(footerWidget.overflow, TextOverflow.ellipsis);
      },
    );

    testWidgets(
      'sixStatOverRoute renders cleanly under monochrome and colored accents',
      (tester) async {
        final data = _buildStickerData();

        for (final preset in const [
          StickerAccentPreset.monochrome,
          StickerAccentPreset.skyBlue,
        ]) {
          await tester.pumpWidget(
            WidgetsApp(
              color: const Color(0xFF000000),
              builder: (context, _) => Center(
                child: ActivityStickerView(
                  template: ActivityStickerTemplate.sixStatOverRoute,
                  data: data,
                  appearance: ActivityStickerAppearance(
                    inkMode: StickerInkMode.darkBackground,
                    accent: preset,
                  ),
                ),
              ),
            ),
          );
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull);
        }
      },
    );
  });

  group('ActivityStickerRasterizer', () {
    test('builds sanitized sticker file name', () {
      final data = _buildStickerData(title: 'Sunday Tempo / Park Loop!');
      expect(
        ActivityStickerRasterizer.buildStickerFileName(
          data,
          ActivityStickerTemplate.verticalStackRoute,
        ),
        'sunday_tempo_park_loop_vertical_stack_route.png',
      );
      expect(
        ActivityStickerRasterizer.buildStickerFileName(
          _buildStickerData(title: '   '),
          ActivityStickerTemplate.bigHeroMetric,
        ),
        'activity_big_hero_metric.png',
      );
    });

    testWidgets(
      'rasterizes tightly cropped transparent PNG bytes with valid PNG signature and alpha transparency',
      (tester) async {
        final boundaryKey = GlobalKey();
        final data = _buildStickerData();

        await tester.pumpWidget(
          WidgetsApp(
            color: const Color(0xFF000000),
            builder: (context, _) => ColoredBox(
              color: const Color(0xFF000000),
              child: Center(
                child: RepaintBoundary(
                  key: boundaryKey,
                  child: ActivityStickerView(
                    template: ActivityStickerTemplate.verticalStackRoute,
                    data: data,
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        final Uint8List pngBytes = await tester.runAsync(
          () => ActivityStickerRasterizer.captureBoundary(boundaryKey),
        ) as Uint8List;

        expect(
          pngBytes.sublist(0, 8),
          equals(<int>[0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A]),
        );

        final decoded = await tester.runAsync(() async {
          final codec = await ui.instantiateImageCodec(pngBytes);
          final frame = await codec.getNextFrame();
          final image = frame.image;
          final rgba = await image.toByteData(
            format: ui.ImageByteFormat.rawRgba,
          );
          final result = (
            width: image.width,
            height: image.height,
            bytes: rgba!.buffer.asUint8List(),
          );
          image.dispose();
          codec.dispose();
          return result;
        });

        expect(decoded, isNotNull);
        final image = decoded!;
        expect(image.width, greaterThanOrEqualTo(900));
        expect(image.width, lessThanOrEqualTo(2400));
        expect(image.height, lessThanOrEqualTo(2400));

        // Top-left and bottom-right corners sit in the transparent padding.
        final topLeftAlpha = image.bytes[3];
        final bottomRightOffset =
            ((image.height - 1) * image.width + (image.width - 1)) * 4;
        final bottomRightAlpha = image.bytes[bottomRightOffset + 3];
        expect(topLeftAlpha, 0);
        expect(bottomRightAlpha, 0);

        // Ensure sticker artwork actually rendered opaque/semi-opaque pixels.
        var nonTransparentPixels = 0;
        for (var i = 3; i < image.bytes.length; i += 4) {
          if (image.bytes[i] > 0) {
            nonTransparentPixels++;
            if (nonTransparentPixels > 50) break;
          }
        }
        expect(nonTransparentPixels, greaterThan(50));
      },
    );
  });
}
