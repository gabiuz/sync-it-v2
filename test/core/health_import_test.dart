import 'package:flutter_test/flutter_test.dart';
import 'package:gpx_lab/core/core_engine.dart';

void main() {
  group('CoreEngine Health Import Seam', () {
    test(
      'assembles GPS workout with irregular HR/cadence, recorded distance, calories, and exports cleanly to FIT and TCX',
      () {
        final start = DateTime.utc(2026, 11, 20, 7, 0, 0);
        final end = start.add(const Duration(seconds: 60));

        final summary = HealthWorkoutSummary(
          id: 'hc-run-001',
          title: 'Morning Park Run',
          sportType: SportType.running,
          startTime: start,
          endTime: end,
          distanceMeters: 250.0,
          calories: 32,
          sourceAppName: 'Huawei Health',
          availableChannels: const {
            Channel.gps,
            Channel.elevation,
            Channel.distance,
            Channel.heartRate,
            Channel.cadence,
          },
        );

        final payload = HealthWorkoutPayload(
          summary: summary,
          routePoints: [
            HealthRoutePoint(
              timestamp: start,
              latitude: 37.7749,
              longitude: -122.4194,
              elevationMeters: 15.0,
            ),
            HealthRoutePoint(
              timestamp: start.add(const Duration(seconds: 20)),
              latitude: 37.7755,
              longitude: -122.4194,
              elevationMeters: 17.5,
            ),
            HealthRoutePoint(
              timestamp: start.add(const Duration(seconds: 40)),
              latitude: 37.7761,
              longitude: -122.4194,
              elevationMeters: 20.0,
            ),
            HealthRoutePoint(
              timestamp: end,
              latitude: 37.7767,
              longitude: -122.4194,
              elevationMeters: 22.0,
            ),
          ],
          // Irregular HR timestamps (not aligned 1:1 with route points)
          heartRateSamples: [
            HealthHeartRateSample(
              timestamp: start.add(const Duration(seconds: 2)),
              bpm: 140,
            ),
            HealthHeartRateSample(
              timestamp: start.add(const Duration(seconds: 22)),
              bpm: 150,
            ),
            HealthHeartRateSample(
              timestamp: start.add(const Duration(seconds: 55)),
              bpm: 160,
            ),
          ],
          // Irregular cadence timestamps
          cadenceSamples: [
            HealthCadenceSample(
              timestamp: start.add(const Duration(seconds: 5)),
              rpm: 170,
            ),
            HealthCadenceSample(
              timestamp: start.add(const Duration(seconds: 45)),
              rpm: 178,
            ),
          ],
          totalDistanceMeters: 250.0,
          totalCalories: 32,
        );

        final result = CoreEngine.assembleHealthWorkout(payload);

        expect(result.activity.title, 'Morning Park Run');
        expect(result.activity.sportType, SportType.running);
        expect(result.activity.deviceInfo, 'Huawei Health');
        expect(result.activity.calories, 32);
        expect(result.activity.trackpoints.length, 4);
        expect(
          result.activity.availableChannels,
          containsAll([
            Channel.gps,
            Channel.elevation,
            Channel.distance,
            Channel.heartRate,
            Channel.cadence,
          ]),
        );

        // Recorded watch distance (250.0 m) is preserved on cumulative distance
        // and summary rather than downgraded to raw GPS distance.
        expect(
          result.activity.trackpoints.first.cumulativeDistanceMeters,
          closeTo(0.0, 0.01),
        );
        expect(
          result.activity.trackpoints.last.cumulativeDistanceMeters,
          closeTo(250.0, 0.1),
        );
        expect(result.summary.gpsDistanceMeters, closeTo(250.0, 0.1));
        expect(result.summary.duration, const Duration(seconds: 60));
        expect(result.summary.calories, 32);
        expect(result.summary.avgHeartRateBpm, isNotNull);
        expect(result.activity.laps.length, 1);
        expect(result.activity.laps.first.distanceMeters, closeTo(250.0, 0.1));

        // Irregular HR and cadence were aligned onto route trackpoints.
        expect(result.activity.trackpoints.first.heartRateBpm, 140);
        expect(result.activity.trackpoints.last.heartRateBpm, 160);
        expect(result.activity.trackpoints.first.cadenceRpm, 170);

        // Round-trips cleanly through FIT and TCX export.
        final fitExport = CoreEngine.exportFit(
          result.activity,
          const ActivityEdit(),
        );
        final reparsedFit = CoreEngine.parseFit(fitExport.bytes);
        expect(reparsedFit.activity.sportType, SportType.running);
        expect(reparsedFit.summary.gpsDistanceMeters, closeTo(250.0, 1.0));
        expect(reparsedFit.activity.calories, 32);
        expect(reparsedFit.activity.trackpoints.length, 4);

        final tcxExport = CoreEngine.exportTcx(
          result.activity,
          const ActivityEdit(),
        );
        final reparsedTcx = CoreEngine.parseTcx(tcxExport.bytes);
        expect(reparsedTcx.activity.sportType, SportType.running);
        expect(reparsedTcx.summary.gpsDistanceMeters, closeTo(250.0, 1.0));
        expect(reparsedTcx.activity.calories, 32);
      },
    );

    test(
      'assembles indoor workout without GPS route using HR, step-interval cadence, and interval distances, and exports to FIT and TCX',
      () {
        final start = DateTime.utc(2026, 11, 21, 18, 0, 0);
        final end = start.add(const Duration(minutes: 2));

        final payload = HealthWorkoutPayload(
          summary: HealthWorkoutSummary(
            id: 'hk-treadmill-002',
            title: 'Indoor Treadmill',
            sportType: SportType.running,
            startTime: start,
            endTime: end,
            distanceMeters: 400.0,
            calories: 55,
            sourceAppName: 'Apple Health',
            availableChannels: const {
              Channel.distance,
              Channel.heartRate,
              Channel.cadence,
            },
          ),
          heartRateSamples: [
            HealthHeartRateSample(timestamp: start, bpm: 135),
            HealthHeartRateSample(
              timestamp: start.add(const Duration(seconds: 60)),
              bpm: 155,
            ),
            HealthHeartRateSample(timestamp: end, bpm: 162),
          ],
          stepIntervals: [
            HealthStepIntervalSample(
              startTime: start,
              endTime: start.add(const Duration(seconds: 60)),
              steps: 172,
            ),
            HealthStepIntervalSample(
              startTime: start.add(const Duration(seconds: 60)),
              endTime: end,
              steps: 176,
            ),
          ],
          distanceSamples: [
            HealthDistanceSample(
              startTime: start,
              endTime: start.add(const Duration(seconds: 60)),
              distanceMeters: 190.0,
            ),
            HealthDistanceSample(
              startTime: start.add(const Duration(seconds: 60)),
              endTime: end,
              distanceMeters: 210.0,
            ),
          ],
        );

        final result = CoreEngine.assembleHealthWorkout(payload);

        expect(result.activity.availableChannels, isNot(contains(Channel.gps)));
        expect(
          result.activity.availableChannels,
          containsAll([Channel.distance, Channel.heartRate, Channel.cadence]),
        );
        expect(result.summary.gpsDistanceMeters, closeTo(400.0, 0.1));
        expect(result.summary.duration, const Duration(minutes: 2));
        expect(result.activity.calories, 55);
        expect(
          result.activity.trackpoints.every(
            (pt) => pt.latitude == null && pt.longitude == null,
          ),
          isTrue,
        );
        expect(
          result.activity.trackpoints.any(
            (pt) => pt.cadenceRpm != null && pt.cadenceRpm! >= 170,
          ),
          isTrue,
        );

        // Exports cleanly to FIT and TCX even without GPS coordinates.
        final fitExport = CoreEngine.exportFit(
          result.activity,
          const ActivityEdit(),
        );
        final reparsedFit = CoreEngine.parseFit(fitExport.bytes);
        expect(reparsedFit.summary.gpsDistanceMeters, closeTo(400.0, 1.0));
        expect(reparsedFit.activity.availableChannels, isNot(contains(Channel.gps)));

        final tcxExport = CoreEngine.exportTcx(
          result.activity,
          const ActivityEdit(),
        );
        final reparsedTcx = CoreEngine.parseTcx(tcxExport.bytes);
        expect(reparsedTcx.summary.gpsDistanceMeters, closeTo(400.0, 1.0));
      },
    );

    test(
      'defensively normalizes out-of-order route points, duplicate timestamps, and zero HR samples',
      () {
        final start = DateTime.utc(2026, 11, 22, 6, 30, 0);
        final payload = HealthWorkoutPayload(
          summary: HealthWorkoutSummary(
            id: 'hc-noisy-003',
            sportType: SportType.cycling,
            startTime: start,
            endTime: start.add(const Duration(seconds: 30)),
          ),
          routePoints: [
            HealthRoutePoint(
              timestamp: start.add(const Duration(seconds: 20)),
              latitude: 37.7760,
              longitude: -122.4190,
            ),
            HealthRoutePoint(
              timestamp: start,
              latitude: 37.7750,
              longitude: -122.4190,
            ),
            HealthRoutePoint(
              timestamp: start.add(const Duration(seconds: 20)),
              latitude: 37.7761,
              longitude: -122.4191,
            ),
          ],
          heartRateSamples: [
            HealthHeartRateSample(timestamp: start, bpm: 0),
            HealthHeartRateSample(
              timestamp: start.add(const Duration(seconds: 10)),
              bpm: -5,
            ),
            HealthHeartRateSample(
              timestamp: start.add(const Duration(seconds: 20)),
              bpm: 142,
            ),
          ],
        );

        final result = CoreEngine.assembleHealthWorkout(payload);

        expect(result.activity.title, 'Cycling (Health)');
        expect(result.activity.trackpoints.length, 2);
        expect(result.activity.trackpoints.first.timestamp, start);
        expect(
          result.activity.trackpoints.last.timestamp,
          start.add(const Duration(seconds: 20)),
        );
        expect(result.activity.trackpoints.last.latitude, 37.7761);
        expect(result.activity.trackpoints.last.heartRateBpm, 142);

        final codes = result.diagnostics.map((d) => d.code).toSet();
        expect(
          codes,
          containsAll([
            DiagnosticCode.outOfOrderTrackpointsSorted,
            DiagnosticCode.duplicateTimestampsNormalized,
            DiagnosticCode.zeroHeartRateDropped,
          ]),
        );
      },
    );

    test('maps Health Connect and HealthKit sport identifiers to SportType', () {
      expect(HealthSportMapper.fromRaw('56'), SportType.running);
      expect(HealthSportMapper.fromRaw('57'), SportType.running);
      expect(HealthSportMapper.fromRaw('8'), SportType.cycling);
      expect(HealthSportMapper.fromRaw('37'), SportType.hiking);
      expect(HealthSportMapper.fromRaw('79'), SportType.walking);
      expect(HealthSportMapper.fromRaw('74'), SportType.swimming);
      expect(HealthSportMapper.fromRaw('HKWorkoutActivityTypeRunning'), SportType.running);
      expect(HealthSportMapper.fromRaw('HKWorkoutActivityTypeCycling'), SportType.cycling);
      expect(HealthSportMapper.fromRaw('unknown_sport'), SportType.other);
    });

    test('throws ActivityParseException for zero-duration workout with no samples', () {
      final ts = DateTime.utc(2026, 11, 22, 8, 0, 0);
      final payload = HealthWorkoutPayload(
        summary: HealthWorkoutSummary(
          id: 'empty-001',
          sportType: SportType.other,
          startTime: ts,
          endTime: ts,
        ),
      );

      expect(
        () => CoreEngine.assembleHealthWorkout(payload),
        throwsA(isA<ActivityParseException>()),
      );
    });
  });
}
