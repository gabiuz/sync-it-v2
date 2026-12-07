import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gpx_lab/app/gpx_lab_app.dart';
import 'package:gpx_lab/app/start_screen.dart';
import 'package:gpx_lab/app/workbench_screen.dart';
import 'package:gpx_lab/core/core_engine.dart';
import 'package:gpx_lab/port/auth_port.dart';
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

const String _runGpx = '''<?xml version="1.0" encoding="UTF-8"?>
<gpx version="1.1" creator="Garmin Watch"
  xmlns="http://www.topografix.com/GPX/1/1">
  <trk>
    <name>Private Run</name>
    <type>running</type>
    <trkseg>
      <trkpt lat="14.600000" lon="120.984000">
        <ele>10.0</ele>
        <time>2026-11-19T06:00:00Z</time>
      </trkpt>
      <trkpt lat="14.609000" lon="120.984000">
        <ele>25.0</ele>
        <time>2026-11-19T06:05:00Z</time>
      </trkpt>
    </trkseg>
  </trk>
</gpx>''';

class _HardeningFakePort
    with InMemoryRecentSessionsPortMixin
    implements PlatformIoPort {
  _HardeningFakePort({
    this.nextPickedFile,
    this.healthAvailability = HealthPlatformAvailability.unavailable,
    this.healthPermission = HealthPermissionStatus.granted,
    this.biometricsPermission = HealthPermissionStatus.granted,
    this.healthWorkouts = const [],
    this.biometricsPayload,
  });

  PickedSourceFile? nextPickedFile;
  HealthPlatformAvailability healthAvailability;
  HealthPermissionStatus healthPermission;
  HealthPermissionStatus biometricsPermission;
  List<HealthWorkoutSummary> healthWorkouts;
  HealthBiometricsPayload? biometricsPayload;

  Completer<Uint8List?>? readSourceFileCompleter;
  Completer<void>? readSourceFileStarted;

  bool stallReadAppPreferences = false;
  bool stallConsumeInitialIncomingSources = false;
  bool stallPickSourceFile = false;
  bool stallReadHealthWorkoutPayload = false;

  Completer<void>? pauseEnrichedWriteCompleter;
  Completer<void>? enrichedWriteStarted;

  Object? deleteSessionFilesError;
  Object? clearAllFilesError;

  @override
  Future<String?> readAppPreferences() async {
    if (stallReadAppPreferences) {
      return Completer<String?>().future;
    }
    return super.readAppPreferences();
  }

  @override
  Future<IncomingSourceBatch?> consumeInitialIncomingSources() async {
    if (stallConsumeInitialIncomingSources) {
      return Completer<IncomingSourceBatch?>().future;
    }
    return null;
  }

  @override
  Stream<IncomingSourceBatch> get incomingSourceBatches => const Stream.empty();

  @override
  Future<Uint8List?> readRecentSessionSourceFile({
    required String sessionId,
    required String storedFileName,
    String? accountId,
  }) async {
    final completer = readSourceFileCompleter;
    if (completer != null) {
      readSourceFileCompleter = null;
      final started = readSourceFileStarted;
      if (started != null && !started.isCompleted) {
        started.complete();
      }
      return completer.future;
    }
    return super.readRecentSessionSourceFile(
      sessionId: sessionId,
      storedFileName: storedFileName,
      accountId: accountId,
    );
  }

  @override
  Future<void> writeRecentSessionSourceFile({
    required String sessionId,
    required String storedFileName,
    required Uint8List bytes,
    String? accountId,
  }) async {
    if (storedFileName == '0_enriched_health.fit' &&
        pauseEnrichedWriteCompleter != null) {
      final completer = pauseEnrichedWriteCompleter!;
      pauseEnrichedWriteCompleter = null;
      final started = enrichedWriteStarted;
      if (started != null && !started.isCompleted) {
        started.complete();
      }
      await completer.future;
    }
    await super.writeRecentSessionSourceFile(
      sessionId: sessionId,
      storedFileName: storedFileName,
      bytes: bytes,
      accountId: accountId,
    );
  }

  @override
  Future<void> deleteRecentSessionFiles(
    String sessionId, {
    String? accountId,
  }) async {
    if (deleteSessionFilesError != null) {
      throw deleteSessionFilesError!;
    }
    await super.deleteRecentSessionFiles(sessionId, accountId: accountId);
  }

  @override
  Future<void> clearAllRecentSessionFiles({String? accountId}) async {
    if (clearAllFilesError != null) {
      throw clearAllFilesError!;
    }
    await super.clearAllRecentSessionFiles(accountId: accountId);
  }

  @override
  Future<PickedSourceFile?> pickSourceFile() async {
    if (stallPickSourceFile) {
      return Completer<PickedSourceFile?>().future;
    }
    return nextPickedFile;
  }

  @override
  Future<List<PickedSourceFile>> pickMultipleSourceFiles() async => const [];

  @override
  Future<bool> saveExportFile({
    required String suggestedFileName,
    required Uint8List bytes,
  }) async => true;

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
  Future<HealthPlatformAvailability> checkHealthAvailability() async =>
      healthAvailability;

  @override
  Future<HealthPermissionStatus> requestHealthPermissions() async =>
      healthPermission;

  @override
  Future<HealthPermissionStatus> requestHealthBiometricsPermissions() async =>
      biometricsPermission;

  @override
  Future<List<HealthWorkoutSummary>> listRecentHealthWorkouts({
    Duration lookback = const Duration(days: 30),
  }) async => healthWorkouts;

  @override
  Future<HealthWorkoutPayload> readHealthWorkoutPayload(
    HealthWorkoutSummary workout,
  ) async {
    if (stallReadHealthWorkoutPayload) {
      return Completer<HealthWorkoutPayload>().future;
    }
    return HealthWorkoutPayload(summary: workout);
  }

  @override
  Future<HealthBiometricsPayload> readHealthBiometrics({
    required DateTime startTime,
    required DateTime endTime,
    Duration edgeTolerance = const Duration(seconds: 30),
  }) async =>
      biometricsPayload ??
      HealthBiometricsPayload(startTime: startTime, endTime: endTime);
}

