import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gpx_lab/app/gpx_lab_app.dart';
import 'package:gpx_lab/core/core_engine.dart';
import 'package:gpx_lab/port/platform_io_port.dart';

import 'test_helpers.dart';

class _HealthFakePort
    with InMemoryRecentSessionsPortMixin
    implements PlatformIoPort {
  _HealthFakePort({
    this.availability = HealthPlatformAvailability.available,
    this.permissionStatus = HealthPermissionStatus.granted,
    this.workouts = const [],
    this.payloadsById = const {},
  });

  HealthPlatformAvailability availability;
  HealthPermissionStatus permissionStatus;
  List<HealthWorkoutSummary> workouts;
  Map<String, HealthWorkoutPayload> payloadsById;

  int checkAvailabilityCalls = 0;
  int requestPermissionsCalls = 0;
  int listWorkoutsCalls = 0;
  int readPayloadCalls = 0;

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
  Future<HealthPlatformAvailability> checkHealthAvailability() async {
    checkAvailabilityCalls++;
    return availability;
  }

  @override
  Future<HealthPermissionStatus> requestHealthPermissions() async {
    requestPermissionsCalls++;
    return permissionStatus;
  }

  @override
  Future<List<HealthWorkoutSummary>> listRecentHealthWorkouts({
    Duration lookback = const Duration(days: 30),
  }) async {
    listWorkoutsCalls++;
    return workouts;
  }

  @override
  Future<HealthWorkoutPayload> readHealthWorkoutPayload(
    HealthWorkoutSummary workout,
  ) async {
    readPayloadCalls++;
    return payloadsById[workout.id] ?? HealthWorkoutPayload(summary: workout);
  }
}

Future<void> _settleAsync(WidgetTester tester) async {
  await tester.pump();
  for (var i = 0; i < 10; i++) {
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 50)),
    );
    await tester.pump();
    if (find.byType(LinearProgressIndicator).evaluate().isEmpty &&
        find.byType(CircularProgressIndicator).evaluate().isEmpty) {
      break;
    }
  }
  await tester.pumpAndSettle();
}

