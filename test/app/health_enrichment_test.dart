import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gpx_lab/app/gpx_lab_app.dart';
import 'package:gpx_lab/core/core_engine.dart';
import 'package:gpx_lab/port/platform_io_port.dart';

import 'test_helpers.dart';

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
        <time>2026-11-20T06:00:20Z</time>
      </trkpt>
      <trkpt lat="14.663866" lon="120.984000">
        <ele>18.0</ele>
        <time>2026-11-20T06:00:30Z</time>
      </trkpt>
    </trkseg>
  </trk>
</gpx>''';

class _EnrichmentFakePort
    with InMemoryRecentSessionsPortMixin
    implements PlatformIoPort {
  _EnrichmentFakePort({
    required this.pickedFile,
    this.multiPickedFiles = const [],
    this.availability = HealthPlatformAvailability.available,
    this.biometricsPayload,
  });

  final PickedSourceFile pickedFile;
  final List<PickedSourceFile> multiPickedFiles;
  HealthPlatformAvailability availability;
  HealthPermissionStatus permissionStatus = HealthPermissionStatus.granted;
  HealthPermissionStatus biometricsPermissionStatus =
      HealthPermissionStatus.granted;
  HealthBiometricsPayload? biometricsPayload;

  int fullPermissionRequestCount = 0;
  int biometricsPermissionRequestCount = 0;
  DateTime? lastBiometricsStart;
  DateTime? lastBiometricsEnd;
  Duration? lastEdgeTolerance;
  Uint8List? savedBytes;
  String? savedFileName;

  @override
  Future<PickedSourceFile?> pickSourceFile() async => pickedFile;

  @override
  Future<List<PickedSourceFile>> pickMultipleSourceFiles() async =>
      multiPickedFiles;

  @override
  Future<bool> saveExportFile({
    required String suggestedFileName,
    required Uint8List bytes,
  }) async {
    savedFileName = suggestedFileName;
    savedBytes = bytes;
    return true;
  }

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
  Future<HealthPlatformAvailability> checkHealthAvailability() async =>
      availability;

  @override
  Future<HealthPermissionStatus> requestHealthPermissions() async {
    fullPermissionRequestCount++;
    return permissionStatus;
  }

  @override
  Future<HealthPermissionStatus> requestHealthBiometricsPermissions() async {
    biometricsPermissionRequestCount++;
    return biometricsPermissionStatus;
  }

  @override
  Future<HealthBiometricsPayload> readHealthBiometrics({
    required DateTime startTime,
    required DateTime endTime,
    Duration edgeTolerance = const Duration(seconds: 30),
  }) async {
    lastBiometricsStart = startTime;
    lastBiometricsEnd = endTime;
    lastEdgeTolerance = edgeTolerance;
    return biometricsPayload ??
        HealthBiometricsPayload(startTime: startTime, endTime: endTime);
  }
}

Future<void> _pumpIsolate(WidgetTester tester) async {
  await tester.pump();
  await tester.runAsync(
    () => Future<void>.delayed(const Duration(milliseconds: 350)),
  );
  await tester.pumpAndSettle();
}

Future<void> _scrollToAndTap(WidgetTester tester, Finder finder) async {
  await tester.scrollUntilVisible(
    finder,
    250,
    scrollable: find.byType(Scrollable).first,
  );
  await tester.pumpAndSettle();
  await tester.tap(finder);
  await _pumpIsolate(tester);
}

void main() {
  testWidgets(
    'bare Huawei GPX -> Pull Biometrics from Health -> Heart Rate chart, Calories, Recent Session, and FIT export populate with 7.15 km intact',
    (tester) async {
      final t0 = DateTime.utc(2026, 11, 20, 6, 0, 0);
      final fakePort = _EnrichmentFakePort(
        pickedFile: PickedSourceFile(
          fileName: 'huawei_outdoor_run.gpx',
          bytes: _utf8(_bareHuaweiGpx),
        ),
        biometricsPayload: HealthBiometricsPayload(
          startTime: t0,
          endTime: t0.add(const Duration(seconds: 30)),
          heartRateSamples: [
            HealthHeartRateSample(timestamp: t0, bpm: 142),
            HealthHeartRateSample(
              timestamp: t0.add(const Duration(seconds: 10)),
              bpm: 150,
            ),
            HealthHeartRateSample(
              timestamp: t0.add(const Duration(seconds: 20)),
              bpm: 158,
            ),
            HealthHeartRateSample(
              timestamp: t0.add(const Duration(seconds: 30)),
              bpm: 166,
            ),
          ],
          cadenceSamples: [
            HealthCadenceSample(timestamp: t0, rpm: 170),
            HealthCadenceSample(
              timestamp: t0.add(const Duration(seconds: 10)),
              rpm: 174,
            ),
            HealthCadenceSample(
              timestamp: t0.add(const Duration(seconds: 20)),
              rpm: 176,
            ),
            HealthCadenceSample(
              timestamp: t0.add(const Duration(seconds: 30)),
              rpm: 180,
            ),
          ],
          totalCalories: 485,
        ),
      );

      await tester.pumpWidget(GpxLabApp(platformIoPort: fakePort));
      await tester.pumpAndSettle();

      // Import bare Huawei GPX
      await tapSpeedDialAction(tester, const Key('import-source-button'));
      await _pumpIsolate(tester);

      // Overview initially shows missing HR & Pull Biometrics action
      await _scrollToAndTap(
        tester,
        find.byKey(const Key('overview-pull-health-biometrics-button')),
      );

      // Requested time window matches Activity start/end
      expect(fakePort.lastBiometricsStart, t0);
      expect(fakePort.lastBiometricsEnd, t0.add(const Duration(seconds: 30)));

      // Stats & Heart Rate chart update immediately
      await tester.scrollUntilVisible(
        find.text('485 kcal'),
        -250,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.pumpAndSettle();
      expect(find.text('485 kcal'), findsOneWidget);
      expect(find.text('154 bpm'), findsOneWidget);
      expect(find.text('166 bpm'), findsOneWidget);

      final hrChart = find.byKey(const Key('chart-heart-rate'));
      await tester.scrollUntilVisible(
        hrChart,
        250,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.pumpAndSettle();
      expect(hrChart, findsOneWidget);

      // Lap breakdown table updates with enriched avg/max HR
      final lapTable = find.byKey(const Key('lap-breakdown-table'));
      await tester.scrollUntilVisible(
        lapTable,
        250,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.pumpAndSettle();
      expect(lapTable, findsOneWidget);
      expect(
        find.descendant(of: lapTable, matching: find.text('154 bpm')),
        findsOneWidget,
      );

      // Export to FIT and verify GPS, 7.15 km distance, HR, cadence, calories
      await tester.tap(find.text('Export'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Save FIT'));
      await _pumpIsolate(tester);

      expect(fakePort.savedBytes, isNotNull);
      final reparsed = CoreEngine.parseFit(fakePort.savedBytes!);
      expect(reparsed.activity.calories, 485);
      expect(reparsed.summary.gpsDistanceMeters, closeTo(7150.0, 1.0));
      expect(reparsed.summary.avgHeartRateBpm, 154);
      expect(reparsed.activity.availableChannels, containsAll([
        Channel.gps,
        Channel.heartRate,
        Channel.cadence,
        Channel.distance,
      ]));

      // Close Workbench and reopen Recent Session -> enriched biometrics persist
      await tester.tap(find.byTooltip('Back to Start'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Outdoor run'));
      await _pumpIsolate(tester);

      expect(find.text('485 kcal'), findsOneWidget);
      expect(find.text('154 bpm'), findsOneWidget);
      // Already has HR, Cadence, Calories -> Pull Biometrics button is hidden
      expect(
        find.byKey(const Key('overview-pull-health-biometrics-button')),
        findsNothing,
      );
    },
  );

  testWidgets(
    'pulling biometrics from Edit "Not in this Source File" updates Channel Controls without clobbering user edits',
    (tester) async {
      final t0 = DateTime.utc(2026, 11, 20, 6, 0, 0);
      final fakePort = _EnrichmentFakePort(
        pickedFile: PickedSourceFile(
          fileName: 'huawei_outdoor_run.gpx',
          bytes: _utf8(_bareHuaweiGpx),
        ),
        biometricsPayload: HealthBiometricsPayload(
          startTime: t0,
          endTime: t0.add(const Duration(seconds: 30)),
          heartRateSamples: [
            HealthHeartRateSample(timestamp: t0, bpm: 148),
            HealthHeartRateSample(
              timestamp: t0.add(const Duration(seconds: 10)),
              bpm: 154,
            ),
            HealthHeartRateSample(
              timestamp: t0.add(const Duration(seconds: 20)),
              bpm: 160,
            ),
            HealthHeartRateSample(
              timestamp: t0.add(const Duration(seconds: 30)),
              bpm: 162,
            ),
          ],
          cadenceSamples: [
            HealthCadenceSample(timestamp: t0, rpm: 172),
            HealthCadenceSample(
              timestamp: t0.add(const Duration(seconds: 30)),
              rpm: 178,
            ),
          ],
          totalCalories: 485,
        ),
      );

      await tester.pumpWidget(GpxLabApp(platformIoPort: fakePort));
      await tester.pumpAndSettle();

      await tapSpeedDialAction(tester, const Key('import-source-button'));
      await _pumpIsolate(tester);

      // Switch to Edit & Channels tab and enter custom user edits
      await tester.tap(find.text('Edit & Channels'));
      await tester.pumpAndSettle();

      await tester.enterText(
        find.byKey(const Key('edit-title-field')),
        'My Edited Run',
      );
      await tester.scrollUntilVisible(
        find.byKey(const Key('edit-calories-field')),
        200,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byKey(const Key('edit-calories-field')),
        '600',
      );
      await tester.pumpAndSettle();

      // Expand "Not in this Source File" and tap Pull Biometrics from Health
      final absentSection = find.byKey(const Key('absent-channels-section'));
      await tester.scrollUntilVisible(
        absentSection,
        250,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.ensureVisible(absentSection);
      await tester.pumpAndSettle();
      await tester.tap(absentSection);
      await tester.pumpAndSettle();

      final pullButton = find.byKey(
        const Key('absent-channels-pull-health-biometrics-button'),
      );
      await tester.scrollUntilVisible(
        pullButton,
        200,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.ensureVisible(pullButton);
      await tester.pumpAndSettle();
      await tester.tap(pullButton);
      await _pumpIsolate(tester);

      // Heart Rate toggle is now enabled (present in Activity)
      final hrToggle = tester.widget<SwitchListTile>(
        find.byKey(const Key('channel-toggle-heartRate')),
      );
      expect(hrToggle.onChanged, isNotNull);
      expect(hrToggle.value, isTrue);

      // User edits (Title and Calories) were NOT clobbered
      await tester.scrollUntilVisible(
        find.byKey(const Key('edit-title-field')),
        -250,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.pumpAndSettle();
      final titleField = tester.widget<TextField>(
        find.byKey(const Key('edit-title-field')),
      );
      expect(titleField.controller?.text, 'My Edited Run');

      await tester.scrollUntilVisible(
        find.byKey(const Key('edit-calories-field')),
        250,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.pumpAndSettle();
      final caloriesField = tester.widget<TextField>(
        find.byKey(const Key('edit-calories-field')),
      );
      expect(caloriesField.controller?.text, '600');
    },
  );

  testWidgets(
    'surfaces clear non-destructive messages when Health is unavailable, permission is denied, or no overlapping samples exist',
    (tester) async {
      final fakePort = _EnrichmentFakePort(
        pickedFile: PickedSourceFile(
          fileName: 'huawei_outdoor_run.gpx',
          bytes: _utf8(_bareHuaweiGpx),
        ),
        availability: HealthPlatformAvailability.unavailable,
      );

      await tester.pumpWidget(GpxLabApp(platformIoPort: fakePort));
      await tester.pumpAndSettle();

      await tapSpeedDialAction(tester, const Key('import-source-button'));
      await _pumpIsolate(tester);

      // 1. Unavailable
      await _scrollToAndTap(
        tester,
        find.byKey(const Key('overview-pull-health-biometrics-button')),
      );
      expect(
        find.textContaining('not available on this device'),
        findsOneWidget,
      );

      // 2. Permission denied
      fakePort.availability = HealthPlatformAvailability.available;
      fakePort.biometricsPermissionStatus = HealthPermissionStatus.denied;
      await tester.tap(
        find.byKey(const Key('overview-pull-health-biometrics-button')),
      );
      await _pumpIsolate(tester);
      expect(
        find.textContaining('permission was denied'),
        findsOneWidget,
      );

      // 3. No overlapping samples
      fakePort.biometricsPermissionStatus = HealthPermissionStatus.granted;
      fakePort.biometricsPayload = HealthBiometricsPayload(
        startTime: DateTime.utc(2026, 11, 20, 6, 0, 0),
        endTime: DateTime.utc(2026, 11, 20, 6, 0, 30),
      );
      await tester.tap(
        find.byKey(const Key('overview-pull-health-biometrics-button')),
      );
      await _pumpIsolate(tester);
      expect(
        find.textContaining('No matching Health biometrics found'),
        findsOneWidget,
      );
      // Loaded Activity remains untouched (no calories added)
      expect(find.text('485 kcal'), findsNothing);
    },
  );

  testWidgets(
    'hides Pull Biometrics from Health when Activity already has Heart Rate, Cadence, and Calories',
    (tester) async {
      const completeTcx = '''<?xml version="1.0" encoding="UTF-8"?>