class _ControllableAuthPort implements AuthPort {
  _ControllableAuthPort({
    required this.isHistoryGatingActive,
    AuthState initialState = const AuthState.guest(),
  }) : _currentState = initialState;

  @override
  final bool isHistoryGatingActive;

  AuthState _currentState;
  final StreamController<AuthState> _controller =
      StreamController<AuthState>.broadcast();

  void emitState(AuthState next) {
    _currentState = next;
    _controller.add(next);
  }

  void emitError(Object error) {
    _controller.addError(error);
  }

  Future<void> dispose() => _controller.close();

  @override
  AuthState get currentState => _currentState;

  @override
  Stream<AuthState> get authStateChanges => _controller.stream;

  @override
  Future<AuthSignInResult> signIn() async =>
      const AuthSignInResult(outcome: AuthSignInOutcome.unavailable);

  @override
  Future<void> signOut() async {
    emitState(const AuthState.guest());
  }
}

RecentSession _seedSession({
  required String id,
  required String title,
  String fileName = 'run.gpx',
  String storedFileName = '0_run.gpx',
}) {
  final now = DateTime.utc(2026, 11, 19, 6, 0, 0);
  return RecentSession(
    id: id,
    mode: RecentSessionMode.single,
    sources: [
      RecentSessionSourceRef(
        fileName: fileName,
        storedFileName: storedFileName,
      ),
    ],
    title: title,
    sportType: SportType.running,
    activityStartTime: now,
    distanceMeters: 1000,
    duration: const Duration(minutes: 5),
    createdAt: now,
    updatedAt: now,
    status: RecentSessionStatus.imported,
  );
}

