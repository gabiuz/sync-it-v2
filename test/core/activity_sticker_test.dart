import 'package:flutter_test/flutter_test.dart';
import 'package:gpx_lab/core/core_engine.dart';

Activity _buildActivity({
  String title = 'Morning Run',
  SportType sportType = SportType.running,
  required double totalDistanceMeters,
  required Duration totalDuration,
  int pointCount = 60,
  bool withGps = true,
  bool withElevation = true,
  int? heartRateBpm = 155,
  int? calories = 420,
  List<Trackpoint>? customTrackpoints,
  Set<Channel>? customChannels,
}) {
  final start = DateTime.utc(2026, 12, 8, 6, 30, 0);
  final points = customTrackpoints ??
      List<Trackpoint>.generate(pointCount, (i) {
        final fraction = pointCount <= 1 ? 0.0 : i / (pointCount - 1);
        final elapsedMs = (totalDuration.inMilliseconds * fraction).round();
        return Trackpoint(
          timestamp: start.add(Duration(milliseconds: elapsedMs)),
          latitude: withGps ? 14.5500 + (fraction * 0.02) : null,
          longitude: withGps ? 121.0200 + (fraction * 0.015) : null,
          elevationMeters: withElevation ? 20.0 + (i % 10) * 1.5 : null,
          cumulativeDistanceMeters: totalDistanceMeters * fraction,
          heartRateBpm: heartRateBpm,
        );
      });

  final channels = customChannels ??
      {
        if (withGps) Channel.gps,
        if (withElevation) Channel.elevation,
        if (totalDistanceMeters > 0) Channel.distance,
        if (heartRateBpm != null && heartRateBpm > 0) Channel.heartRate,
      };

  return Activity(
    title: title,
    description: '',
    sportType: sportType,
    trackpoints: points,
    laps: [
      Lap(
        startTime: start,
        endTime: start.add(totalDuration),
        distanceMeters: totalDistanceMeters,
        avgHeartRateBpm: heartRateBpm,
        calories: calories,
      ),
    ],
    availableChannels: channels,
    calories: calories,
  );
}

Activity _buildVariablePaceActivity({
  required List<({double distanceMeters, Duration duration})> segments,
}) {
  final start = DateTime.utc(2026, 12, 8, 7, 0, 0);
  final points = <Trackpoint>[
    Trackpoint(
      timestamp: start,
      latitude: 14.5500,
      longitude: 121.0200,
      elevationMeters: 15.0,
      cumulativeDistanceMeters: 0.0,
      heartRateBpm: 150,
    ),
  ];

  var cumulativeDist = 0.0;
  var cumulativeDuration = Duration.zero;
  for (var i = 0; i < segments.length; i++) {
    cumulativeDist += segments[i].distanceMeters;
    cumulativeDuration += segments[i].duration;
    points.add(
      Trackpoint(
        timestamp: start.add(cumulativeDuration),
        latitude: 14.5500 + (i + 1) * 0.005,
        longitude: 121.0200 + (i + 1) * 0.004,
        elevationMeters: 15.0 + (i + 1) * 2.0,
        cumulativeDistanceMeters: cumulativeDist,
        heartRateBpm: 150,
      ),
    );
  }

  return Activity(
    title: 'Variable Pace Run',
    description: '',
    sportType: SportType.running,
    trackpoints: points,
    laps: [
      Lap(
        startTime: start,
        endTime: start.add(cumulativeDuration),
        distanceMeters: cumulativeDist,
      ),
    ],
    availableChannels: const {
      Channel.gps,
      Channel.elevation,
      Channel.distance,
      Channel.heartRate,
    },
  );
}

ActivityStickerData _buildStickerFromActivity(
  Activity activity, {
  UnitSystem unitSystem = UnitSystem.metric,
  int? manualAvgHeartRateBpm,
  ActivityDisplayGeometry? customGeometry,
}) {
  final summary = CoreEngine.computeSummary(activity);
  final geometry = customGeometry ?? CoreEngine.buildDisplayGeometry(activity);
  return CoreEngine.buildActivityStickerData(
    activity: activity,
    summary: summary,
    geometry: geometry,
    unitSystem: unitSystem,
    manualAvgHeartRateBpm: manualAvgHeartRateBpm,
  );
}