<TrainingCenterDatabase
  creator="Health"
  xmlns="http://www.garmin.com/xmlschemas/TrainingCenterDatabase/v2">
  <Activities>
    <Activity Sport="Running">
      <Id>2026-11-20T06:00:00Z</Id>
      <Lap StartTime="2026-11-20T06:00:00Z">
        <TotalTimeSeconds>20.0</TotalTimeSeconds>
        <DistanceMeters>100.0</DistanceMeters>
        <Calories>420</Calories>
        <Track>
          <Trackpoint>
            <Time>2026-11-20T06:00:00Z</Time>
            <Position>
              <LatitudeDegrees>14.600000</LatitudeDegrees>
              <LongitudeDegrees>120.984000</LongitudeDegrees>
            </Position>
            <AltitudeMeters>12.0</AltitudeMeters>
            <DistanceMeters>0.0</DistanceMeters>
            <HeartRateBpm><Value>145</Value></HeartRateBpm>
            <Cadence>88</Cadence>
          </Trackpoint>
          <Trackpoint>
            <Time>2026-11-20T06:00:20Z</Time>
            <Position>
              <LatitudeDegrees>14.601000</LatitudeDegrees>
              <LongitudeDegrees>120.984000</LongitudeDegrees>
            </Position>
            <AltitudeMeters>14.0</AltitudeMeters>
            <DistanceMeters>100.0</DistanceMeters>
            <HeartRateBpm><Value>155</Value></HeartRateBpm>
            <Cadence>90</Cadence>
          </Trackpoint>
        </Track>
      </Lap>
    </Activity>
  </Activities>