void main() {
  group('Flutter App Shell Seam — On-Device Health Import', () {
    testWidgets(
      'Speed-Dial FAB offers Import from Health and explains clearly when Health Connect is unavailable',
      (tester) async {
        final fakePort = _HealthFakePort(
          availability: HealthPlatformAvailability.updateRequired,
        );

        await tester.pumpWidget(GpxLabApp(platformIoPort: fakePort));
        await tester.pumpAndSettle();

        await tapSpeedDialAction(tester, const Key('import-health-button'));
        await tester.pumpAndSettle();

        expect(find.byKey(const Key('health-import-sheet')), findsOneWidget);
        expect(find.textContaining('Health Connect'), findsWidgets);
        expect(fakePort.checkAvailabilityCalls, 1);
        expect(fakePort.requestPermissionsCalls, 0);
      },
    );

    testWidgets(
      'handles permission denial gracefully and reloads workouts when user retries and grants permission',
      (tester) async {
        final start = DateTime.utc(2026, 11, 25, 7, 30, 0);
        final workout = HealthWorkoutSummary(
          id: 'hc-run-retry',
          title: 'Huawei 5K Tempo',
          sportType: SportType.running,
          startTime: start,
          endTime: start.add(const Duration(minutes: 25)),
          distanceMeters: 5020.0,
          calories: 320,
          sourceAppName: 'Huawei Health',
          availableChannels: const {
            Channel.gps,
            Channel.heartRate,
            Channel.cadence,
            Channel.distance,
          },
        );

        final fakePort = _HealthFakePort(
          availability: HealthPlatformAvailability.available,
          permissionStatus: HealthPermissionStatus.denied,
          workouts: [workout],
        );

        await tester.pumpWidget(GpxLabApp(platformIoPort: fakePort));
        await tester.pumpAndSettle();

        await tapSpeedDialAction(tester, const Key('import-health-button'));
        await tester.pumpAndSettle();

        expect(find.byKey(const Key('health-import-sheet')), findsOneWidget);
        expect(find.textContaining('permission'), findsWidgets);
        expect(
          find.byKey(const Key('health-retry-permission-button')),
          findsOneWidget,
        );
        expect(fakePort.listWorkoutsCalls, 0);

        // User grants permission and taps Try Again.
        fakePort.permissionStatus = HealthPermissionStatus.granted;
        await tester.tap(
          find.byKey(const Key('health-retry-permission-button')),
        );
        await tester.pumpAndSettle();

        expect(fakePort.requestPermissionsCalls, 2);
        expect(fakePort.listWorkoutsCalls, 1);
        expect(
          find.byKey(const Key('health-workout-card-hc-run-retry')),
          findsOneWidget,
        );
        expect(find.text('Huawei 5K Tempo'), findsOneWidget);
        expect(find.text('Huawei Health'), findsOneWidget);
      },
    );

    testWidgets(
      'browses recent Health workouts, imports selected workout into Workbench, saves a Recent Session, and reopens it from Home',
      (tester) async {
        final start = DateTime.utc(2026, 11, 26, 6, 45, 0);
        final end = start.add(const Duration(minutes: 30));
        final workout = HealthWorkoutSummary(
          id: 'hc-huawei-10k',
          title: 'Huawei Watch Run',
          sportType: SportType.running,
          startTime: start,
          endTime: end,
          distanceMeters: 5250.0,
          calories: 340,
          sourceAppName: 'Huawei Health',
          availableChannels: const {
            Channel.gps,
            Channel.heartRate,
            Channel.cadence,
            Channel.distance,
          },
        );

        final payload = HealthWorkoutPayload(
          summary: workout,
          routePoints: [
            HealthRoutePoint(
              timestamp: start,
              latitude: 37.7749,
              longitude: -122.4194,
              elevationMeters: 10.0,
            ),
            HealthRoutePoint(
              timestamp: start.add(const Duration(minutes: 15)),
              latitude: 37.7849,
              longitude: -122.4194,
              elevationMeters: 25.0,
            ),
            HealthRoutePoint(
              timestamp: end,
              latitude: 37.7949,
              longitude: -122.4194,
              elevationMeters: 18.0,
            ),
          ],
          heartRateSamples: [
            HealthHeartRateSample(timestamp: start, bpm: 145),
            HealthHeartRateSample(
              timestamp: start.add(const Duration(minutes: 15)),
              bpm: 162,
            ),
            HealthHeartRateSample(timestamp: end, bpm: 170),
          ],
          cadenceSamples: [
            HealthCadenceSample(timestamp: start, rpm: 172),
            HealthCadenceSample(timestamp: end, rpm: 176),
          ],
          totalDistanceMeters: 5250.0,
          totalCalories: 340,
        );

        final fakePort = _HealthFakePort(
          availability: HealthPlatformAvailability.available,
          permissionStatus: HealthPermissionStatus.granted,
          workouts: [workout],
          payloadsById: {workout.id: payload},
        );

        await tester.pumpWidget(GpxLabApp(platformIoPort: fakePort));
        await tester.pumpAndSettle();

        // Open Speed-Dial FAB -> Import from Health.
        await tapSpeedDialAction(tester, const Key('import-health-button'));
        await tester.pumpAndSettle();

        // Picker displays workout metadata and Channel chips.
        expect(
          find.byKey(const Key('health-workout-card-hc-huawei-10k')),
          findsOneWidget,
        );
        expect(find.text('Huawei Watch Run'), findsOneWidget);
        expect(find.text('340 kcal'), findsOneWidget);
        expect(find.text('GPS'), findsOneWidget);
        expect(find.text('HR'), findsOneWidget);

        // Select the workout to import into Workbench.
        await tester.tap(
          find.byKey(const Key('health-workout-card-hc-huawei-10k')),
        );
        await _settleAsync(tester);

        expect(fakePort.readPayloadCalls, 1);
        // Workbench is now open with the imported Health Activity.
        expect(find.text('Huawei Watch Run'), findsWidgets);
        expect(find.text('5.25 km'), findsWidgets);

        // Recent Session was persisted to local storage.
        expect(fakePort.recentSessionsIndexJson, isNotNull);
        expect(fakePort.cachedSessionFiles, isNotEmpty);

        // Return Home and verify the Health import appears in Recent Activities.
        await tester.tap(find.byTooltip('Back to Start'));
        await tester.pumpAndSettle();

        expect(find.text('Recent Activities'), findsOneWidget);
        expect(find.text('Huawei Watch Run'), findsOneWidget);

        // Reopen the Recent Session from Home and verify it loads back into Workbench.
        await tester.tap(find.text('Huawei Watch Run'));
        await _settleAsync(tester);

        expect(find.text('5.25 km'), findsWidgets);
      },
    );
  });
}
