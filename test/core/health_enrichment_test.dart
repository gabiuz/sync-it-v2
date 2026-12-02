import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:gpx_lab/core/core_engine.dart';

Uint8List _utf8(String value) => Uint8List.fromList(utf8.encode(value));

const String _bareHuaweiGpx = '''<?xml version="1.0" encoding="UTF-8"?>
<gpx version="1.1" creator="Health"
  xmlns="http://www.topografix.com/GPX/1/1"
  xmlns:hw="http://www.huawei.com/gpx/extensions">
  <metadata>
    <name>Outdoor run</name>
    <time/>
  </metadata>
  <trk>
    <name>Outdoor run</name>
    <type>Outdoor run</type>
    <extensions>
      <hw:totalDistance>7150.0</hw:totalDistance>
    </extensions>
    <trkseg>
      <trkpt lat="14.600000" lon="120.984000">
        <ele>12.0</ele>
        <time>2026-11-20T06:00:00Z</time>
      </trkpt>
      <trkpt lat="14.621289" lon="120.984000">
        <ele>16.0</ele>
        <time>2026-11-20T06:00:10Z</time>
      </trkpt>
      <trkpt lat="14.642577" lon="120.984000">
        <ele>14.0</ele>
        <time>2026-11-20T06:00:40Z</time>
      </trkpt>
      <trkpt lat="14.663866" lon="120.984000">
        <ele>18.0</ele>
        <time>2026-11-20T06:01:00Z</time>
      </trkpt>
    </trkseg>
  </trk>
</gpx>''';