</TrainingCenterDatabase>''';

      final fakePort = _EnrichmentFakePort(
        pickedFile: PickedSourceFile(
          fileName: 'complete_run.tcx',
          bytes: _utf8(completeTcx),
        ),
      );

      await tester.pumpWidget(GpxLabApp(platformIoPort: fakePort));
      await tester.pumpAndSettle();

      await tapSpeedDialAction(tester, const Key('import-source-button'));
      await _pumpIsolate(tester);

      expect(
        find.byKey(const Key('overview-health-enrichment-card')),
        findsNothing,
      );
      expect(
        find.byKey(const Key('overview-pull-health-biometrics-button')),
        findsNothing,
      );
    },
  );

  testWidgets(
    'preserves >32-byte title, unedited GPX description, and original filename on Recent Session reopen, and requests only biometrics permissions',
    (tester) async {
      const longTitle =
          'Sunday Morning Riverfront Tempo Progression Run 10K';
      const originalDesc =
          'Negative split along the boardwalk with strong headwind.';
      const gpxWithLongMetadata = '''<?xml version="1.0" encoding="UTF-8"?>
<gpx version="1.1" creator="Health"
  xmlns="http://www.topografix.com/GPX/1/1"
  xmlns:hw="http://www.huawei.com/gpx/extensions">
  <metadata>
    <name>$longTitle</name>
    <desc>$originalDesc</desc>
  </metadata>
  <trk>
    <name>$longTitle</name>
    <desc>$originalDesc</desc>
    <type>Outdoor run</type>
    <extensions>
      <hw:totalDistance>7150.0</hw:totalDistance>
    </extensions>
    <trkseg>
      <trkpt lat="14.600000" lon="120.984000">
        <ele>12.0</ele>
        <time>2026-11-20T06:00:00Z</time>
      </trkpt>
      <trkpt lat="14.663866" lon="120.984000">
        <ele>18.0</ele>
        <time>2026-11-20T06:00:30Z</time>
      </trkpt>
    </trkseg>
  </trk>