void main() {
  group('CoreEngine.buildActivityStickerData', () {
    test('exposes exact 10 templates in catalog order with statuses', () {
      expect(ActivityStickerTemplate.values, const [
        ActivityStickerTemplate.verticalStackRoute,
        ActivityStickerTemplate.paceSplitBars,
        ActivityStickerTemplate.horizontalThreeStatStrip,
        ActivityStickerTemplate.telemetrySixGrid,
        ActivityStickerTemplate.routeThreeStatBar,
        ActivityStickerTemplate.sixStatOverRoute,
        ActivityStickerTemplate.bigHeroMetric,
        ActivityStickerTemplate.splitRouteStats,
        ActivityStickerTemplate.minimalCornerBar,
        ActivityStickerTemplate.cleanSixStatStack,
      ]);

      final activity = _buildActivity(
        totalDistanceMeters: 5000.0,
        totalDuration: const Duration(minutes: 25),
      );
      final data = _buildStickerFromActivity(activity);

      expect(data.templateStatuses.keys, containsAll(ActivityStickerTemplate.values));
      for (final status in data.templateStatuses.values) {
        expect(status.isEligible, isTrue);
        expect(status.disabledReason, isNull);
      }
      expect(
        data.defaultSelectedTemplate,
        ActivityStickerTemplate.verticalStackRoute,
      );
    });

    test(
      'hides trailing partial Pace Split under 0.1 unit unless it is the sole split',
      () {
        final fivePointZeroOneKm = _buildActivity(
          totalDistanceMeters: 5010.0,
          totalDuration: const Duration(minutes: 25, seconds: 3),
          pointCount: 502,
        );
        final metricFiveData = _buildStickerFromActivity(fivePointZeroOneKm);
        expect(metricFiveData.splitBars.length, 5);
        expect(
          metricFiveData.splitBars.map((b) => b.splitNumber).toList(),
          [1, 2, 3, 4, 5],
        );

        final eightyMeters = _buildActivity(
          totalDistanceMeters: 80.0,
          totalDuration: const Duration(seconds: 24),
          pointCount: 10,
        );
        final solePartialData = _buildStickerFromActivity(eightyMeters);
        expect(solePartialData.splitBars.length, 1);
        expect(solePartialData.splitBars.single.splitNumber, 1);

        // Imperial: 2.05 miles -> 0.05 mi trailing partial (< 0.1 mi) dropped.
        final twoPointZeroFiveMiles = _buildActivity(
          totalDistanceMeters: PaceOverride.imperialSplitLengthMeters * 2.05,
          totalDuration: const Duration(minutes: 16),
          pointCount: 100,
        );
        final imperialData = _buildStickerFromActivity(
          twoPointZeroFiveMiles,
          unitSystem: UnitSystem.imperial,
        );
        expect(imperialData.splitBars.length, 2);
        expect(imperialData.splitBars.map((b) => b.splitNumber).toList(), [1, 2]);
      },
    );

    test(
      'converts Pace Split paceSecondsPerUnit to sec/km in metric and sec/mi in imperial',
      () {
        final activity = _buildActivity(
          totalDistanceMeters: 3218.688, // 2.0 miles
          totalDuration: const Duration(seconds: 965, milliseconds: 606), // ~300 s/km
          pointCount: 100,
        );

        final metricData = _buildStickerFromActivity(
          activity,
          unitSystem: UnitSystem.metric,
        );
        final imperialData = _buildStickerFromActivity(
          activity,
          unitSystem: UnitSystem.imperial,
        );

        expect(metricData.splitBars, isNotEmpty);
        expect(imperialData.splitBars, isNotEmpty);
        expect(metricData.splitBars.first.paceSecondsPerUnit, closeTo(300.0, 0.1));
        expect(
          imperialData.splitBars.first.paceSecondsPerUnit,
          closeTo(300.0 * 1.609344, 0.2),
        );
      },
    );

    test(
      'scales fastest Pace Split bar to 1.0, clamps slow floor >= 0.22, and handles equal splits without NaN',
      () {
        final variableActivity = _buildVariablePaceActivity(
          segments: const [
            (distanceMeters: 1000.0, duration: Duration(seconds: 240)), // fastest
            (distanceMeters: 1000.0, duration: Duration(seconds: 300)), // middle
            (distanceMeters: 1000.0, duration: Duration(seconds: 400)), // slowest
          ],
        );
        final variableData = _buildStickerFromActivity(variableActivity);
        expect(variableData.splitBars.length, 3);
        expect(variableData.splitBars[0].barFraction, closeTo(1.0, 1e-9));
        expect(variableData.splitBars[0].isFastest, isTrue);
        expect(variableData.splitBars[1].barFraction, greaterThan(0.22));
        expect(variableData.splitBars[1].barFraction, lessThan(1.0));
        expect(variableData.splitBars[1].isFastest, isFalse);
        expect(variableData.splitBars[2].barFraction, closeTo(0.22, 1e-9));
        expect(variableData.splitBars[2].isFastest, isFalse);

        final equalActivity = _buildVariablePaceActivity(
          segments: const [
            (distanceMeters: 1000.0, duration: Duration(seconds: 300)),
            (distanceMeters: 1000.0, duration: Duration(seconds: 300)),
            (distanceMeters: 1000.0, duration: Duration(seconds: 300)),
          ],
        );
        final equalData = _buildStickerFromActivity(equalActivity);
        expect(equalData.splitBars.length, 3);
        for (final bar in equalData.splitBars) {
          expect(bar.barFraction.isNaN, isFalse);
          expect(bar.barFraction, 1.0);
          expect(bar.isFastest, isTrue);
        }
      },
    );

    test('enables two-column split layout strictly above 12 visible splits', () {
      final twelveKm = _buildActivity(
        totalDistanceMeters: 12000.0,
        totalDuration: const Duration(minutes: 60),
        pointCount: 240,
      );
      final twelveData = _buildStickerFromActivity(twelveKm);
      expect(twelveData.splitBars.length, 12);
      expect(twelveData.useTwoColumnSplits, isFalse);

      // 12.05 km drops the 0.05 km trailing partial, leaving 12 visible splits.
      final twelvePointZeroFiveKm = _buildActivity(
        totalDistanceMeters: 12050.0,
        totalDuration: const Duration(minutes: 60, seconds: 15),
        pointCount: 242,
      );
      final twelvePlusTinyData = _buildStickerFromActivity(twelvePointZeroFiveKm);
      expect(twelvePlusTinyData.splitBars.length, 12);
      expect(twelvePlusTinyData.useTwoColumnSplits, isFalse);

      final thirteenKm = _buildActivity(
        totalDistanceMeters: 13000.0,
        totalDuration: const Duration(minutes: 65),
        pointCount: 260,
      );
      final thirteenData = _buildStickerFromActivity(thirteenKm);
      expect(thirteenData.splitBars.length, 13);
      expect(thirteenData.useTwoColumnSplits, isTrue);
    });

    test(
      'uses speed metric for cycling and pace metric for running, walking, hiking, swimming, other',
      () {
        final cycling = _buildActivity(
          sportType: SportType.cycling,
          totalDistanceMeters: 20000.0,
          totalDuration: const Duration(seconds: 2500),
        );
        final cyclingData = _buildStickerFromActivity(cycling);
        expect(cyclingData.usesSpeedMetric, isTrue);
        expect(cyclingData.avgSpeedMetersPerSecond, closeTo(8.0, 1e-9));

        for (final sport in [
          SportType.running,
          SportType.walking,
          SportType.hiking,
          SportType.swimming,
          SportType.other,
        ]) {
          final activity = _buildActivity(
            sportType: sport,
            totalDistanceMeters: 5000.0,
            totalDuration: const Duration(seconds: 1500),
          );
          final data = _buildStickerFromActivity(activity);
          expect(data.usesSpeedMetric, isFalse);
          expect(data.avgSpeedMetersPerSecond, closeTo(5000.0 / 1500.0, 1e-9));
        }
      },
    );

    test(
      'disables route-only stickers on missing or single-point GPS while keeping Sticker 1 eligible',
      () {
        final indoor = _buildActivity(
          withGps: false,
          withElevation: false,
          totalDistanceMeters: 3000.0,
          totalDuration: const Duration(minutes: 15),
        );
        final indoorData = _buildStickerFromActivity(indoor);

        expect(indoorData.normalizedRoute, isEmpty);
        expect(
          indoorData.templateStatuses[ActivityStickerTemplate.verticalStackRoute]
              ?.isEligible,
          isTrue,
        );
        for (final routeTemplate in [
          ActivityStickerTemplate.routeThreeStatBar,
          ActivityStickerTemplate.sixStatOverRoute,
          ActivityStickerTemplate.splitRouteStats,
        ]) {
          final status = indoorData.templateStatuses[routeTemplate]!;
          expect(status.isEligible, isFalse);
          expect(status.disabledReason, 'Requires GPS');
        }
        expect(
          indoorData.defaultSelectedTemplate,
          ActivityStickerTemplate.verticalStackRoute,
        );

        // Single distinct GPS point.
        final singlePointData = _buildStickerFromActivity(
          indoor,
          customGeometry: const ActivityDisplayGeometry(
            routePoints: [GeoPoint(latitude: 14.55, longitude: 121.02)],
            heartRateSeries: [],
            elevationSeries: [],
            paceSeries: [],
            sourceTrackpointCount: 1,
          ),
        );
        expect(singlePointData.normalizedRoute, isEmpty);
        expect(
          singlePointData
              .templateStatuses[ActivityStickerTemplate.routeThreeStatBar]
              ?.disabledReason,
          'Requires GPS',
        );
      },
    );

    test(
      'normalizes collinear vertical or horizontal GPS routes without NaN coordinates',
      () {
        final base = _buildActivity(
          totalDistanceMeters: 2000.0,
          totalDuration: const Duration(minutes: 10),
        );

        // Collinear vertical line (lon span == 0, lat span > 0).
        final verticalData = _buildStickerFromActivity(
          base,
          customGeometry: const ActivityDisplayGeometry(
            routePoints: [
              GeoPoint(latitude: 14.550, longitude: 121.020),
              GeoPoint(latitude: 14.560, longitude: 121.020),
              GeoPoint(latitude: 14.570, longitude: 121.020),
            ],
            heartRateSeries: [],
            elevationSeries: [],
            paceSeries: [],
            sourceTrackpointCount: 3,
          ),
        );
        expect(verticalData.normalizedRoute.length, 3);
        expect(verticalData.routeAspectRatio, closeTo(0.35, 1e-9));
        for (final pt in verticalData.normalizedRoute) {
          expect(pt.x.isFinite, isTrue);
          expect(pt.y.isFinite, isTrue);
          expect(pt.x, closeTo(0.5, 1e-9));
          expect(pt.y, inInclusiveRange(0.0, 1.0));
        }

        // Collinear horizontal line (lat span == 0, lon span > 0).
        final horizontalData = _buildStickerFromActivity(
          base,
          customGeometry: const ActivityDisplayGeometry(
            routePoints: [
              GeoPoint(latitude: 14.550, longitude: 121.020),
              GeoPoint(latitude: 14.550, longitude: 121.030),
              GeoPoint(latitude: 14.550, longitude: 121.040),
            ],
            heartRateSeries: [],
            elevationSeries: [],
            paceSeries: [],
            sourceTrackpointCount: 3,
          ),
        );
        expect(horizontalData.normalizedRoute.length, 3);
        expect(horizontalData.routeAspectRatio, closeTo(2.8, 1e-9));
        for (final pt in horizontalData.normalizedRoute) {
          expect(pt.x.isFinite, isTrue);
          expect(pt.y.isFinite, isTrue);
          expect(pt.y, closeTo(0.5, 1e-9));
          expect(pt.x, inInclusiveRange(0.0, 1.0));
        }

        // At 60° latitude (cos(60°) == 0.5), 0.02° lon span == 0.01° lat span.
        final highLatSquareData = _buildStickerFromActivity(
          base,
          customGeometry: const ActivityDisplayGeometry(
            routePoints: [
              GeoPoint(latitude: 60.000, longitude: 10.000),
              GeoPoint(latitude: 60.010, longitude: 10.020),
            ],
            heartRateSeries: [],
            elevationSeries: [],
            paceSeries: [],
            sourceTrackpointCount: 2,
          ),
        );
        expect(highLatSquareData.routeAspectRatio, closeTo(1.0, 0.01));
      },
    );

    test(
      'normalizes non-square GPS routes independently to 0.0..1.0 on both axes while preserving routeAspectRatio',
      () {
        final base = _buildActivity(
          totalDistanceMeters: 2000.0,
          totalDuration: const Duration(minutes: 10),
        );

        // Tall non-square route near equator: spanX ~= 0.01, spanY == 0.02 -> aspectRatio ~= 0.5.
        final tallRouteData = _buildStickerFromActivity(
          base,
          customGeometry: const ActivityDisplayGeometry(
            routePoints: [
              GeoPoint(latitude: 0.000, longitude: 0.000),
              GeoPoint(latitude: 0.010, longitude: 0.005),
              GeoPoint(latitude: 0.020, longitude: 0.010),
            ],
            heartRateSeries: [],
            elevationSeries: [],
            paceSeries: [],
            sourceTrackpointCount: 3,
          ),
        );
        expect(tallRouteData.routeAspectRatio, closeTo(0.5, 0.01));
        expect(tallRouteData.normalizedRoute, const [
          StickerNormalizedPoint(0.0, 1.0),
          StickerNormalizedPoint(0.5, 0.5),
          StickerNormalizedPoint(1.0, 0.0),
        ]);

        // Wide non-square route near equator: spanX ~= 0.02, spanY == 0.01 -> aspectRatio ~= 2.0.
        final wideRouteData = _buildStickerFromActivity(
          base,
          customGeometry: const ActivityDisplayGeometry(
            routePoints: [
              GeoPoint(latitude: 0.000, longitude: 0.000),
              GeoPoint(latitude: 0.005, longitude: 0.010),
              GeoPoint(latitude: 0.010, longitude: 0.020),
            ],
            heartRateSeries: [],
            elevationSeries: [],
            paceSeries: [],
            sourceTrackpointCount: 3,
          ),
        );
        expect(wideRouteData.routeAspectRatio, closeTo(2.0, 0.01));
        expect(wideRouteData.normalizedRoute, const [
          StickerNormalizedPoint(0.0, 1.0),
          StickerNormalizedPoint(0.5, 0.5),
          StickerNormalizedPoint(1.0, 0.0),
        ]);
      },
    );

    test(
      'disables Pace Split Bars with Requires distance when activity has zero distance',
      () {
        final zeroDist = _buildActivity(
          withGps: false,
          totalDistanceMeters: 0.0,
          totalDuration: const Duration(minutes: 20),
        );
        final data = _buildStickerFromActivity(zeroDist);

        expect(data.distanceMeters, 0.0);
        expect(data.splitBars, isEmpty);
        expect(data.avgSpeedMetersPerSecond, isNull);
        final splitStatus =
            data.templateStatuses[ActivityStickerTemplate.paceSplitBars]!;
        expect(splitStatus.isEligible, isFalse);
        expect(splitStatus.disabledReason, 'Requires distance');
      },
    );

    test(
      'uses manualAvgHeartRateBpm only when real HR is absent and rejects out-of-range inputs',
      () {
        final withRealHr = _buildActivity(
          totalDistanceMeters: 5000.0,
          totalDuration: const Duration(minutes: 25),
          heartRateBpm: 159,
        );
        final realData = _buildStickerFromActivity(
          withRealHr,
          manualAvgHeartRateBpm: 140,
        );
        expect(realData.effectiveAvgHeartRateBpm, 159);
        expect(realData.hasRealHeartRate, isTrue);

        final withoutHr = _buildActivity(
          totalDistanceMeters: 5000.0,
          totalDuration: const Duration(minutes: 25),
          heartRateBpm: null,
        );
        final manualData = _buildStickerFromActivity(
          withoutHr,
          manualAvgHeartRateBpm: 152,
        );
        expect(manualData.effectiveAvgHeartRateBpm, 152);
        expect(manualData.hasRealHeartRate, isFalse);
        // Never mutates canonical Activity or Trackpoint.
        expect(withoutHr.trackpoints.every((pt) => pt.heartRateBpm == null), isTrue);

        final outOfRangeLowData = _buildStickerFromActivity(
          withoutHr,
          manualAvgHeartRateBpm: 29,
        );
        expect(outOfRangeLowData.effectiveAvgHeartRateBpm, isNull);
        expect(outOfRangeLowData.hasRealHeartRate, isFalse);

        final outOfRangeHighData = _buildStickerFromActivity(
          withoutHr,
          manualAvgHeartRateBpm: 251,
        );
        expect(outOfRangeHighData.effectiveAvgHeartRateBpm, isNull);
        expect(outOfRangeHighData.hasRealHeartRate, isFalse);

        expect(ActivityStickerData.parseManualHeartRateBpm(''), isNull);
        expect(ActivityStickerData.parseManualHeartRateBpm('0'), isNull);
        expect(ActivityStickerData.parseManualHeartRateBpm('-5'), isNull);
        expect(ActivityStickerData.parseManualHeartRateBpm('29'), isNull);
        expect(ActivityStickerData.parseManualHeartRateBpm('251'), isNull);
        expect(ActivityStickerData.parseManualHeartRateBpm('999'), isNull);
        expect(ActivityStickerData.parseManualHeartRateBpm('abc'), isNull);
        expect(ActivityStickerData.parseManualHeartRateBpm('155.5'), isNull);
        expect(ActivityStickerData.parseManualHeartRateBpm('30'), 30);
        expect(ActivityStickerData.parseManualHeartRateBpm(' 155 '), 155);
        expect(ActivityStickerData.parseManualHeartRateBpm('250'), 250);
      },
    );

    test(
      'sets elevationGainMeters to null when elevation Channel is absent',
      () {
        final noEle = _buildActivity(
          totalDistanceMeters: 5000.0,
          totalDuration: const Duration(minutes: 25),
          withElevation: false,
        );
        final noEleData = _buildStickerFromActivity(noEle);
        expect(noEleData.elevationGainMeters, isNull);

        final withEle = _buildActivity(
          totalDistanceMeters: 5000.0,
          totalDuration: const Duration(minutes: 25),
          withElevation: true,
        );
        final withEleData = _buildStickerFromActivity(withEle);
        expect(withEleData.elevationGainMeters, isNotNull);
      },
    );

    test(
      'handles zero-duration activities with null pace splits safely',
      () {
        final zeroDuration = _buildActivity(
          totalDistanceMeters: 2000.0,
          totalDuration: Duration.zero,
          pointCount: 10,
        );
        final data = _buildStickerFromActivity(zeroDuration);

        expect(data.duration, Duration.zero);
        expect(data.avgPaceSecondsPerKm, isNull);
        expect(data.avgSpeedMetersPerSecond, isNull);
        expect(data.splitBars, isEmpty);
        expect(
          data.templateStatuses[ActivityStickerTemplate.paceSplitBars]?.isEligible,
          isFalse,
        );
        expect(
          data
              .templateStatuses[ActivityStickerTemplate.paceSplitBars]
              ?.disabledReason,
          'Requires distance',
        );
      },
    );
  });
}
