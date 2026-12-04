import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gpx_lab/app/gpx_lab_app.dart';
import 'package:gpx_lab/core/core_engine.dart';
import 'package:gpx_lab/port/auth_port.dart';
import 'package:gpx_lab/port/platform_io_port.dart';

import 'test_helpers.dart';

class _AuthGatingFakePort
    with InMemoryRecentSessionsPortMixin
    implements PlatformIoPort {
  _AuthGatingFakePort({this.nextPickedFile});

  PickedSourceFile? nextPickedFile;

  @override
  Future<PickedSourceFile?> pickSourceFile() async => nextPickedFile;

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

  Future<void> dispose() => _controller.close();

  @override
  AuthState get currentState => _currentState;

  @override
  Stream<AuthState> get authStateChanges => _controller.stream;

  @override
  Future<AuthSignInResult> signIn() async => const AuthSignInResult(
        outcome: AuthSignInOutcome.unavailable,
      );
}

Uint8List _utf8(String s) => Uint8List.fromList(utf8.encode(s));

const _sampleGpx = '''<?xml version="1.0" encoding="UTF-8"?>
<gpx version="1.1" creator="TestWatch"
  xmlns="http://www.topografix.com/GPX/1/1">
  <trk>
    <name>Tempo Loop</name>
    <type>running</type>
    <trkseg>
      <trkpt lat="14.600000" lon="120.984000">
        <ele>10.0</ele>
        <time>2026-11-20T06:00:00Z</time>
      </trkpt>
      <trkpt lat="14.605000" lon="120.984000">
        <ele>25.0</ele>
        <time>2026-11-20T06:05:00Z</time>
      </trkpt>
    </trkseg>
  </trk>
</gpx>''';

Future<void> _settleIsolateWork(WidgetTester tester) async {
  await tester.pump();
  await tester.runAsync(
    () => Future<void>.delayed(const Duration(milliseconds: 150)),
  );
  await tester.pumpAndSettle();
}