</gpx>''';

      final t0 = DateTime.utc(2026, 11, 20, 6, 0, 0);
      final fakePort = _EnrichmentFakePort(
        pickedFile: PickedSourceFile(
          fileName: 'riverfront_run.gpx',
          bytes: _utf8(gpxWithLongMetadata),
        ),
        biometricsPayload: HealthBiometricsPayload(
          startTime: t0,
          endTime: t0.add(const Duration(seconds: 30)),
          heartRateSamples: [
            HealthHeartRateSample(timestamp: t0, bpm: 150),
            HealthHeartRateSample(
              timestamp: t0.add(const Duration(seconds: 30)),
              bpm: 162,
            ),
          ],
          totalCalories: 490,
        ),
      );
      // Full workout/route permission denied, biometrics-only permission granted
      fakePort.permissionStatus = HealthPermissionStatus.denied;
      fakePort.biometricsPermissionStatus = HealthPermissionStatus.granted;

      await tester.pumpWidget(GpxLabApp(platformIoPort: fakePort));
      await tester.pumpAndSettle();

      await tapSpeedDialAction(tester, const Key('import-source-button'));
      await _pumpIsolate(tester);

      await _scrollToAndTap(
        tester,
        find.byKey(const Key('overview-pull-health-biometrics-button')),
      );

      expect(fakePort.biometricsPermissionRequestCount, 1);
      expect(fakePort.fullPermissionRequestCount, 0);

      // Close and reopen Recent Session -> full title, description, filename & HR survive
      await tester.tap(find.byTooltip('Back to Start'));
      await tester.pumpAndSettle();
      await tester.tap(find.text(longTitle));
      await _pumpIsolate(tester);

      expect(find.text(longTitle), findsWidgets);
      expect(find.textContaining('riverfront_run.gpx'), findsOneWidget);
      expect(find.text('490 kcal'), findsOneWidget);

      await tester.tap(find.text('Edit & Channels'));
      await tester.pumpAndSettle();
      final titleField = tester.widget<TextField>(
        find.byKey(const Key('edit-title-field')),
      );
      final descField = tester.widget<TextField>(
        find.byKey(const Key('edit-description-field')),
      );
      expect(titleField.controller?.text, longTitle);
      expect(descField.controller?.text, originalDesc);
    },
  );

  testWidgets(
    'does not surface Pull Biometrics from Health on Blended multi-file sessions',
    (tester) async {
      final fakePort = _EnrichmentFakePort(
        pickedFile: PickedSourceFile(
          fileName: 'route.gpx',
          bytes: _utf8(_bareHuaweiGpx),
        ),
        multiPickedFiles: [
          PickedSourceFile(
            fileName: 'route_a.gpx',
            bytes: _utf8(_bareHuaweiGpx),
          ),
          PickedSourceFile(
            fileName: 'route_b.gpx',
            bytes: _utf8(_bareHuaweiGpx),
          ),
        ],
      );

      await tester.pumpWidget(GpxLabApp(platformIoPort: fakePort));
      await tester.pumpAndSettle();

      await tapSpeedDialAction(tester, const Key('blend-channels-button'));
      for (var i = 0; i < 40; i++) {
        await tester.pump();
        if (find.text('Overview').evaluate().isNotEmpty) break;
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 50)),
        );
      }
      await tester.pumpAndSettle();

      expect(find.text('Overview'), findsOneWidget);
      expect(
        find.byKey(const Key('overview-health-enrichment-card')),
        findsNothing,
      );
      expect(
        find.byKey(const Key('overview-pull-health-biometrics-button')),
        findsNothing,
      );
    },
  );

  testWidgets(
    'blocks Pull Biometrics from Health when Activity timestamps span more than 7 days',
    (tester) async {
      const glitchedSpanGpx = '''<?xml version="1.0" encoding="UTF-8"?>
