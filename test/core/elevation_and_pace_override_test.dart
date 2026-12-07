import 'package:flutter_test/flutter_test.dart';
import 'package:gpx_lab/core/core_engine.dart';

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
}