Future<void> _pumpIsolate(WidgetTester tester) async {
  await tester.pump();
  await tester.runAsync(
    () => Future<void>.delayed(const Duration(milliseconds: 350)),
  );
  await tester.pumpAndSettle();
}

void main() {
  group('GpxLabApp security and reliability hardening', () {
    testWidgets(
      'Guest Mode sign-out mid-open aborts Recent Session open and clears loading spinner',
      (tester) async {
        const accountA = AuthAccount(
          id: 'acct-a',
          displayName: 'Alice Runner',
          email: 'alice@example.com',
        );
        final authPort = _ControllableAuthPort(
          isHistoryGatingActive: true,
          initialState: const AuthState.signedIn(accountA),
        );
        addTearDown(authPort.dispose);

        final fakePort = _HardeningFakePort();
        final seeded = _seedSession(id: 'sess-a', title: 'Private Run');
        fakePort.setRecentSessionsIndexForAccount(
          accountA.id,
          CoreEngine.encodeRecentSessions([seeded]),
        );
        fakePort.cachedSessionFilesForAccount(accountA.id)['sess-a'] = {
          '0_run.gpx': _utf8(_runGpx),
        };

        final readCompleter = Completer<Uint8List?>();
        final readStarted = Completer<void>();
        fakePort.readSourceFileCompleter = readCompleter;
        fakePort.readSourceFileStarted = readStarted;

        await tester.pumpWidget(
          GpxLabApp(platformIoPort: fakePort, authPort: authPort),
        );
        await tester.pumpAndSettle();

        expect(find.text('Private Run'), findsOneWidget);

        // Start opening Account A's Recent Session.
        await tester.tap(find.text('Private Run'));
        await tester.pump();
        await tester.runAsync(() => readStarted.future);
        expect(find.byType(LinearProgressIndicator), findsOneWidget);

        // Sign out to Guest Mode while the file read is still in flight.
        authPort.emitState(const AuthState.guest());
        await tester.pump();

        // Complete the delayed file read.
        readCompleter.complete(_utf8(_runGpx));
        await _pumpIsolate(tester);

        expect(find.byType(WorkbenchScreen), findsNothing);
        expect(find.byType(StartScreen), findsOneWidget);
        expect(find.byType(LinearProgressIndicator), findsNothing);
      },
    );

    testWidgets(
      'Startup timeout recovers from stalled readAppPreferences and consumeInitialIncomingSources',
      (tester) async {
        // 1. Stalled consumeInitialIncomingSources recovers directly to StartScreen.
        final incomingStallPort = _HardeningFakePort()
          ..stallConsumeInitialIncomingSources = true;

        await tester.pumpWidget(
          GpxLabApp(
            platformIoPort: incomingStallPort,
            platformTimeout: const Duration(milliseconds: 50),
          ),
        );
        await tester.pump();
        expect(find.byKey(const Key('app-loading-frame')), findsOneWidget);

        await tester.pump(const Duration(milliseconds: 60));
        await tester.pumpAndSettle();

        expect(find.byKey(const Key('app-loading-frame')), findsNothing);
        expect(find.byType(StartScreen), findsOneWidget);

        // 2. Stalled readAppPreferences + consumeInitialIncomingSources exits
        // startup spinner cleanly instead of hanging indefinitely.
        final prefsStallPort = _HardeningFakePort()
          ..stallReadAppPreferences = true
          ..stallConsumeInitialIncomingSources = true;

        await tester.pumpWidget(
          GpxLabApp(
            key: const ValueKey('stalled-prefs-app'),
            platformIoPort: prefsStallPort,
            platformTimeout: const Duration(milliseconds: 50),
          ),
        );
        await tester.pump();
        expect(find.byKey(const Key('app-loading-frame')), findsOneWidget);

        await tester.pump(const Duration(milliseconds: 60));
        await tester.pump(const Duration(milliseconds: 60));
        await tester.pumpAndSettle();

        expect(find.byKey(const Key('app-loading-frame')), findsNothing);
        expect(
          find.byType(StartScreen, skipOffstage: false),
          findsOneWidget,
        );
      },
    );

    testWidgets(
      'Stalled pickSourceFile and readHealthWorkoutPayload reset busy state and display error',
      (tester) async {
        final t0 = DateTime.utc(2026, 11, 20, 6, 0, 0);
        final workout = HealthWorkoutSummary(
          id: 'hc-stalled-1',
          sportType: SportType.running,
          startTime: t0,
          endTime: t0.add(const Duration(minutes: 30)),
          distanceMeters: 5000,
          sourceAppName: 'Health Connect',
        );
        final fakePort = _HardeningFakePort(
          healthAvailability: HealthPlatformAvailability.available,
          healthPermission: HealthPermissionStatus.granted,
          healthWorkouts: [workout],
        )
          ..stallPickSourceFile = true
          ..stallReadHealthWorkoutPayload = true;

        await tester.pumpWidget(
          GpxLabApp(
            platformIoPort: fakePort,
            platformTimeout: const Duration(milliseconds: 50),
          ),
        );
        await tester.pumpAndSettle();

        // 1. Stalled pickSourceFile
        await tapSpeedDialAction(tester, const Key('import-source-button'));
        await tester.pump();
        expect(find.byType(LinearProgressIndicator), findsOneWidget);

        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 120)),
        );
        await tester.pumpAndSettle();

        expect(find.byType(LinearProgressIndicator), findsNothing);
        expect(find.textContaining('Failed to import Source File'), findsOneWidget);

        // 2. Stalled readHealthWorkoutPayload
        await tapSpeedDialAction(tester, const Key('import-health-button'));
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const Key('health-workout-card-hc-stalled-1')));
        await tester.pump();
        expect(find.byType(LinearProgressIndicator), findsOneWidget);

        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 120)),
        );
        await tester.pumpAndSettle();

        expect(find.byType(LinearProgressIndicator), findsNothing);
        expect(
          find.textContaining('Failed to import workout from Health'),
          findsOneWidget,
        );
      },
    );

    testWidgets(
      'Serialized Health Workout enrichment vs Clear History leaves no session or orphaned enriched FIT file',
      (tester) async {
        final t0 = DateTime.utc(2026, 11, 20, 6, 0, 0);
        final fakePort = _HardeningFakePort(
          nextPickedFile: PickedSourceFile(
            fileName: 'huawei_outdoor_run.gpx',
            bytes: _utf8(_bareHuaweiGpx),
          ),
          healthAvailability: HealthPlatformAvailability.available,
          biometricsPermission: HealthPermissionStatus.granted,
          biometricsPayload: HealthBiometricsPayload(
            startTime: t0,
            endTime: t0.add(const Duration(seconds: 30)),
            heartRateSamples: [
              HealthHeartRateSample(timestamp: t0, bpm: 142),
              HealthHeartRateSample(
                timestamp: t0.add(const Duration(seconds: 30)),
                bpm: 166,
              ),
            ],
            totalCalories: 485,
          ),
        );

        await tester.pumpWidget(GpxLabApp(platformIoPort: fakePort));
        await tester.pumpAndSettle();

        // Import bare Huawei GPX into Workbench.
        await tapSpeedDialAction(tester, const Key('import-source-button'));
        await _pumpIsolate(tester);
        expect(find.byType(WorkbenchScreen), findsOneWidget);

        // Pause the enriched FIT write so Clear History races against it.
        final pauseWrite = Completer<void>();
        final writeStarted = Completer<void>();
        fakePort.pauseEnrichedWriteCompleter = pauseWrite;
        fakePort.enrichedWriteStarted = writeStarted;

        // Trigger Pull Biometrics from Health.
        final pullButton = find.byKey(
          const Key('overview-pull-health-biometrics-button'),
        );
        await tester.scrollUntilVisible(
          pullButton,
          250,
          scrollable: find.byType(Scrollable).first,
        );
        await tester.pumpAndSettle();
        await tester.tap(pullButton);
        await tester.pump();
        await tester.runAsync(() => writeStarted.future);

        // Navigate back to StartScreen and immediately invoke Clear History
        // while the enriched FIT write is still in flight.
        await tester.tap(find.byTooltip('Back to Start'));
        await tester.pumpAndSettle();
        expect(find.byKey(const Key('clear-history-button')), findsOneWidget);

        await tester.tap(find.byKey(const Key('clear-history-button')));
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const Key('confirm-clear-history-button')));
        await tester.pump();

        // Release the delayed enriched FIT write and let both operations settle.
        pauseWrite.complete();
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 100)),
        );
        await tester.pumpAndSettle();

        // No session remains in Activity History and no orphaned 0_enriched_health.fit exists.
        expect(find.textContaining('No recent activities yet'), findsOneWidget);
        expect(fakePort.recentSessionsIndexJson, isNull);
        final hasOrphanedEnrichedFit = fakePort.cachedSessionFiles.values.any(
          (files) => files.containsKey('0_enriched_health.fit'),
        );
        expect(hasOrphanedEnrichedFit, isFalse);
        expect(fakePort.cachedSessionFiles, isEmpty);
      },
    );

    testWidgets(
      'Delete and clear storage failures surface SnackBar error instead of silently swallowing',
      (tester) async {
        final fakePort = _HardeningFakePort();
        final s1 = _seedSession(id: 'sess-1', title: 'Morning Run 1');
        final s2 = _seedSession(id: 'sess-2', title: 'Morning Run 2');
        fakePort.recentSessionsIndexJson = CoreEngine.encodeRecentSessions([
          s1,
          s2,
        ]);
        fakePort.cachedSessionFiles['sess-1'] = {'0_run.gpx': _utf8(_runGpx)};
        fakePort.cachedSessionFiles['sess-2'] = {'0_run.gpx': _utf8(_runGpx)};
        fakePort.deleteSessionFilesError = const FileSystemException(
          'Permission denied',
        );
        fakePort.clearAllFilesError = const FileSystemException(
          'Permission denied',
        );

        await tester.pumpWidget(GpxLabApp(platformIoPort: fakePort));
        await tester.pumpAndSettle();

        // 1. Delete single session failure -> SnackBar shown.
        await tester.tap(find.byKey(const Key('delete-session-sess-1')));
        await tester.pumpAndSettle();
        expect(
          find.text('Could not remove local files completely. Try again.'),
          findsOneWidget,
        );

        // Dismiss SnackBar before testing Clear History.
        ScaffoldMessenger.of(
          tester.element(find.byType(StartScreen)),
        ).clearSnackBars();
        await tester.pumpAndSettle();

        // 2. Clear History failure -> SnackBar shown.
        await tester.tap(find.byKey(const Key('clear-history-button')));
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const Key('confirm-clear-history-button')));
        await tester.pumpAndSettle();
        expect(
          find.text('Could not remove local files completely. Try again.'),
          findsOneWidget,
        );
      },
    );

    testWidgets(
      'Auth state stream error surfaces user-visible error message',
      (tester) async {
        final authPort = _ControllableAuthPort(isHistoryGatingActive: true);
        addTearDown(authPort.dispose);
        final fakePort = _HardeningFakePort();

        await tester.pumpWidget(
          GpxLabApp(platformIoPort: fakePort, authPort: authPort),
        );
        await tester.pumpAndSettle();

        authPort.emitError(StateError('auth stream disconnected'));
        await tester.pumpAndSettle();

        expect(find.textContaining('Account session'), findsOneWidget);
      },
    );
  });
}