<gpx version="1.1" creator="GlitchedWatch"
  xmlns="http://www.topografix.com/GPX/1/1">
  <trk>
    <name>Epoch Glitch Run</name>
    <type>running</type>
    <trkseg>
      <trkpt lat="14.600000" lon="120.984000">
        <ele>10.0</ele>
        <time>2020-01-01T00:00:00Z</time>
      </trkpt>
      <trkpt lat="14.605000" lon="120.984000">
        <ele>15.0</ele>
        <time>2026-11-20T06:00:00Z</time>
      </trkpt>
    </trkseg>
  </trk>
</gpx>''';

      final fakePort = _EnrichmentFakePort(
        pickedFile: PickedSourceFile(
          fileName: 'glitched.gpx',
          bytes: _utf8(glitchedSpanGpx),
        ),
        availability: HealthPlatformAvailability.available,
      );

      await tester.pumpWidget(GpxLabApp(platformIoPort: fakePort));
      await tester.pumpAndSettle();

      await tapSpeedDialAction(tester, const Key('import-source-button'));
      await _pumpIsolate(tester);

      final pullButton =
          find.byKey(const Key('overview-pull-health-biometrics-button'));
      await tester.scrollUntilVisible(
        pullButton,
        300,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.pumpAndSettle();
      await tester.tap(pullButton);
      await tester.pumpAndSettle();

      expect(fakePort.lastBiometricsStart, isNull);
      expect(fakePort.lastBiometricsEnd, isNull);
      expect(
        find.textContaining('span more than 7 days'),
        findsOneWidget,
      );
    },
  );
}