void main() {
  group('CoreEngine Health Biometrics Enrichment Seam', () {
    test(
      'blends Health HR, cadence, and calories onto bare Huawei GPX with jitter tolerance, coverage gap, and 7.15 km distance intact',
      () {
        final parsed = CoreEngine.parseGpx(
          _utf8(_bareHuaweiGpx),
          fileName: 'huawei_outdoor_run.gpx',
        );
        expect(parsed.activity.availableChannels, isNot(contains(Channel.heartRate)));
        expect(parsed.activity.availableChannels, isNot(contains(Channel.cadence)));
        expect(parsed.activity.calories, isNull);

        final t0 = DateTime.utc(2026, 11, 20, 6, 0, 0);
        final payload = HealthBiometricsPayload(
          startTime: t0,
          endTime: t0.add(const Duration(seconds: 60)),
          heartRateSamples: [
            // 2s before start (within ±5s Channel Blending tolerance & edge tolerance)
            HealthHeartRateSample(
              timestamp: t0.subtract(const Duration(seconds: 2)),
              bpm: 140,
            ),
            // 2s after t=10s (jitter within tolerance)
            HealthHeartRateSample(
              timestamp: t0.add(const Duration(seconds: 12)),
              bpm: 152,
            ),
            // Zero BPM sample should be dropped
            HealthHeartRateSample(
              timestamp: t0.add(const Duration(seconds: 40)),
              bpm: 0,
            ),
            // Intentional coverage gap at t=40s (no valid HR within ±5s)
            // 3s after end (within tolerance)
            HealthHeartRateSample(
              timestamp: t0.add(const Duration(seconds: 63)),
              bpm: 164,
            ),
          ],
          cadenceSamples: [
            HealthCadenceSample(
              timestamp: t0.add(const Duration(seconds: 1)),
              rpm: 170,
            ),
            HealthCadenceSample(
              timestamp: t0.add(const Duration(seconds: 10)),
              rpm: 174,
            ),
            HealthCadenceSample(
              timestamp: t0.add(const Duration(seconds: 40)),
              rpm: 176,
            ),
            HealthCadenceSample(
              timestamp: t0.add(const Duration(seconds: 59)),
              rpm: 180,
            ),
          ],
          totalCalories: 485,
        );

        final result = CoreEngine.enrichWithHealthBiometrics(
          parsed.activity,
          payload,
          baseDiagnostics: parsed.diagnostics,
        );

        expect(result.hasChanges, isTrue);
        expect(
          result.addedChannels,
          equals({Channel.heartRate, Channel.cadence}),
        );
        expect(result.addedCalories, isTrue);

        final activity = result.parseResult.activity;
        expect(activity.availableChannels, containsAll([
          Channel.gps,
          Channel.elevation,
          Channel.distance,
          Channel.heartRate,
          Channel.cadence,
        ]));
        expect(activity.calories, 485);
        expect(activity.deviceInfo, 'Health');
        expect(activity.sportType, SportType.running);

        final pts = activity.trackpoints;
        expect(pts, hasLength(4));
        // Preserves GPS, elevation, and recorded 7.15 km distance
        expect(pts[0].latitude, closeTo(14.600000, 1e-6));
        expect(pts[0].elevationMeters, closeTo(12.0, 0.01));
        expect(pts[3].cumulativeDistanceMeters, closeTo(7150.0, 0.01));

        // HR blended with jitter tolerance and coverage gap at index 2 (t=40s)
        expect(pts[0].heartRateBpm, 140);
        expect(pts[1].heartRateBpm, 152);
        expect(pts[2].heartRateBpm, isNull);
        expect(pts[3].heartRateBpm, 164);

        // Cadence blended
        expect(pts[0].cadenceRpm, 170);
        expect(pts[1].cadenceRpm, 174);
        expect(pts[2].cadenceRpm, 176);
        expect(pts[3].cadenceRpm, 180);

        // Summary & Lap updated
        expect(result.parseResult.summary.avgHeartRateBpm, 152);
        expect(result.parseResult.summary.maxHeartRateBpm, 164);
        expect(result.parseResult.summary.calories, 485);
        expect(activity.laps.single.distanceMeters, closeTo(7150.0, 0.01));
        expect(activity.laps.single.avgHeartRateBpm, 152);
        expect(activity.laps.single.maxHeartRateBpm, 164);
        expect(activity.laps.single.avgCadenceRpm, 175);
        expect(activity.laps.single.maxCadenceRpm, 180);

        // FIT & TCX export preserve GPS, 7.15 km distance, HR, cadence, calories
        final fitExport = CoreEngine.exportFit(activity, const ActivityEdit());
        final fitReparsed = CoreEngine.parseFit(fitExport.bytes);
        expect(fitReparsed.activity.calories, 485);
        expect(fitReparsed.summary.gpsDistanceMeters, closeTo(7150.0, 1.0));
        expect(fitReparsed.summary.avgHeartRateBpm, 152);
        expect(fitReparsed.activity.availableChannels, containsAll([
          Channel.gps,
          Channel.heartRate,
          Channel.cadence,
          Channel.distance,
        ]));

        final tcxExport = CoreEngine.exportTcx(activity, const ActivityEdit());
        final tcxReparsed = CoreEngine.parseTcx(tcxExport.bytes);
        expect(tcxReparsed.activity.calories, 485);
        expect(tcxReparsed.summary.gpsDistanceMeters, closeTo(7150.0, 1.0));
        expect(tcxReparsed.summary.avgHeartRateBpm, 152);
      },
    );

    test(
      'enriches bare Huawei TCX using step-interval cadence fallback while preserving 7.15 km recorded distance',
      () {
        const bareHuaweiTcx = '''<?xml version="1.0" encoding="UTF-8"?>
<TrainingCenterDatabase
  creator="Health"
  xmlns="http://www.garmin.com/xmlschemas/TrainingCenterDatabase/v2">
  <Activities>
    <Activity Sport="Outdoor run">
      <Id>2026-11-20T06:00:00Z</Id>
      <Lap StartTime="2026-11-20T06:00:00Z">
        <TotalTimeSeconds>60.0</TotalTimeSeconds>
        <DistanceMeters>7150.0</DistanceMeters>
        <Track>
          <Trackpoint>
            <Time>2026-11-20T06:00:00Z</Time>
            <Position>
              <LatitudeDegrees>14.600000</LatitudeDegrees>
              <LongitudeDegrees>120.984000</LongitudeDegrees>
            </Position>
            <AltitudeMeters>12.0</AltitudeMeters>
          </Trackpoint>
          <Trackpoint>
            <Time>2026-11-20T06:00:30Z</Time>
            <Position>
              <LatitudeDegrees>14.631933</LatitudeDegrees>
              <LongitudeDegrees>120.984000</LongitudeDegrees>
            </Position>
            <AltitudeMeters>15.0</AltitudeMeters>
          </Trackpoint>
          <Trackpoint>
            <Time>2026-11-20T06:01:00Z</Time>
            <Position>
              <LatitudeDegrees>14.663866</LatitudeDegrees>
              <LongitudeDegrees>120.984000</LongitudeDegrees>
            </Position>
            <AltitudeMeters>18.0</AltitudeMeters>
          </Trackpoint>
        </Track>
      </Lap>
      <Notes>Outdoor run</Notes>
    </Activity>
  </Activities>
</TrainingCenterDatabase>''';

        final parsed = CoreEngine.parseTcx(
          _utf8(bareHuaweiTcx),
          fileName: 'huawei_outdoor_run.tcx',
        );
        final t0 = DateTime.utc(2026, 11, 20, 6, 0, 0);

        final result = CoreEngine.enrichWithHealthBiometrics(
          parsed.activity,
          HealthBiometricsPayload(
            startTime: t0,
            endTime: t0.add(const Duration(seconds: 60)),
            heartRateSamples: [
              HealthHeartRateSample(timestamp: t0, bpm: 145),
              HealthHeartRateSample(
                timestamp: t0.add(const Duration(seconds: 30)),
                bpm: 155,
              ),
              HealthHeartRateSample(
                timestamp: t0.add(const Duration(seconds: 60)),
                bpm: 165,
              ),
            ],
            // Step intervals centered at t=30s (85 steps in 30s -> 170 spm)
            stepIntervals: [
              HealthStepIntervalSample(
                startTime: t0.add(const Duration(seconds: 15)),
                endTime: t0.add(const Duration(seconds: 45)),
                steps: 85,
              ),
            ],
            totalCalories: 510,
          ),
        );

        expect(result.hasChanges, isTrue);
        expect(
          result.addedChannels,
          equals({Channel.heartRate, Channel.cadence}),
        );
        expect(result.addedCalories, isTrue);
        expect(
          result.parseResult.activity.trackpoints[1].cadenceRpm,
          170,
        );
        expect(
          result.parseResult.summary.gpsDistanceMeters,
          closeTo(7150.0, 0.01),
        );
        expect(result.parseResult.activity.calories, 510);
      },
    );

    test(
      'does not clobber already-present Heart Rate or Calories when filling only missing Cadence',
      () {
        final t0 = DateTime.utc(2026, 11, 20, 6, 0, 0);
        final base = Activity(
          title: 'Run With HR',
          description: 'Original notes',
          sportType: SportType.running,
          trackpoints: [
            Trackpoint(
              timestamp: t0,
              latitude: 14.6,
              longitude: 120.984,
              cumulativeDistanceMeters: 0,
              heartRateBpm: 142,
            ),
            Trackpoint(
              timestamp: t0.add(const Duration(seconds: 10)),
              latitude: 14.601,
              longitude: 120.984,
              cumulativeDistanceMeters: 100,
              heartRateBpm: 148,
            ),
          ],
          laps: [
            Lap(
              startTime: t0,
              endTime: t0.add(const Duration(seconds: 10)),
              distanceMeters: 100,
              avgHeartRateBpm: 145,
              maxHeartRateBpm: 148,
              calories: 320,
            ),
          ],
          availableChannels: const {
            Channel.gps,
            Channel.distance,
            Channel.heartRate,
          },
          calories: 320,
          deviceInfo: 'Huawei Watch',
        );

        final result = CoreEngine.enrichWithHealthBiometrics(
          base,
          HealthBiometricsPayload(
            startTime: t0,
            endTime: t0.add(const Duration(seconds: 10)),
            heartRateSamples: [
              HealthHeartRateSample(timestamp: t0, bpm: 199),
              HealthHeartRateSample(
                timestamp: t0.add(const Duration(seconds: 10)),
                bpm: 199,
              ),
            ],
            cadenceSamples: [
              HealthCadenceSample(timestamp: t0, rpm: 172),
              HealthCadenceSample(
                timestamp: t0.add(const Duration(seconds: 10)),
                rpm: 176,
              ),
            ],
            totalCalories: 999,
          ),
        );

        expect(result.hasChanges, isTrue);
        expect(result.addedChannels, equals({Channel.cadence}));
        expect(result.addedCalories, isFalse);
        expect(result.parseResult.activity.calories, 320);
        expect(result.parseResult.activity.trackpoints[0].heartRateBpm, 142);
        expect(result.parseResult.activity.trackpoints[1].heartRateBpm, 148);
        expect(result.parseResult.activity.trackpoints[0].cadenceRpm, 172);
        expect(result.parseResult.activity.trackpoints[1].cadenceRpm, 176);
      },
    );

    test(
      'returns hasChanges false and leaves Activity untouched when no overlapping Health samples match',
      () {
        final parsed = CoreEngine.parseGpx(
          _utf8(_bareHuaweiGpx),
          fileName: 'huawei_outdoor_run.gpx',
        );
        final otherDay = DateTime.utc(2026, 11, 21, 6, 0, 0);

        final result = CoreEngine.enrichWithHealthBiometrics(
          parsed.activity,
          HealthBiometricsPayload(
            startTime: otherDay,
            endTime: otherDay.add(const Duration(minutes: 10)),
            heartRateSamples: [
              HealthHeartRateSample(timestamp: otherDay, bpm: 150),
            ],
          ),
        );

        expect(result.hasChanges, isFalse);
        expect(result.addedChannels, isEmpty);
        expect(result.addedCalories, isFalse);
        expect(result.parseResult.activity, same(parsed.activity));
      },
    );
  });
}
