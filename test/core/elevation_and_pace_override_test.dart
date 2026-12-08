import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:gpx_lab/app/activity_formatters.dart';
import 'package:gpx_lab/core/core_engine.dart';
import 'package:gpx_lab/core/summary_calculator.dart';
import 'package:xml/xml.dart';

void main() {
  final t0 = DateTime.utc(2026, 12, 7, 6, 0, 0);

  Activity buildLoopActivity() {
    // 5-point loop: ele [100, 130, 110, 150, 100] -> source gain = 30 + 40 = 70 m
    // distances: 0, 250, 500, 750, 1000 m
    const elevations = [100.0, 130.0, 110.0, 150.0, 100.0];
    const distances = [0.0, 250.0, 500.0, 750.0, 1000.0];
    return Activity(
      title: 'Loop Run',
      description: 'Hilly loop',
      sportType: SportType.running,
      trackpoints: [
        for (var i = 0; i < elevations.length; i++)
          Trackpoint(
            timestamp: t0.add(Duration(seconds: i * 60)),
            latitude: 14.6000 + i * 0.001,
            longitude: 120.9840,
            elevationMeters: elevations[i],
            cumulativeDistanceMeters: distances[i],
          ),
      ],
      laps: [
        Lap(
          startTime: t0,
          endTime: t0.add(const Duration(seconds: 240)),
          distanceMeters: 1000.0,
        ),
      ],
      availableChannels: const {
        Channel.gps,
        Channel.elevation,
        Channel.distance,
      },
    );
  }

  Activity buildFlatAt100Activity() {
    const distances = [0.0, 250.0, 500.0, 750.0, 1000.0];
    return Activity(
      title: 'Flat Run',
      description: '',
      sportType: SportType.running,
      trackpoints: [
        for (var i = 0; i < distances.length; i++)
          Trackpoint(
            timestamp: t0.add(Duration(seconds: i * 60)),
            latitude: 14.6000 + i * 0.001,
            longitude: 120.9840,
            elevationMeters: 100.0,
            cumulativeDistanceMeters: distances[i],
          ),
      ],
      laps: [
        Lap(
          startTime: t0,
          endTime: t0.add(const Duration(seconds: 240)),
          distanceMeters: 1000.0,
        ),
      ],
      availableChannels: const {
        Channel.gps,
        Channel.elevation,
        Channel.distance,
      },
    );
  }

  Activity buildDownhillActivity() {
    const elevations = [100.0, 80.0, 50.0];
    const distances = [0.0, 500.0, 1000.0];
    return Activity(
      title: 'Downhill Run',
      description: '',
      sportType: SportType.running,
      trackpoints: [
        for (var i = 0; i < elevations.length; i++)
          Trackpoint(
            timestamp: t0.add(Duration(seconds: i * 120)),
            latitude: 14.6000 + i * 0.002,
            longitude: 120.9840,
            elevationMeters: elevations[i],
            cumulativeDistanceMeters: distances[i],
          ),
      ],
      laps: [
        Lap(
          startTime: t0,
          endTime: t0.add(const Duration(seconds: 240)),
          distanceMeters: 1000.0,
        ),
      ],
      availableChannels: const {
        Channel.gps,
        Channel.elevation,
        Channel.distance,
      },
    );
  }

  Activity buildNoElevationActivity({bool zeroDistance = false}) {
    const distances = [0.0, 250.0, 500.0, 750.0, 1000.0];
    return Activity(
      title: zeroDistance ? 'Zero Distance No Ele' : 'No Ele Run',
      description: '',
      sportType: SportType.running,
      trackpoints: [
        for (var i = 0; i < distances.length; i++)
          Trackpoint(
            timestamp: t0.add(Duration(seconds: i * 60)),
            latitude: zeroDistance ? 14.6000 : 14.6000 + i * 0.001,
            longitude: 120.9840,
            cumulativeDistanceMeters: zeroDistance ? 0.0 : distances[i],
          ),
      ],
      laps: [
        Lap(
          startTime: t0,
          endTime: t0.add(const Duration(seconds: 240)),
          distanceMeters: zeroDistance ? 0.0 : 1000.0,
        ),
      ],
      availableChannels: const {
        Channel.gps,
        Channel.distance,
      },
    );
  }

  group('Elevation Override core pipeline', () {
    test(
      'scales climbs and descents around ele[0], preserves loop closure, composes offset, and never mutates source',
      () {
        final loopActivity = buildLoopActivity();
        final edited = CoreEngine.applyEdits(
          loopActivity,
          const ActivityEdit(
            elevationGainOverrideMeters: 140.0,
            elevationOffsetMeters: -30.0,
          ),
        );
        // ratio = 140 / 70 = 2.0 around ele0 = 100, then -30: [70, 130, 90, 170, 70]
        expect(
          edited.trackpoints.map((p) => p.elevationMeters),
          [70.0, 130.0, 90.0, 170.0, 70.0],
        );
        expect(
          CoreEngine.computeSummary(edited).elevationGainMeters,
          closeTo(140.0, 1e-6),
        );
        expect(
          edited.trackpoints.first.elevationMeters,
          closeTo(edited.trackpoints.last.elevationMeters!, 1e-6),
        );
        expect(loopActivity.trackpoints[1].elevationMeters, 130.0);
      },
    );

    test(
      'target gain 0 flattens hilly, flat-at-100m, and downhill profiles to ele0 plus offset while keeping elevation channel',
      () {
        final loopActivity = buildLoopActivity();
        final flatAt100Activity = buildFlatAt100Activity();
        final downhillActivity = buildDownhillActivity();

        for (final src in [loopActivity, flatAt100Activity, downhillActivity]) {
          final edited = CoreEngine.applyEdits(
            src,
            const ActivityEdit(
              elevationGainOverrideMeters: 0.0,
              elevationOffsetMeters: 15.0,
            ),
          );
          expect(edited.availableChannels, contains(Channel.elevation));
          for (final pt in edited.trackpoints) {
            expect(pt.elevationMeters, closeTo(115.0, 1e-6));
          }
          expect(CoreEngine.computeSummary(edited).elevationGainMeters, 0.0);
        }
      },
    );

    test(
      'synthesizes linear climb from 0 to targetGain when source gain is 0 or elevation is missing, and applies offset-only from 0',
      () {
        final noElevationActivity = buildNoElevationActivity();
        final flatAt100Activity = buildFlatAt100Activity();
        final zeroDistanceNoEleActivity =
            buildNoElevationActivity(zeroDistance: true);

        final fromMissing = CoreEngine.applyEdits(
          noElevationActivity,
          const ActivityEdit(
            elevationGainOverrideMeters: 100.0,
            elevationOffsetMeters: 20.0,
          ),
        );
        expect(fromMissing.availableChannels, contains(Channel.elevation));
        expect(
          fromMissing.trackpoints.map((p) => p.elevationMeters),
          [20.0, 45.0, 70.0, 95.0, 120.0],
        );
        expect(
          CoreEngine.computeSummary(fromMissing).elevationGainMeters,
          closeTo(100.0, 1e-6),
        );

        final fromFlat = CoreEngine.applyEdits(
          flatAt100Activity,
          const ActivityEdit(elevationGainOverrideMeters: 80.0),
        );
        expect(fromFlat.trackpoints.first.elevationMeters, closeTo(0.0, 1e-6));
        expect(fromFlat.trackpoints.last.elevationMeters, closeTo(80.0, 1e-6));
        expect(
          CoreEngine.computeSummary(fromFlat).elevationGainMeters,
          closeTo(80.0, 1e-6),
        );

        final zeroDistFallback = CoreEngine.applyEdits(
          zeroDistanceNoEleActivity,
          const ActivityEdit(elevationGainOverrideMeters: 60.0),
        );
        expect(
          zeroDistFallback.trackpoints.first.elevationMeters,
          closeTo(0.0, 1e-6),
        );
        expect(
          zeroDistFallback.trackpoints.last.elevationMeters,
          closeTo(60.0, 1e-6),
        );

        final offsetOnlyMissing = CoreEngine.applyEdits(
          noElevationActivity,
          const ActivityEdit(elevationOffsetMeters: 50.0),
        );
        expect(
          offsetOnlyMissing.availableChannels,
          contains(Channel.elevation),
        );
        for (final pt in offsetOnlyMissing.trackpoints) {
          expect(pt.elevationMeters, closeTo(50.0, 1e-6));
        }
      },
    );

    test(
      'explicit elevation channel stripping takes precedence over Elevation Override',
      () {
        final loopActivity = buildLoopActivity();
        final edited = CoreEngine.applyEdits(
          loopActivity,
          const ActivityEdit(
            elevationGainOverrideMeters: 200.0,
            elevationOffsetMeters: 25.0,
            strippedChannels: {StrippableChannel.elevation},
          ),
        );
        expect(
          edited.availableChannels,
          isNot(contains(Channel.elevation)),
        );
        for (final pt in edited.trackpoints) {
          expect(pt.elevationMeters, isNull);
        }
        expect(CoreEngine.computeSummary(edited).elevationGainMeters, 0.0);
      },
    );

    test(
      'ignores negative or non-finite gain/offset inputs and handles single-point elevation synthesis',
      () {
        final loopActivity = buildLoopActivity();
        const badEdit = ActivityEdit(
          elevationGainOverrideMeters: -10.0,
          elevationOffsetMeters: double.nan,
        );
        expect(badEdit.hasActiveElevationOverride, isFalse);
        final ignored = CoreEngine.applyEdits(loopActivity, badEdit);
        expect(
          ignored.trackpoints.map((p) => p.elevationMeters),
          [100.0, 130.0, 110.0, 150.0, 100.0],
        );

        final singlePoint = Activity(
          title: 'Single',
          description: '',
          sportType: SportType.running,
          trackpoints: [
            Trackpoint(timestamp: t0, latitude: 14.6, longitude: 120.9),
          ],
          laps: const [],
          availableChannels: const {Channel.gps},
        );
        final editedSingle = CoreEngine.applyEdits(
          singlePoint,
          const ActivityEdit(
            elevationGainOverrideMeters: 50.0,
            elevationOffsetMeters: 10.0,
          ),
        );
        expect(editedSingle.trackpoints.single.elevationMeters, closeTo(10.0, 1e-6));
        expect(editedSingle.availableChannels, contains(Channel.elevation));
      },
    );
  });

  group('PaceOverride, PaceSplit, and ActivityEdit domain models', () {
    test('PaceOverride constants, isActive, copyWith, and value equality', () {
      expect(PaceOverride.metricSplitLengthMeters, 1000.0);
      expect(PaceOverride.imperialSplitLengthMeters, 1609.344);

      const inactiveOverall = PaceOverride();
      expect(inactiveOverall.mode, PaceOverrideMode.overall);
      expect(inactiveOverall.isActive, isFalse);

      const activeOverall = PaceOverride(overallPaceSecondsPerKm: 300.0);
      expect(activeOverall.isActive, isTrue);

      const activeSplitA = PaceOverride(
        mode: PaceOverrideMode.perSplit,
        splitPacesSecondsPerKm: {1: 280.0, 2: 310.0},
        splitLengthMeters: PaceOverride.imperialSplitLengthMeters,
      );
      const activeSplitB = PaceOverride(
        mode: PaceOverrideMode.perSplit,
        splitPacesSecondsPerKm: {2: 310.0, 1: 280.0},
        splitLengthMeters: PaceOverride.imperialSplitLengthMeters,
      );
      expect(activeSplitA.isActive, isTrue);
      expect(activeSplitA, equals(activeSplitB));
      expect(activeSplitA.hashCode, equals(activeSplitB.hashCode));

      final modified = activeSplitA.copyWith(
        splitPacesSecondsPerKm: {1: 290.0},
      );
      expect(modified, isNot(equals(activeSplitA)));
      expect(modified.splitLengthMeters, PaceOverride.imperialSplitLengthMeters);

      const emptyPerSplit = PaceOverride(mode: PaceOverrideMode.perSplit);
      expect(emptyPerSplit.isActive, isFalse);
    });

    test('PaceSplit stores split metadata and override flags', () {
      const split = PaceSplit(
        index: 1,
        startDistanceMeters: 0.0,
        endDistanceMeters: 1000.0,
        distanceMeters: 1000.0,
        sourcePaceSecondsPerKm: 320.0,
        effectivePaceSecondsPerKm: 295.0,
        isOverridden: true,
        isPartial: false,
      );
      expect(split.index, 1);
      expect(split.distanceMeters, 1000.0);
      expect(split.sourcePaceSecondsPerKm, 320.0);
      expect(split.effectivePaceSecondsPerKm, 295.0);
      expect(split.isOverridden, isTrue);
      expect(split.isPartial, isFalse);
    });

    test('ActivityEdit exposes active override getters and copyWith', () {
      const emptyEdit = ActivityEdit();
      expect(emptyEdit.hasActiveElevationOverride, isFalse);
      expect(emptyEdit.hasActivePaceOverride, isFalse);

      final updated = emptyEdit.copyWith(
        elevationGainOverrideMeters: 0.0,
        elevationOffsetMeters: 12.0,
        paceOverride: const PaceOverride(overallPaceSecondsPerKm: 300.0),
      );
      expect(updated.hasActiveElevationOverride, isTrue);
      expect(updated.hasActivePaceOverride, isTrue);
      expect(updated.elevationGainOverrideMeters, 0.0);
      expect(updated.elevationOffsetMeters, 12.0);
      expect(updated.paceOverride?.overallPaceSecondsPerKm, 300.0);
    });
  });

  group('Pace Override core pipeline and Lap remapping', () {
    Activity buildMultiLapVariableRun() {
      // 2 km activity with non-uniform speed + 60 s stationary gap + 2 laps (0..1000 m, 1000..2000 m).
      // Total source duration = 720 s.
      return Activity(
        title: 'Variable Multi-Lap Run',
        description: '',
        sportType: SportType.running,
        trackpoints: [
          Trackpoint(
            timestamp: t0,
            latitude: 14.6000,
            longitude: 120.9840,
            cumulativeDistanceMeters: 0.0,
            heartRateBpm: 140,
            cadenceRpm: 170,
          ),
          Trackpoint(
            timestamp: t0.add(const Duration(seconds: 120)),
            latitude: 14.6045,
            longitude: 120.9840,
            cumulativeDistanceMeters: 500.0,
            heartRateBpm: 150,
            cadenceRpm: 175,
          ),
          Trackpoint(
            timestamp: t0.add(const Duration(seconds: 180)),
            latitude: 14.6045,
            longitude: 120.9840,
            cumulativeDistanceMeters: 500.0,
            heartRateBpm: 120,
            cadenceRpm: 0,
          ),
          Trackpoint(
            timestamp: t0.add(const Duration(seconds: 360)),
            latitude: 14.6090,
            longitude: 120.9840,
            cumulativeDistanceMeters: 1000.0,
            heartRateBpm: 160,
            cadenceRpm: 180,
          ),
          Trackpoint(
            timestamp: t0.add(const Duration(seconds: 720)),
            latitude: 14.6180,
            longitude: 120.9840,
            cumulativeDistanceMeters: 2000.0,
            heartRateBpm: 165,
            cadenceRpm: 182,
          ),
        ],
        laps: [
          Lap(
            startTime: t0,
            endTime: t0.add(const Duration(seconds: 360)),
            distanceMeters: 1000.0,
            avgHeartRateBpm: 145,
            maxHeartRateBpm: 160,
            avgCadenceRpm: 175,
            maxCadenceRpm: 180,
            calories: 80,
          ),
          Lap(
            startTime: t0.add(const Duration(seconds: 360)),
            endTime: t0.add(const Duration(seconds: 720)),
            distanceMeters: 1000.0,
            avgHeartRateBpm: 163,
            maxHeartRateBpm: 165,
            avgCadenceRpm: 181,
            maxCadenceRpm: 182,
            calories: 85,
          ),
        ],
        availableChannels: const {
          Channel.gps,
          Channel.distance,
          Channel.heartRate,
          Channel.cadence,
        },
        calories: 165,
      );
    }

    Activity buildStraddlingRun() {
      // 2.5 km run with trackpoints at 0, 600, 1400 (straddles 1000 m boundary), 2000, 2500 m.
      // Split 1 (0..1000m): 180s + 280s * (400/800) = 320s
      // Split 2 (1000..2000m): 280s * (400/800) + 240s = 380s
      // Split 3 (2000..2500m, 500m): 180s
      return Activity(
        title: 'Straddling Run',
        description: '',
        sportType: SportType.running,
        trackpoints: [
          Trackpoint(timestamp: t0, cumulativeDistanceMeters: 0.0),
          Trackpoint(
            timestamp: t0.add(const Duration(seconds: 180)),
            cumulativeDistanceMeters: 600.0,
          ),
          Trackpoint(
            timestamp: t0.add(const Duration(seconds: 460)),
            cumulativeDistanceMeters: 1400.0,
          ),
          Trackpoint(
            timestamp: t0.add(const Duration(seconds: 700)),
            cumulativeDistanceMeters: 2000.0,
          ),
          Trackpoint(
            timestamp: t0.add(const Duration(seconds: 880)),
            cumulativeDistanceMeters: 2500.0,
          ),
        ],
        laps: [
          Lap(
            startTime: t0,
            endTime: t0.add(const Duration(seconds: 880)),
            distanceMeters: 2500.0,
          ),
        ],
        availableChannels: const {Channel.distance},
      );
    }

    Activity buildFourKmFlatRun() {
      return Activity(
        title: 'Four Km Flat',
        description: '',
        sportType: SportType.running,
        trackpoints: [
          for (var i = 0; i < 5; i++)
            Trackpoint(
              timestamp: t0.add(Duration(seconds: i * 300)),
              latitude: 14.6000 + i * 0.009,
              longitude: 120.9840,
              elevationMeters: 100.0,
              cumulativeDistanceMeters: i * 1000.0,
            ),
        ],
        laps: [
          Lap(
            startTime: t0,
            endTime: t0.add(const Duration(seconds: 1200)),
            distanceMeters: 4000.0,
          ),
        ],
        availableChannels: const {
          Channel.gps,
          Channel.elevation,
          Channel.distance,
        },
      );
    }

    Activity activityWithDistance(double distanceMeters) {
      return Activity(
        title: 'Exact Boundary Run',
        description: '',
        sportType: SportType.running,
        trackpoints: [
          Trackpoint(timestamp: t0, cumulativeDistanceMeters: 0.0),
          Trackpoint(
            timestamp: t0.add(const Duration(seconds: 1000)),
            cumulativeDistanceMeters: distanceMeters,
          ),
        ],
        laps: [
          Lap(
            startTime: t0,
            endTime: t0.add(const Duration(seconds: 1000)),
            distanceMeters: distanceMeters,
          ),
        ],
        availableChannels: const {Channel.distance},
      );
    }

    test(
      'Overall Pace Override scales inter-trackpoint deltas proportionally, anchors startTime, scales stationary gaps, and remaps Laps',
      () {
        final multiLapVariableRun = buildMultiLapVariableRun();
        final edited = CoreEngine.applyEdits(
          multiLapVariableRun,
          const ActivityEdit(
            paceOverride: PaceOverride(
              mode: PaceOverrideMode.overall,
              overallPaceSecondsPerKm: 300.0,
            ),
          ),
        );
        expect(
          edited.trackpoints.first.timestamp,
          multiLapVariableRun.trackpoints.first.timestamp,
        );
        expect(
          CoreEngine.computeSummary(edited).duration,
          const Duration(seconds: 600),
        );
        expect(
          CoreEngine.computeSummary(edited).avgPaceSecondsPerKm,
          closeTo(300.0, 0.05),
        );
        // Segment ratios preserved (120:60:180:360 * 5/6 -> 100:50:150:300).
        expect(
          edited.trackpoints[1].timestamp.difference(edited.trackpoints[0].timestamp),
          const Duration(seconds: 100),
        );
        expect(
          edited.trackpoints[2].timestamp.difference(edited.trackpoints[1].timestamp),
          const Duration(seconds: 50),
        );
        expect(edited.laps[0].startTime, edited.trackpoints.first.timestamp);
        expect(edited.laps[0].endTime, edited.laps[1].startTime);
        expect(edited.laps[1].endTime, edited.trackpoints.last.timestamp);
        expect(
          edited.laps[0].distanceMeters,
          multiLapVariableRun.laps[0].distanceMeters,
        );
        expect(
          edited.laps[0].avgHeartRateBpm,
          multiLapVariableRun.laps[0].avgHeartRateBpm,
        );
        expect(edited.laps[0].calories, multiLapVariableRun.laps[0].calories);
        // Source remains untouched.
        expect(
          multiLapVariableRun.trackpoints.last.timestamp,
          t0.add(const Duration(seconds: 720)),
        );
        expect(
          multiLapVariableRun.laps[0].endTime,
          t0.add(const Duration(seconds: 360)),
        );
      },
    );

    test(
      'per-Pace Split retimes straddling trackpoint segments and trailing partial splits while leaving unedited splits untouched',
      () {
        final straddlingRun = buildStraddlingRun();
        const split2SourceDurationMs = 380000;
        final splits = CoreEngine.computePaceSplits(
          straddlingRun,
          paceOverride: const PaceOverride(
            mode: PaceOverrideMode.perSplit,
            splitPacesSecondsPerKm: {1: 240.0, 3: 300.0},
            splitLengthMeters: 1000.0,
          ),
          splitLengthMeters: 1000.0,
        );
        expect(splits.length, 3);
        expect(splits[2].distanceMeters, closeTo(500.0, 1e-6));
        expect(splits[2].isPartial, isTrue);
        expect(splits[0].sourcePaceSecondsPerKm, closeTo(320.0, 0.01));
        expect(splits[0].effectivePaceSecondsPerKm, closeTo(240.0, 0.01));
        expect(splits[0].isOverridden, isTrue);
        expect(splits[1].isOverridden, isFalse);
        expect(splits[1].effectivePaceSecondsPerKm, closeTo(380.0, 0.01));
        expect(splits[2].effectivePaceSecondsPerKm, closeTo(300.0, 0.01));

        final edited = CoreEngine.applyEdits(
          straddlingRun,
          const ActivityEdit(
            paceOverride: PaceOverride(
              mode: PaceOverrideMode.perSplit,
              splitPacesSecondsPerKm: {1: 240.0, 3: 300.0},
              splitLengthMeters: 1000.0,
            ),
          ),
        );
        const expectedDurationMs = 240000 + split2SourceDurationMs + 150000;
        expect(
          CoreEngine.computeSummary(edited).duration.inMilliseconds,
          closeTo(expectedDurationMs, 2),
        );
        // Straddling trackpoints: p1 at 135s, p2 at 380s, p3 at 620s, p4 at 770s.
        expect(
          edited.trackpoints[1].timestamp.difference(t0).inSeconds,
          135,
        );
        expect(
          edited.trackpoints[2].timestamp.difference(t0).inSeconds,
          380,
        );
      },
    );

    test(
      'fixed pipeline applies Distance Override before Pace Override and Elevation Override, and preserves split overrides by 1-based index',
      () {
        final fourKmFlatRun = buildFourKmFlatRun();
        const edit = ActivityEdit(
          distanceOverrideMeters: 5370.0,
          paceOverride: PaceOverride(
            mode: PaceOverrideMode.perSplit,
            splitPacesSecondsPerKm: {2: 270.0, 99: 200.0},
            splitLengthMeters: 1000.0,
          ),
          elevationGainOverrideMeters: 100.0,
        );
        final splits = CoreEngine.computePaceSplits(
          fourKmFlatRun,
          distanceOverrideMeters: 5370.0,
          paceOverride: edit.paceOverride,
          splitLengthMeters: 1000.0,
        );
        expect(splits.length, 6);
        expect(splits[5].distanceMeters, closeTo(370.0, 1e-6));
        expect(splits[1].isOverridden, isTrue);
        expect(splits[1].effectivePaceSecondsPerKm, closeTo(270.0, 0.01));

        final edited = CoreEngine.applyEdits(fourKmFlatRun, edit);
        expect(
          CoreEngine.computeSummary(edited).gpsDistanceMeters,
          closeTo(5370.0, 0.01),
        );
        expect(
          CoreEngine.computeSummary(edited).elevationGainMeters,
          closeTo(100.0, 0.01),
        );
        // Source 1200s over 5370m (~223.464 s/km) + (270 - 223.464)s in split 2 ~= 1246.536s.
        expect(
          CoreEngine.computeSummary(edited).duration.inMilliseconds,
          closeTo(1246536, 5),
        );
      },
    );

    test(
      'Review Focus edge cases: exact boundary float dust, zero-duration fallback, distance jitter, between-point laps, and <2 trackpoint / 0-distance no-op',
      () {
        // 1. Float dust: 5000.000000000001 m -> 5 splits (not 6); 3 * 1609.344 m -> 3 imperial splits (not 4)
        final exactMetricSplits = CoreEngine.computePaceSplits(
          activityWithDistance(5000.0 + 1e-9),
          splitLengthMeters: PaceOverride.metricSplitLengthMeters,
        );
        expect(exactMetricSplits.length, 5);
        expect(exactMetricSplits.last.isPartial, isFalse);

        final exactImperialSplits = CoreEngine.computePaceSplits(
          activityWithDistance(3 * PaceOverride.imperialSplitLengthMeters + 1e-9),
          splitLengthMeters: PaceOverride.imperialSplitLengthMeters,
        );
        expect(exactImperialSplits.length, 3);
        expect(exactImperialSplits.last.isPartial, isFalse);

        // 2. Zero source duration (all timestamps equal): Overall and per-Split fall back to distance-proportional timing
        final zeroDurationActivity = Activity(
          title: 'Zero Duration',
          description: '',
          sportType: SportType.running,
          trackpoints: [
            Trackpoint(timestamp: t0, cumulativeDistanceMeters: 0.0),
            Trackpoint(timestamp: t0, cumulativeDistanceMeters: 1000.0),
            Trackpoint(timestamp: t0, cumulativeDistanceMeters: 2000.0),
          ],
          laps: [
            Lap(startTime: t0, endTime: t0, distanceMeters: 2000.0),
          ],
          availableChannels: const {Channel.distance},
        );
        final zeroDurOverall = CoreEngine.applyEdits(
          zeroDurationActivity,
          const ActivityEdit(
            paceOverride: PaceOverride(
              mode: PaceOverrideMode.overall,
              overallPaceSecondsPerKm: 300.0,
            ),
          ),
        );
        expect(
          CoreEngine.computeSummary(zeroDurOverall).duration,
          const Duration(seconds: 600),
        );
        final zeroDurSplit = CoreEngine.applyEdits(
          zeroDurationActivity,
          const ActivityEdit(
            paceOverride: PaceOverride(
              mode: PaceOverrideMode.perSplit,
              splitPacesSecondsPerKm: {1: 300.0, 2: 360.0},
            ),
          ),
        );
        expect(
          CoreEngine.computeSummary(zeroDurSplit).duration,
          const Duration(seconds: 660),
        );

        // 3. Distance jitter (d[2] < d[1]) and Lap boundary between trackpoints: monotonic timestamps & non-collapsed laps
        final jitterAndBetweenPointLapActivity = Activity(
          title: 'Jitter And Mid-Segment Lap',
          description: '',
          sportType: SportType.running,
          trackpoints: [
            Trackpoint(timestamp: t0, cumulativeDistanceMeters: 0.0),
            Trackpoint(
              timestamp: t0.add(const Duration(seconds: 120)),
              cumulativeDistanceMeters: 500.0,
            ),
            Trackpoint(
              timestamp: t0.add(const Duration(seconds: 140)),
              cumulativeDistanceMeters: 490.0,
            ),
            Trackpoint(
              timestamp: t0.add(const Duration(seconds: 240)),
              cumulativeDistanceMeters: 1000.0,
            ),
            Trackpoint(
              timestamp: t0.add(const Duration(seconds: 480)),
              cumulativeDistanceMeters: 2000.0,
            ),
          ],
          laps: [
            Lap(
              startTime: t0,
              endTime: t0.add(const Duration(seconds: 360)),
              distanceMeters: 1500.0,
            ),
            Lap(
              startTime: t0.add(const Duration(seconds: 360)),
              endTime: t0.add(const Duration(seconds: 480)),
              distanceMeters: 500.0,
            ),
          ],
          availableChannels: const {Channel.distance},
        );
        final jitterEdited = CoreEngine.applyEdits(
          jitterAndBetweenPointLapActivity,
          const ActivityEdit(
            paceOverride: PaceOverride(
              mode: PaceOverrideMode.overall,
              overallPaceSecondsPerKm: 300.0,
            ),
          ),
        );
        for (var i = 1; i < jitterEdited.trackpoints.length; i++) {
          expect(
            jitterEdited.trackpoints[i].timestamp
                .isBefore(jitterEdited.trackpoints[i - 1].timestamp),
            isFalse,
          );
        }
        expect(jitterEdited.laps[0].duration.inSeconds, greaterThan(0));
        expect(jitterEdited.laps[1].duration.inSeconds, greaterThan(0));
        expect(jitterEdited.laps[0].endTime, jitterEdited.laps[1].startTime);
        expect(
          jitterEdited.laps[0].endTime.difference(t0).inSeconds,
          450,
        );

        // 4. Zero distance and <2 trackpoints -> no-op and empty splits
        final singlePointActivity = Activity(
          title: 'Single Point',
          description: '',
          sportType: SportType.running,
          trackpoints: [
            Trackpoint(timestamp: t0, cumulativeDistanceMeters: 0.0),
          ],
          laps: const [],
          availableChannels: const {Channel.distance},
        );
        final zeroDistanceActivity = Activity(
          title: 'Zero Distance',
          description: '',
          sportType: SportType.running,
          trackpoints: [
            Trackpoint(timestamp: t0, cumulativeDistanceMeters: 0.0),
            Trackpoint(
              timestamp: t0.add(const Duration(seconds: 120)),
              cumulativeDistanceMeters: 0.0,
            ),
          ],
          laps: [
            Lap(
              startTime: t0,
              endTime: t0.add(const Duration(seconds: 120)),
              distanceMeters: 0.0,
            ),
          ],
          availableChannels: const {Channel.distance},
        );
        expect(CoreEngine.computePaceSplits(singlePointActivity), isEmpty);
        expect(CoreEngine.computePaceSplits(zeroDistanceActivity), isEmpty);
        final noop = CoreEngine.applyEdits(
          zeroDistanceActivity,
          const ActivityEdit(
            paceOverride: PaceOverride(
              mode: PaceOverrideMode.overall,
              overallPaceSecondsPerKm: 300.0,
            ),
          ),
        );
        expect(
          noop.trackpoints.last.timestamp,
          zeroDistanceActivity.trackpoints.last.timestamp,
        );
      },
    );

    test(
      'uses Lap-level recorded distance when trackpoints lack cumulativeDistanceMeters and supports Overall mode and Lap stripping',
      () {
        // Points have GPS (~1.11 km) without cumulativeDistanceMeters; Lap supplies 2000.0 m.
        final lapRecordedOnly = Activity(
          title: 'Lap Distance Only',
          description: '',
          sportType: SportType.running,
          trackpoints: [
            Trackpoint(
              timestamp: t0,
              latitude: 14.6000,
              longitude: 120.9840,
            ),
            Trackpoint(
              timestamp: t0.add(const Duration(seconds: 360)),
              latitude: 14.6050,
              longitude: 120.9840,
            ),
            Trackpoint(
              timestamp: t0.add(const Duration(seconds: 720)),
              latitude: 14.6100,
              longitude: 120.9840,
            ),
          ],
          laps: [
            Lap(
              startTime: t0,
              endTime: t0.add(const Duration(seconds: 720)),
              distanceMeters: 2000.0,
            ),
          ],
          availableChannels: const {Channel.gps},
        );

        final splits = CoreEngine.computePaceSplits(
          lapRecordedOnly,
          paceOverride: const PaceOverride(
            mode: PaceOverrideMode.overall,
            overallPaceSecondsPerKm: 300.0,
          ),
        );
        expect(splits.length, 2);
        expect(splits[0].sourcePaceSecondsPerKm, closeTo(360.0, 0.1));
        expect(splits[0].effectivePaceSecondsPerKm, closeTo(300.0, 0.1));
        expect(splits[0].isOverridden, isFalse);

        final editedWithLapStrip = CoreEngine.applyEdits(
          lapRecordedOnly,
          const ActivityEdit(
            paceOverride: PaceOverride(
              mode: PaceOverrideMode.overall,
              overallPaceSecondsPerKm: 300.0,
            ),
            strippedChannels: {StrippableChannel.laps},
          ),
        );
        expect(
          CoreEngine.computeSummary(editedWithLapStrip).duration,
          const Duration(seconds: 600),
        );
        expect(editedWithLapStrip.laps.single.duration, const Duration(seconds: 600));
      },
    );

    test(
      'computePaceSplits preserves fixed distances when perSplit splitLengthMeters differs from requested splitLengthMeters',
      () {
        // No-GPS, no-point-distance 2000 m indoor activity with uniform elapsed time [0s, 300s, 600s].
        // Distances resolve to [0.0, 1000.0, 2000.0] and must stay fixed during retiming.
        final indoorActivity = Activity(
          title: 'Indoor Mismatched Split Run',
          description: '',
          sportType: SportType.running,
          trackpoints: [
            Trackpoint(timestamp: t0),
            Trackpoint(timestamp: t0.add(const Duration(seconds: 300))),
            Trackpoint(timestamp: t0.add(const Duration(seconds: 600))),
          ],
          laps: [
            Lap(
              startTime: t0,
              endTime: t0.add(const Duration(seconds: 600)),
              distanceMeters: 2000.0,
            ),
          ],
          availableChannels: const {},
        );

        final splits = CoreEngine.computePaceSplits(
          indoorActivity,
          paceOverride: const PaceOverride(
            mode: PaceOverrideMode.perSplit,
            splitPacesSecondsPerKm: {1: 240.0, 2: 360.0},
            splitLengthMeters: PaceOverride.metricSplitLengthMeters,
          ),
          splitLengthMeters: PaceOverride.imperialSplitLengthMeters,
        );

        expect(splits.length, 2);
        expect(splits[0].distanceMeters, closeTo(1609.344, 1e-6));
        expect(splits[0].isPartial, isFalse);
        expect(splits[0].isOverridden, isFalse);
        expect(splits[0].sourcePaceSecondsPerKm, closeTo(300.0, 0.01));
        // 240s + 360s * (609.344 / 1000) = 459.36384s over 1.609344 km = 285.4355 s/km.
        expect(splits[0].effectivePaceSecondsPerKm, closeTo(285.4355, 0.05));

        expect(splits[1].distanceMeters, closeTo(390.656, 1e-6));
        expect(splits[1].isPartial, isTrue);
        expect(splits[1].isOverridden, isFalse);
        expect(splits[1].sourcePaceSecondsPerKm, closeTo(300.0, 0.01));
        expect(splits[1].effectivePaceSecondsPerKm, closeTo(360.0, 0.05));
      },
    );

    test(
      'per-Pace Split remaps multi-lap boundaries across edited and unedited splits while preserving lap metrics',
      () {
        final multiLapStraddling = Activity(
          title: 'Multi-Lap Straddling Run',
          description: '',
          sportType: SportType.running,
          trackpoints: [
            Trackpoint(timestamp: t0, cumulativeDistanceMeters: 0.0),
            Trackpoint(
              timestamp: t0.add(const Duration(seconds: 180)),
              cumulativeDistanceMeters: 600.0,
            ),
            Trackpoint(
              timestamp: t0.add(const Duration(seconds: 460)),
              cumulativeDistanceMeters: 1400.0,
            ),
            Trackpoint(
              timestamp: t0.add(const Duration(seconds: 700)),
              cumulativeDistanceMeters: 2000.0,
            ),
            Trackpoint(
              timestamp: t0.add(const Duration(seconds: 880)),
              cumulativeDistanceMeters: 2500.0,
            ),
          ],
          laps: [
            Lap(
              startTime: t0,
              endTime: t0.add(const Duration(seconds: 320)),
              distanceMeters: 1000.0,
              avgHeartRateBpm: 150,
              maxHeartRateBpm: 160,
              avgCadenceRpm: 176,
              maxCadenceRpm: 180,
              calories: 70,
            ),
            Lap(
              startTime: t0.add(const Duration(seconds: 320)),
              endTime: t0.add(const Duration(seconds: 880)),
              distanceMeters: 1500.0,
              avgHeartRateBpm: 162,
              maxHeartRateBpm: 170,
              avgCadenceRpm: 180,
              maxCadenceRpm: 184,
              calories: 105,
            ),
          ],
          availableChannels: const {Channel.distance},
        );

        final edited = CoreEngine.applyEdits(
          multiLapStraddling,
          const ActivityEdit(
            paceOverride: PaceOverride(
              mode: PaceOverrideMode.perSplit,
              splitPacesSecondsPerKm: {1: 240.0, 3: 300.0},
              splitLengthMeters: 1000.0,
            ),
          ),
        );

        // Retimed trackpoints: 0s, 135s, 380s, 620s, 770s.
        // Source lap boundary at 320s is halfway between 180s and 460s -> 257.5s (257500 ms).
        expect(edited.laps.length, 2);
        expect(edited.laps[0].startTime, t0);
        expect(
          edited.laps[0].endTime,
          t0.add(const Duration(milliseconds: 257500)),
        );
        expect(edited.laps[1].startTime, edited.laps[0].endTime);
        expect(
          edited.laps[1].endTime,
          t0.add(const Duration(seconds: 770)),
        );
        expect(edited.laps[0].distanceMeters, 1000.0);
        expect(edited.laps[0].avgHeartRateBpm, 150);
        expect(edited.laps[0].calories, 70);
        expect(edited.laps[1].distanceMeters, 1500.0);
        expect(edited.laps[1].avgHeartRateBpm, 162);
        expect(edited.laps[1].calories, 105);
      },
    );

    test(
      'falls back to elapsed-time and sample-index lap distance resolution when GPS and point distances are absent',
      () {
        // Elapsed-time fallback (totalDurationMs > 0): [0s, 180s, 540s] -> [0, 1000, 3000] m.
        final noGpsTimed = Activity(
          title: 'Indoor Timed Only',
          description: '',
          sportType: SportType.running,
          trackpoints: [
            Trackpoint(timestamp: t0),
            Trackpoint(timestamp: t0.add(const Duration(seconds: 180))),
            Trackpoint(timestamp: t0.add(const Duration(seconds: 540))),
          ],
          laps: [
            Lap(
              startTime: t0,
              endTime: t0.add(const Duration(seconds: 540)),
              distanceMeters: 3000.0,
            ),
          ],
          availableChannels: const {},
        );

        final timedSplits = CoreEngine.computePaceSplits(noGpsTimed);
        expect(timedSplits.length, 3);
        expect(timedSplits[0].sourcePaceSecondsPerKm, closeTo(180.0, 0.01));
        expect(timedSplits[1].sourcePaceSecondsPerKm, closeTo(180.0, 0.01));
        expect(timedSplits[2].sourcePaceSecondsPerKm, closeTo(180.0, 0.01));

        final timedPaceEdited = CoreEngine.applyEdits(
          noGpsTimed,
          const ActivityEdit(
            paceOverride: PaceOverride(
              mode: PaceOverrideMode.perSplit,
              splitPacesSecondsPerKm: {1: 240.0},
            ),
          ),
        );
        // Split 1 becomes 240s while Splits 2 and 3 remain 360s -> 600s total.
        expect(
          CoreEngine.computeSummary(timedPaceEdited).duration,
          const Duration(seconds: 600),
        );

        final timedEleEdited = CoreEngine.applyEdits(
          noGpsTimed,
          const ActivityEdit(elevationGainOverrideMeters: 90.0),
        );
        expect(
          timedEleEdited.trackpoints[1].elevationMeters,
          closeTo(30.0, 1e-6),
        );
        expect(
          timedEleEdited.trackpoints[2].elevationMeters,
          closeTo(90.0, 1e-6),
        );

        // Sample-index fallback (totalDurationMs == 0): 3 points at t0 -> [0, 1000, 2000] m.
        final noGpsZeroDuration = Activity(
          title: 'Indoor Zero Duration',
          description: '',
          sportType: SportType.running,
          trackpoints: [
            Trackpoint(timestamp: t0),
            Trackpoint(timestamp: t0),
            Trackpoint(timestamp: t0),
          ],
          laps: [
            Lap(startTime: t0, endTime: t0, distanceMeters: 2000.0),
          ],
          availableChannels: const {},
        );

        final zeroDurSplits = CoreEngine.computePaceSplits(noGpsZeroDuration);
        expect(zeroDurSplits.length, 2);
        expect(zeroDurSplits[0].distanceMeters, closeTo(1000.0, 1e-6));
        expect(zeroDurSplits[1].distanceMeters, closeTo(1000.0, 1e-6));
        expect(zeroDurSplits[0].sourcePaceSecondsPerKm, isNull);

        final zeroDurPaceEdited = CoreEngine.applyEdits(
          noGpsZeroDuration,
          const ActivityEdit(
            paceOverride: PaceOverride(
              mode: PaceOverrideMode.perSplit,
              splitPacesSecondsPerKm: {1: 300.0, 2: 360.0},
            ),
          ),
        );
        expect(
          CoreEngine.computeSummary(zeroDurPaceEdited).duration,
          const Duration(seconds: 660),
        );
        expect(
          zeroDurPaceEdited.trackpoints[1].timestamp.difference(t0),
          const Duration(seconds: 300),
        );

        final zeroDurEleEdited = CoreEngine.applyEdits(
          noGpsZeroDuration,
          const ActivityEdit(elevationGainOverrideMeters: 100.0),
        );
        expect(
          zeroDurEleEdited.trackpoints.map((p) => p.elevationMeters),
          [0.0, 50.0, 100.0],
        );
      },
    );
  });

  group(
    'Export round-trips, display geometry, export warnings, and RecentSession persistence',
    () {
      RecentSession makeSessionWithEdit({
        required Duration duration,
        required ActivityEdit edit,
      }) {
        return RecentSession(
          id: 'sess-override',
          mode: RecentSessionMode.single,
          sources: const [
            RecentSessionSourceRef(
              fileName: 'loop.fit',
              storedFileName: '0_loop.fit',
            ),
          ],
          title: 'Loop Run',
          sportType: SportType.running,
          activityStartTime: t0,
          distanceMeters: 1000.0,
          duration: duration,
          createdAt: t0,
          updatedAt: t0.add(const Duration(minutes: 15)),
          status: RecentSessionStatus.edited,
          edit: edit,
        );
      }

      const legacyRecentSessionJson = '''
{
  "version": 1,
  "sessions": [
    {
      "id": "legacy-1",
      "mode": "single",
      "sources": [
        {
          "fileName": "legacy.gpx",
          "storedFileName": "0_legacy.gpx"
        }
      ],
      "title": "Legacy Run",
      "sportType": "running",
      "activityStartTime": "2026-12-07T06:00:00.000Z",
      "distanceMeters": 5000.0,
      "durationMs": 1500000,
      "createdAt": "2026-12-07T06:30:00.000Z",
      "updatedAt": "2026-12-07T06:35:00.000Z",
      "status": "edited",
      "lastExportFormat": "fit",
      "edit": {
        "title": "Legacy Run",
        "description": null,
        "sportType": "running",
        "distanceOverrideMeters": 5100.0,
        "caloriesOverride": 400,
        "clearCalories": false,
        "deviceInfoOverride": null,
        "clearDeviceInfo": false,
        "strippedChannels": ["heartRate"]
      }
    }
  ]
}
''';

      test(
        'analyzeExportWarnings notes skewed pace on GPX and KML when Distance Override and Pace Override are both active',
        () {
          final richActivity = buildLoopActivity();
          const pairedEdit = ActivityEdit(
            distanceOverrideMeters: 5000.0,
            paceOverride: PaceOverride(
              mode: PaceOverrideMode.overall,
              overallPaceSecondsPerKm: 300.0,
            ),
          );
          final gpxWarning = CoreEngine.analyzeExportWarnings(
            richActivity,
            pairedEdit,
            ExportFormat.gpx,
          ).firstWhere(
            (w) => w.code == ExportWarningCode.gpxDropsCumulativeDistance,
          );
          expect(gpxWarning.message.toLowerCase(), contains('pace'));
          expect(gpxWarning.message, contains('Distance Override'));

          final kmlWarning = CoreEngine.analyzeExportWarnings(
            richActivity,
            pairedEdit,
            ExportFormat.kml,
          ).firstWhere(
            (w) => w.code == ExportWarningCode.kmlDropsCumulativeDistance,
          );
          expect(kmlWarning.message.toLowerCase(), contains('pace'));
          expect(kmlWarning.message, contains('Distance Override'));

          // Without Pace Override, existing Distance Override warning stays clean without claiming Pace Override is active
          final distOnlyGpx = CoreEngine.analyzeExportWarnings(
            richActivity,
            const ActivityEdit(distanceOverrideMeters: 5000.0),
            ExportFormat.gpx,
          ).firstWhere(
            (w) => w.code == ExportWarningCode.gpxDropsCumulativeDistance,
          );
          expect(distOnlyGpx.message, isNot(contains('Pace Override')));
        },
      );

      test(
        'FIT, TCX, GPX, and KML export and re-parse preserve Elevation Override and Pace Override',
        () {
          final richActivity = buildLoopActivity();
          const edit = ActivityEdit(
            distanceOverrideMeters: 2000.0,
            paceOverride: PaceOverride(
              mode: PaceOverrideMode.overall,
              overallPaceSecondsPerKm: 300.0,
            ),
            elevationGainOverrideMeters: 120.0,
            elevationOffsetMeters: 15.0,
          );

          final fitParsed = CoreEngine.parseFit(
            CoreEngine.exportFit(richActivity, edit).bytes,
          );
          expect(fitParsed.summary.duration.inSeconds, closeTo(600, 1));
          expect(fitParsed.summary.elevationGainMeters, closeTo(120.0, 1.0));
          expect(
            fitParsed.activity.trackpoints.first.elevationMeters,
            closeTo(115.0, 0.5),
          );
          expect(
            fitParsed.activity.laps.last.endTime
                .difference(fitParsed.activity.laps.first.startTime)
                .inSeconds,
            closeTo(600, 1),
          );

          final tcxParsed = CoreEngine.parseTcx(
            CoreEngine.exportTcx(richActivity, edit).bytes,
          );
          expect(tcxParsed.summary.duration.inSeconds, closeTo(600, 1));
          expect(tcxParsed.summary.elevationGainMeters, closeTo(120.0, 0.5));
          expect(
            tcxParsed.activity.trackpoints.first.elevationMeters,
            closeTo(115.0, 0.2),
          );

          final gpxParsed = CoreEngine.parseGpx(
            CoreEngine.exportGpx(richActivity, edit).bytes,
          );
          expect(gpxParsed.summary.duration.inSeconds, closeTo(600, 1));
          expect(gpxParsed.summary.elevationGainMeters, closeTo(120.0, 0.5));

          final kmlParsed = CoreEngine.parseKml(
            CoreEngine.exportKml(richActivity, edit).bytes,
          );
          expect(kmlParsed.summary.duration.inSeconds, closeTo(600, 1));
          expect(kmlParsed.summary.elevationGainMeters, closeTo(120.0, 0.5));
        },
      );

      test(
        'buildDisplayGeometry reflects updated elevationSeries and paceSeries after overrides',
        () {
          final richActivity = buildLoopActivity();
          final edited = CoreEngine.applyEdits(
            richActivity,
            const ActivityEdit(
              paceOverride: PaceOverride(
                mode: PaceOverrideMode.overall,
                overallPaceSecondsPerKm: 240.0,
              ),
              elevationGainOverrideMeters: 150.0,
              elevationOffsetMeters: 25.0,
            ),
          );
          final geometry = CoreEngine.buildDisplayGeometry(edited);
          expect(geometry.elevationSeries.first.value, closeTo(125.0, 0.1));
          expect(geometry.paceSeries, isNotEmpty);
          expect(geometry.paceSeries.first.value, closeTo(240.0, 5.0));
        },
      );

      test(
        'RecentSessionStore round-trips Elevation Override and Pace Override (including splitLengthMeters) and decodes legacy JSON cleanly',
        () {
          final session = makeSessionWithEdit(
            duration: const Duration(minutes: 10),
            edit: const ActivityEdit(
              elevationGainOverrideMeters: 0.0,
              elevationOffsetMeters: -25.5,
              paceOverride: PaceOverride(
                mode: PaceOverrideMode.perSplit,
                overallPaceSecondsPerKm: 300.0,
                splitPacesSecondsPerKm: {1: 285.0, 3: 310.0},
                splitLengthMeters: PaceOverride.imperialSplitLengthMeters,
              ),
            ),
          );
          final decoded = CoreEngine.decodeRecentSessions(
            CoreEngine.encodeRecentSessions([session]),
          ).single;
          expect(decoded.edit.elevationGainOverrideMeters, 0.0);
          expect(decoded.edit.elevationOffsetMeters, -25.5);
          expect(decoded.edit.paceOverride?.mode, PaceOverrideMode.perSplit);
          expect(
            decoded.edit.paceOverride?.splitPacesSecondsPerKm,
            {1: 285.0, 3: 310.0},
          );
          expect(
            decoded.edit.paceOverride?.splitLengthMeters,
            PaceOverride.imperialSplitLengthMeters,
          );

          // Legacy JSON without new keys still decodes with null elevation/pace overrides
          final legacyDecoded =
              CoreEngine.decodeRecentSessions(legacyRecentSessionJson).single;
          expect(legacyDecoded.edit.elevationGainOverrideMeters, isNull);
          expect(legacyDecoded.edit.elevationOffsetMeters, isNull);
          expect(legacyDecoded.edit.paceOverride, isNull);
          expect(legacyDecoded.edit.distanceOverrideMeters, 5100.0);
          expect(
            legacyDecoded.edit.strippedChannels,
            {StrippableChannel.heartRate},
          );
        },
      );

      test(
        'RecentSessionStore persists overall PaceOverride and defensively drops invalid or inactive override fields in JSON',
        () {
          final overallSession = makeSessionWithEdit(
            duration: const Duration(minutes: 10),
            edit: const ActivityEdit(
              paceOverride: PaceOverride(
                mode: PaceOverrideMode.overall,
                overallPaceSecondsPerKm: 285.0,
              ),
            ),
          );
          final overallDecoded = CoreEngine.decodeRecentSessions(
            CoreEngine.encodeRecentSessions([overallSession]),
          ).single;
          expect(overallDecoded.edit.paceOverride?.mode, PaceOverrideMode.overall);
          expect(
            overallDecoded.edit.paceOverride?.overallPaceSecondsPerKm,
            285.0,
          );
          expect(
            overallDecoded.edit.paceOverride?.splitLengthMeters,
            PaceOverride.metricSplitLengthMeters,
          );

          // Inactive PaceOverride is omitted on encode; negative/non-positive/malformed JSON values are dropped on decode.
          final inactiveSession = makeSessionWithEdit(
            duration: const Duration(minutes: 10),
            edit: const ActivityEdit(
              paceOverride: PaceOverride(
                mode: PaceOverrideMode.perSplit,
                splitPacesSecondsPerKm: {},
              ),
            ),
          );
          final encodedInactive =
              CoreEngine.encodeRecentSessions([inactiveSession]);
          expect(encodedInactive, isNot(contains('"paceOverride"')));
          expect(
            CoreEngine.decodeRecentSessions(encodedInactive)
                .single
                .edit
                .paceOverride,
            isNull,
          );

          const malformedOverrideJson = '''
{
  "version": 1,
  "sessions": [
    {
      "id": "malformed-overrides",
      "mode": "single",
      "sources": [{"fileName": "a.gpx", "storedFileName": "0_a.gpx"}],
      "title": "Malformed",
      "sportType": "running",
      "activityStartTime": "2026-12-07T06:00:00.000Z",
      "distanceMeters": 1000.0,
      "durationMs": 300000,
      "createdAt": "2026-12-07T06:00:00.000Z",
      "updatedAt": "2026-12-07T06:05:00.000Z",
      "status": "edited",
      "edit": {
        "elevationGainOverrideMeters": -5.0,
        "elevationOffsetMeters": "bad",
        "paceOverride": {
          "mode": "perSplit",
          "overallPaceSecondsPerKm": -10,
          "splitPacesSecondsPerKm": {"0": 300.0, "abc": 300.0, "2": -20.0, "3": 295.0},
          "splitLengthMeters": 0
        }
      }
    }
  ]
}
''';
          final sanitized =
              CoreEngine.decodeRecentSessions(malformedOverrideJson).single;
          expect(sanitized.edit.elevationGainOverrideMeters, isNull);
          expect(sanitized.edit.elevationOffsetMeters, isNull);
          expect(sanitized.edit.paceOverride?.mode, PaceOverrideMode.perSplit);
          expect(sanitized.edit.paceOverride?.overallPaceSecondsPerKm, isNull);
          expect(
            sanitized.edit.paceOverride?.splitPacesSecondsPerKm,
            {3: 295.0},
          );
          expect(
            sanitized.edit.paceOverride?.splitLengthMeters,
            PaceOverride.metricSplitLengthMeters,
          );
        },
      );
    },
  );

  group('Distance Override and Pace Split bounds', () {
    test(
      'applyDistanceOverride ignores non-finite values and clamps above maxDistanceOverrideMeters',
      () {
        final activity = buildLoopActivity();
        expect(SummaryCalculator.maxDistanceOverrideMeters, 500000.0);

        final nanResult = CoreEngine.applyDistanceOverride(activity, double.nan);
        expect(identical(nanResult, activity), isTrue);

        final infResult =
            CoreEngine.applyDistanceOverride(activity, double.infinity);
        expect(identical(infResult, activity), isTrue);

        final clamped =
            CoreEngine.applyDistanceOverride(activity, 1000000.0);
        expect(
          CoreEngine.computeSummary(clamped).gpsDistanceMeters,
          closeTo(SummaryCalculator.maxDistanceOverrideMeters, 1e-6),
        );
      },
    );

    test(
      'PaceOverride and computePaceSplits enforce minSplitLengthMeters and maxPaceSplits',
      () {
        final activity = buildLoopActivity();
        expect(PaceOverride.minSplitLengthMeters, 100.0);
        expect(PaceOverride.maxPaceSplits, 500);

        const belowMinSplit = PaceOverride(
          mode: PaceOverrideMode.perSplit,
          splitPacesSecondsPerKm: {1: 300.0},
          splitLengthMeters: 50.0,
        );
        expect(belowMinSplit.isActive, isFalse);

        expect(
          CoreEngine.computePaceSplits(activity, splitLengthMeters: 10.0),
          isEmpty,
        );

        final cappedByDistance = CoreEngine.computePaceSplits(
          activity,
          distanceOverrideMeters: 1000000.0,
          splitLengthMeters: 1000.0,
        );
        expect(cappedByDistance.length, lessThanOrEqualTo(PaceOverride.maxPaceSplits));
        expect(cappedByDistance.length, 500);

        final cappedBySplitCount = CoreEngine.computePaceSplits(
          activity,
          distanceOverrideMeters: 500000.0,
          splitLengthMeters: 100.0,
        );
        expect(cappedBySplitCount.length, PaceOverride.maxPaceSplits);
      },
    );

    test(
      'applyEdits with extreme pace does not throw on Duration overflow',
      () {
        final activity = buildLoopActivity();
        final edited = CoreEngine.applyEdits(
          activity,
          const ActivityEdit(
            paceOverride: PaceOverride(
              mode: PaceOverrideMode.overall,
              overallPaceSecondsPerKm: 1e12,
            ),
          ),
        );
        expect(edited.trackpoints.length, activity.trackpoints.length);
        expect(
          edited.trackpoints.last.timestamp,
          activity.trackpoints.last.timestamp,
        );
      },
    );

    test(
      'parseDistanceOverrideMeters enforces maxDistanceOverrideMeters',
      () {
        expect(
          parseDistanceOverrideMeters('600', units: UnitSystem.metric),
          isNull,
        );
        expect(
          parseDistanceOverrideMeters('500', units: UnitSystem.metric),
          500000.0,
        );
        expect(
          parseDistanceOverrideMeters('400', units: UnitSystem.imperial),
          isNull,
        );
      },
    );
  });

  group('Barometric creator tagging on GPX and TCX export', () {
    String? gpxCreatorOf(ExportResult result) {
      final doc = XmlDocument.parse(utf8.decode(result.bytes));
      return doc.rootElement.getAttribute('creator');
    }

    String? tcxCreatorNameOf(ExportResult result) {
      final doc = XmlDocument.parse(utf8.decode(result.bytes));
      final creators = doc.findAllElements('Creator');
      if (creators.isEmpty) return null;
      final names = creators.first.findElements('Name');
      return names.isEmpty ? null : names.first.innerText;
    }

    test(
      'GPX export appends "with barometer" to creator when Elevation Override is active',
      () {
        final withDevice = buildLoopActivity().copyWith(
          deviceInfo: 'Apple Watch',
        );
        final withoutDevice = buildLoopActivity();

        final withDeviceExport = CoreEngine.exportGpx(
          withDevice,
          const ActivityEdit(elevationGainOverrideMeters: 0.0),
        );
        expect(gpxCreatorOf(withDeviceExport), 'Apple Watch with barometer');

        final withoutDeviceExport = CoreEngine.exportGpx(
          withoutDevice,
          const ActivityEdit(elevationOffsetMeters: -83.0),
        );
        expect(gpxCreatorOf(withoutDeviceExport), 'GPX Lab with barometer');
      },
    );

    test(
      'TCX export appends "with barometer" to Creator Name when Elevation Override is active',
      () {
        final withDevice = buildLoopActivity().copyWith(
          deviceInfo: 'Apple Watch',
        );
        final withoutDevice = buildLoopActivity();

        final withDeviceExport = CoreEngine.exportTcx(
          withDevice,
          const ActivityEdit(elevationGainOverrideMeters: 0.0),
        );
        expect(tcxCreatorNameOf(withDeviceExport), 'Apple Watch with barometer');

        final withoutDeviceExport = CoreEngine.exportTcx(
          withoutDevice,
          const ActivityEdit(elevationOffsetMeters: -83.0),
        );
        expect(tcxCreatorNameOf(withoutDeviceExport), 'GPX Lab with barometer');
      },
    );

    test(
      'GPX and TCX export do not duplicate "with barometer" when creator already contains it',
      () {
        final lowerBaro = buildLoopActivity().copyWith(
          deviceInfo: 'Garmin Edge 530 with barometer',
        );
        final mixedBaro = buildLoopActivity().copyWith(
          deviceInfo: 'Custom Watch With Barometer',
        );
        const edit = ActivityEdit(elevationGainOverrideMeters: 0.0);

        expect(
          gpxCreatorOf(CoreEngine.exportGpx(lowerBaro, edit)),
          'Garmin Edge 530 with barometer',
        );
        expect(
          gpxCreatorOf(CoreEngine.exportGpx(mixedBaro, edit)),
          'Custom Watch With Barometer',
        );
        expect(
          tcxCreatorNameOf(CoreEngine.exportTcx(lowerBaro, edit)),
          'Garmin Edge 530 with barometer',
        );
        expect(
          tcxCreatorNameOf(CoreEngine.exportTcx(mixedBaro, edit)),
          'Custom Watch With Barometer',
        );
      },
    );

    test(
      'GPX and TCX export omit barometric tag when Elevation Override is inactive, disabled, elevation is stripped, or device info is cleared/stripped',
      () {
        final withDevice = buildLoopActivity().copyWith(
          deviceInfo: 'Apple Watch',
        );
        final withoutDevice = buildLoopActivity();

        // Inactive Elevation Override (none or zero offset alone)
        expect(
          gpxCreatorOf(CoreEngine.exportGpx(withDevice, const ActivityEdit())),
          'Apple Watch',
        );
        expect(
          tcxCreatorNameOf(
            CoreEngine.exportTcx(withoutDevice, const ActivityEdit()),
          ),
          isNull,
        );
        expect(
          gpxCreatorOf(
            CoreEngine.exportGpx(
              withDevice,
              const ActivityEdit(elevationOffsetMeters: 0.0),
            ),
          ),
          'Apple Watch',
        );

        // Toggle explicitly disabled
        const disabledEdit = ActivityEdit(
          elevationGainOverrideMeters: 0.0,
          tagBarometricCreator: false,
        );
        expect(
          gpxCreatorOf(CoreEngine.exportGpx(withDevice, disabledEdit)),
          'Apple Watch',
        );
        expect(
          tcxCreatorNameOf(CoreEngine.exportTcx(withoutDevice, disabledEdit)),
          isNull,
        );

        // Elevation stripped takes precedence over Elevation Override
        const strippedEleEdit = ActivityEdit(
          elevationGainOverrideMeters: 0.0,
          strippedChannels: {StrippableChannel.elevation},
        );
        expect(
          gpxCreatorOf(CoreEngine.exportGpx(withDevice, strippedEleEdit)),
          'Apple Watch',
        );
        expect(
          tcxCreatorNameOf(CoreEngine.exportTcx(withoutDevice, strippedEleEdit)),
          isNull,
        );

        // Device / Creator Info cleared
        const clearedDeviceEdit = ActivityEdit(
          elevationGainOverrideMeters: 0.0,
          clearDeviceInfo: true,
        );
        expect(
          gpxCreatorOf(CoreEngine.exportGpx(withDevice, clearedDeviceEdit)),
          'GPX Lab',
        );
        expect(
          tcxCreatorNameOf(CoreEngine.exportTcx(withDevice, clearedDeviceEdit)),
          isNull,
        );

        // Device / Creator Info stripped
        const strippedDeviceEdit = ActivityEdit(
          elevationGainOverrideMeters: 0.0,
          strippedChannels: {StrippableChannel.deviceInfo},
        );
        expect(
          gpxCreatorOf(CoreEngine.exportGpx(withDevice, strippedDeviceEdit)),
          'GPX Lab',
        );
        expect(
          tcxCreatorNameOf(
            CoreEngine.exportTcx(withDevice, strippedDeviceEdit),
          ),
          isNull,
        );
      },
    );

    test(
      'RecentSessionStore persists tagBarometricCreator=false and defaults missing legacy key to true',
      () {
        final sessionDisabled = RecentSession(
          id: 'baro-disabled',
          mode: RecentSessionMode.single,
          sources: const [
            RecentSessionSourceRef(
              fileName: 'track.gpx',
              storedFileName: '0_track.gpx',
            ),
          ],
          title: 'Track Session',
          sportType: SportType.running,
          activityStartTime: t0,
          distanceMeters: 1000.0,
          duration: const Duration(minutes: 4),
          createdAt: t0,
          updatedAt: t0,
          status: RecentSessionStatus.edited,
          edit: const ActivityEdit(
            elevationGainOverrideMeters: 0.0,
            tagBarometricCreator: false,
          ),
        );

        final encoded = CoreEngine.encodeRecentSessions([sessionDisabled]);
        final decoded = CoreEngine.decodeRecentSessions(encoded).single;
        expect(decoded.edit.tagBarometricCreator, isFalse);

        // Legacy JSON missing tagBarometricCreator defaults to true
        final rawMap = jsonDecode(encoded) as Map<String, Object?>;
        final sessions = rawMap['sessions']! as List<Object?>;
        final sessionMap = sessions.first! as Map<String, Object?>;
        final editMap = sessionMap['edit']! as Map<String, Object?>;
        editMap.remove('tagBarometricCreator');
        final legacyDecoded =
            CoreEngine.decodeRecentSessions(jsonEncode(rawMap)).single;
        expect(legacyDecoded.edit.tagBarometricCreator, isTrue);
      },
    );
  });
}