void main() {
  group('AuthPort account-gated Activity History', () {
    testWidgets(
      'Default StubAuthPort has gating inactive and saves Guest Mode imports to Recent Activities',
      (tester) async {
        final port = _AuthGatingFakePort(
          nextPickedFile: PickedSourceFile(
            fileName: 'tempo.gpx',
            bytes: _utf8(_sampleGpx),
          ),
        );

        await tester.pumpWidget(GpxLabApp(platformIoPort: port));
        await tester.pumpAndSettle();

        await tapSpeedDialAction(tester, const Key('import-source-button'));
        await _settleIsolateWork(tester);

        expect(find.text('Overview'), findsOneWidget);
        expect(port.recentSessionsIndexJson, isNotNull);

        await tester.tap(find.byTooltip('Back to Start'));
        await tester.pumpAndSettle();

        expect(find.text('Recent Activities'), findsOneWidget);
        expect(find.text('Tempo Loop'), findsOneWidget);
      },
    );

    testWidgets(
      'Active gating in Guest Mode keeps Workbench working ephemerally without persisting history',
      (tester) async {
        final port = _AuthGatingFakePort(
          nextPickedFile: PickedSourceFile(
            fileName: 'tempo.gpx',
            bytes: _utf8(_sampleGpx),
          ),
        );
        final authPort = _ControllableAuthPort(
          isHistoryGatingActive: true,
          initialState: const AuthState.guest(),
        );
        addTearDown(authPort.dispose);

        await tester.pumpWidget(
          GpxLabApp(platformIoPort: port, authPort: authPort),
        );
        await tester.pumpAndSettle();

        await tapSpeedDialAction(tester, const Key('import-source-button'));
        await _settleIsolateWork(tester);

        expect(find.text('Overview'), findsOneWidget);

        // Editing works normally in Workbench
        await tester.tap(find.text('Edit & Channels'));
        await tester.pumpAndSettle();
        await tester.enterText(
          find.byKey(const Key('edit-title-field')),
          'Edited Ephemeral Run',
        );
        await tester.pumpAndSettle();

        expect(port.recentSessionsIndexJson, isNull);
        expect(port.cachedSessionFiles, isEmpty);

        await tester.tap(find.byTooltip('Back to Start'));
        await tester.pumpAndSettle();

        expect(find.text('No recent activities yet'), findsOneWidget);
        expect(find.text('Recent Activities'), findsNothing);
      },
    );

    testWidgets(
      'Active gating when signed into an Account persists imported & edited activities',
      (tester) async {
        final port = _AuthGatingFakePort(
          nextPickedFile: PickedSourceFile(
            fileName: 'tempo.gpx',
            bytes: _utf8(_sampleGpx),
          ),
        );
        final authPort = _ControllableAuthPort(
          isHistoryGatingActive: true,
          initialState: const AuthState.signedIn(
            AuthAccount(id: 'u1', email: 'runner@gpxlab.app'),
          ),
        );
        addTearDown(authPort.dispose);

        await tester.pumpWidget(
          GpxLabApp(platformIoPort: port, authPort: authPort),
        );
        await tester.pumpAndSettle();

        await tapSpeedDialAction(tester, const Key('import-source-button'));
        await _settleIsolateWork(tester);

        expect(port.recentSessionsIndexJson, isNotNull);

        await tester.tap(find.text('Edit & Channels'));
        await tester.pumpAndSettle();
        await tester.enterText(
          find.byKey(const Key('edit-title-field')),
          'Persisted Account Run',
        );
        await tester.pumpAndSettle();

        await tester.tap(find.byTooltip('Back to Start'));
        await tester.pumpAndSettle();

        expect(find.text('Recent Activities'), findsOneWidget);
        expect(find.text('Persisted Account Run'), findsOneWidget);
        final decoded =
            CoreEngine.decodeRecentSessions(port.recentSessionsIndexJson!);
        expect(decoded.single.title, 'Persisted Account Run');
      },
    );

    testWidgets(
      'Mid-session authStateChanges clears visible Recent Activities on sign-out and reloads on sign-in',
      (tester) async {
        final seeded = RecentSession(
          id: 'acct-1',
          mode: RecentSessionMode.single,
          sources: const [
            RecentSessionSourceRef(
              fileName: 'tempo.gpx',
              storedFileName: '0_tempo.gpx',
            ),
          ],
          title: 'Account Seeded Run',
          sportType: SportType.running,
          activityStartTime: DateTime.utc(2026, 11, 20, 6, 0),
          distanceMeters: 5000,
          duration: const Duration(minutes: 25),
          createdAt: DateTime.utc(2026, 11, 20, 6, 30),
          updatedAt: DateTime.utc(2026, 11, 20, 6, 30),
          status: RecentSessionStatus.imported,
        );
        final port = _AuthGatingFakePort()
          ..recentSessionsIndexJson = CoreEngine.encodeRecentSessions([seeded]);
        final authPort = _ControllableAuthPort(
          isHistoryGatingActive: true,
          initialState: const AuthState.signedIn(
            AuthAccount(id: 'u1', email: 'runner@gpxlab.app'),
          ),
        );
        addTearDown(authPort.dispose);

        await tester.pumpWidget(
          GpxLabApp(platformIoPort: port, authPort: authPort),
        );
        await tester.pumpAndSettle();

        expect(find.text('Recent Activities'), findsOneWidget);
        expect(find.text('Account Seeded Run'), findsOneWidget);

        // Sign out mid-session -> clears visible Recent Activities without erasing disk
        authPort.emitState(const AuthState.guest());
        await tester.pumpAndSettle();

        expect(find.text('Recent Activities'), findsNothing);
        expect(find.text('Account Seeded Run'), findsNothing);
        expect(find.text('No recent activities yet'), findsOneWidget);
        expect(port.recentSessionsIndexJson, isNotNull);

        // Sign back in -> reloads persisted Recent Activities from port
        authPort.emitState(
          const AuthState.signedIn(
            AuthAccount(id: 'u1', email: 'runner@gpxlab.app'),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text('Recent Activities'), findsOneWidget);
        expect(find.text('Account Seeded Run'), findsOneWidget);
      },
    );
  });
}
