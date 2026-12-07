import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gpx_lab/app/gpx_lab_app.dart';
import 'package:gpx_lab/app/onboarding_visuals.dart';
import 'package:gpx_lab/core/core_engine.dart';
import 'package:gpx_lab/port/auth_port.dart';
import 'package:gpx_lab/port/platform_io_port.dart';

import 'test_helpers.dart';

class _OnboardingFlowFakePort
    with InMemoryRecentSessionsPortMixin
    implements PlatformIoPort {
  _OnboardingFlowFakePort({
    String? initialAppPreferencesJson,
    this.readPrefsCompleter,
    this.availability = HealthPlatformAvailability.available,
    this.throwOnCheckHealthAvailability = false,
    this.throwOnReadAppPreferences = false,
    this.throwOnConsumeInitialIncomingSources = false,
    this.throwOnReadRecentSessionsIndex = false,
    this.writeAppPreferencesErrorsRemaining = 0,
    this.initialIncomingBatch,
    this.incomingBatchController,
    this.readSessionSourceCompleter,
    this.nextPickedFile,
  }) {
    appPreferencesJson = initialAppPreferencesJson;
  }

  Completer<String?>? readPrefsCompleter;
  HealthPlatformAvailability availability;
  bool throwOnCheckHealthAvailability;
  bool throwOnReadAppPreferences;
  bool throwOnConsumeInitialIncomingSources;
  bool throwOnReadRecentSessionsIndex;
  int writeAppPreferencesErrorsRemaining;
  IncomingSourceBatch? initialIncomingBatch;
  StreamController<IncomingSourceBatch>? incomingBatchController;
  Completer<Uint8List?>? readSessionSourceCompleter;
  PickedSourceFile? nextPickedFile;
  int checkHealthAvailabilityCalls = 0;
  int writeAppPreferencesCalls = 0;
  int writeRecentSessionsIndexCalls = 0;

  @override
  Future<String?> readAppPreferences() async {
    if (throwOnReadAppPreferences) {
      throw StateError('Preferences read failed');
    }
    final completer = readPrefsCompleter;
    if (completer != null) {
      return completer.future;
    }
    return appPreferencesJson;
  }

  @override
  Future<void> writeAppPreferences(String json) async {
    writeAppPreferencesCalls++;
    if (writeAppPreferencesErrorsRemaining > 0) {
      writeAppPreferencesErrorsRemaining--;
      throw StateError('Transient preferences write failure');
    }
    appPreferencesJson = json;
  }

  @override
  Future<String?> readRecentSessionsIndex({String? accountId}) async {
    if (throwOnReadRecentSessionsIndex) {
      throw StateError('Recent sessions index read failed');
    }
    return recentSessionsIndexForAccount(accountId);
  }

  @override
  Future<void> writeRecentSessionsIndex(
    String json, {
    String? accountId,
  }) async {
    writeRecentSessionsIndexCalls++;
    setRecentSessionsIndexForAccount(accountId, json);
  }

  @override
  Future<Uint8List?> readRecentSessionSourceFile({
    required String sessionId,
    required String storedFileName,
    String? accountId,
  }) async {
    final completer = readSessionSourceCompleter;
    if (completer != null) {
      return completer.future;
    }
    return super.readRecentSessionSourceFile(
      sessionId: sessionId,
      storedFileName: storedFileName,
      accountId: accountId,
    );
  }

  @override
  Future<HealthPlatformAvailability> checkHealthAvailability() async {
    checkHealthAvailabilityCalls++;
    if (throwOnCheckHealthAvailability) {
      throw StateError('Health platform check failed');
    }
    return availability;
  }

  @override
  Future<PickedSourceFile?> pickSourceFile() async => nextPickedFile;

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
  Future<IncomingSourceBatch?> consumeInitialIncomingSources() async {
    if (throwOnConsumeInitialIncomingSources) {
      throw StateError('Initial incoming check failed');
    }
    final batch = initialIncomingBatch;
    initialIncomingBatch = null;
    return batch;
  }

  @override
  Stream<IncomingSourceBatch> get incomingSourceBatches =>
      incomingBatchController?.stream ?? const Stream.empty();
}

class _SignedInFakeAuthPort implements AuthPort {
  _SignedInFakeAuthPort(
    this._state, {
    this.isHistoryGatingActive = false,
    Stream<AuthState>? authStateChanges,
  }) : _authStateChanges = authStateChanges ?? const Stream<AuthState>.empty();

  final AuthState _state;
  final Stream<AuthState> _authStateChanges;

  @override
  AuthState get currentState => _state;

  @override
  Stream<AuthState> get authStateChanges => _authStateChanges;

  @override
  final bool isHistoryGatingActive;

  @override
  Future<AuthSignInResult> signIn() async =>
      const AuthSignInResult(outcome: AuthSignInOutcome.signedIn);

  @override
  Future<void> signOut() async {}
}

Uint8List _utf8(String s) => Uint8List.fromList(utf8.encode(s));

const _sampleGpx = '''<?xml version="1.0" encoding="UTF-8"?>
<gpx version="1.1" creator="TestWatch"
  xmlns="http://www.topografix.com/GPX/1/1">
  <trk>
    <name>Morning Canal Run</name>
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
  group('GpxLabApp onboarding & preference orchestration', () {
    testWidgets(
      'Loading gate holds on app-loading-frame until readAppPreferences resolves, then shows OnboardingScreen',
      (tester) async {
        final readCompleter = Completer<String?>();
        final port = _OnboardingFlowFakePort(readPrefsCompleter: readCompleter);

        await tester.pumpWidget(GpxLabApp(platformIoPort: port));
        await tester.pump();

        expect(find.byKey(const Key('app-loading-frame')), findsOneWidget);
        expect(find.byKey(const Key('speed-dial-fab')), findsNothing);
        expect(find.byKey(const Key('onboarding-screen')), findsNothing);

        readCompleter.complete(null);
        await tester.pumpAndSettle();

        expect(find.byKey(const Key('app-loading-frame')), findsNothing);
        expect(find.byKey(const Key('onboarding-screen')), findsOneWidget);
      },
    );

    testWidgets(
      'Shows 4 steps when Health available, 3 steps when unavailable or throwing, and shows onboarding once for upgrading users',
      (tester) async {
        // 1. Health available -> 4 steps
        final availablePort = _OnboardingFlowFakePort(
          availability: HealthPlatformAvailability.available,
        );
        await tester.pumpWidget(GpxLabApp(platformIoPort: availablePort));
        await tester.pumpAndSettle();

        expect(find.byKey(const Key('onboarding-screen')), findsOneWidget);
        expect(find.text('Step 1 of 4'), findsOneWidget);

        // Unmount before next app instance
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pumpAndSettle();

        // 2. Health unavailable -> 3 steps
        final unavailablePort = _OnboardingFlowFakePort(
          availability: HealthPlatformAvailability.unavailable,
        );
        await tester.pumpWidget(GpxLabApp(platformIoPort: unavailablePort));
        await tester.pumpAndSettle();

        expect(find.text('Step 1 of 3'), findsOneWidget);

        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pumpAndSettle();

        // 3. checkHealthAvailability throws -> gracefully falls back to 3 steps
        final throwingPort = _OnboardingFlowFakePort(
          throwOnCheckHealthAvailability: true,
        );
        await tester.pumpWidget(GpxLabApp(platformIoPort: throwingPort));
        await tester.pumpAndSettle();

        expect(find.text('Step 1 of 3'), findsOneWidget);

        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pumpAndSettle();

        // 4. Upgrading user with existing recentSessionsIndexJson & null prefs
        final existingSession = RecentSession(
          id: 'upgrade-1',
          mode: RecentSessionMode.single,
          sources: const [
            RecentSessionSourceRef(
              fileName: 'legacy_run.gpx',
              storedFileName: '0_legacy_run.gpx',
            ),
          ],
          title: 'Legacy Run',
          sportType: SportType.running,
          activityStartTime: DateTime.utc(2026, 11, 10, 6, 0),
          distanceMeters: 5000,
          duration: const Duration(minutes: 25),
          createdAt: DateTime.utc(2026, 11, 10, 6, 30),
          updatedAt: DateTime.utc(2026, 11, 10, 6, 30),
          status: RecentSessionStatus.imported,
        );
        final upgradingPort =
            _OnboardingFlowFakePort(
                availability: HealthPlatformAvailability.unavailable,
              )
              ..recentSessionsIndexJson = CoreEngine.encodeRecentSessions([
                existingSession,
              ]);

        await tester.pumpWidget(GpxLabApp(platformIoPort: upgradingPort));
        await tester.pumpAndSettle();

        expect(find.byKey(const Key('onboarding-screen')), findsOneWidget);
        await tester.tap(find.byKey(const Key('onboarding-skip-button')));
        await tester.pumpAndSettle();

        expect(find.byKey(const Key('speed-dial-fab')), findsOneWidget);
        expect(find.text('Legacy Run'), findsOneWidget);
      },
    );

    testWidgets(
      'Partial setup saved on Skip persists across restart, and immediate Skip saves defaults',
      (tester) async {
        // Part 1: Partial setup on Step 2 then Skip on Step 3
        final port = _OnboardingFlowFakePort(
          availability: HealthPlatformAvailability.available,
        );
        await tester.pumpWidget(GpxLabApp(platformIoPort: port));
        await tester.pumpAndSettle();

        // Step 1 -> Step 2
        await tester.tap(find.byKey(const Key('onboarding-next-button')));
        await tester.pumpAndSettle();

        // Select Imperial & Dark
        await tester.tap(find.text('Imperial'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Dark'));
        await tester.pumpAndSettle();

        // Step 2 -> Step 3
        await tester.tap(find.byKey(const Key('onboarding-next-button')));
        await tester.pumpAndSettle();
        expect(find.text('Step 3 of 4'), findsOneWidget);

        // Skip on Step 3
        await tester.tap(find.byKey(const Key('onboarding-skip-button')));
        await tester.pumpAndSettle();

        expect(find.byKey(const Key('onboarding-screen')), findsNothing);
        expect(find.byKey(const Key('speed-dial-fab')), findsOneWidget);
        expect(
          tester.widget<MaterialApp>(find.byType(MaterialApp)).themeMode,
          ThemeMode.dark,
        );
        expect(
          Theme.of(tester.element(find.byType(Scaffold).first)).brightness,
          Brightness.dark,
        );

        final saved = CoreEngine.decodeAppPreferences(port.appPreferencesJson);
        expect(saved.onboardingCompleted, isTrue);
        expect(saved.unitSystem, UnitSystem.imperial);
        expect(saved.themeMode, AppThemeMode.dark);

        // Verify Imperial is active on StartScreen Settings
        await tester.tap(find.byKey(const Key('settings-button')));
        await tester.pumpAndSettle();
        expect(find.text('mi, ft, min/mi'), findsOneWidget);
        await tester.tapAt(const Offset(20, 20));
        await tester.pumpAndSettle();

        // Simulated restart with a fresh GpxLabApp
        final callsBeforeRestart = port.checkHealthAvailabilityCalls;
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pumpAndSettle();
        await tester.pumpWidget(GpxLabApp(platformIoPort: port));
        await tester.pumpAndSettle();

        expect(find.byKey(const Key('onboarding-screen')), findsNothing);
        expect(find.byKey(const Key('speed-dial-fab')), findsOneWidget);
        expect(port.checkHealthAvailabilityCalls, callsBeforeRestart);
        expect(
          tester.widget<MaterialApp>(find.byType(MaterialApp)).themeMode,
          ThemeMode.dark,
        );
        await tester.tap(find.byKey(const Key('settings-button')));
        await tester.pumpAndSettle();
        expect(find.text('mi, ft, min/mi'), findsOneWidget);

        // Part 2: Immediate Skip on Step 1 applies defaults
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pumpAndSettle();

        final freshPort = _OnboardingFlowFakePort(
          availability: HealthPlatformAvailability.unavailable,
        );
        await tester.pumpWidget(GpxLabApp(platformIoPort: freshPort));
        await tester.pumpAndSettle();

        await tester.tap(find.byKey(const Key('onboarding-skip-button')));
        await tester.pumpAndSettle();

        expect(find.byKey(const Key('speed-dial-fab')), findsOneWidget);
        final defaults = CoreEngine.decodeAppPreferences(
          freshPort.appPreferencesJson,
        );
        expect(defaults.onboardingCompleted, isTrue);
        expect(defaults.unitSystem, UnitSystem.metric);
        expect(defaults.themeMode, AppThemeMode.system);
        expect(defaults.healthConnected, isFalse);
      },
    );

    testWidgets(
      'Cold-start Open-With bypasses onboarding without marking onboardingCompleted, for both valid and invalid files',
      (tester) async {
        // 1. Valid GPX file cold-start bypass
        final validColdPort = _OnboardingFlowFakePort(
          initialIncomingBatch: IncomingSourceBatch(
            files: [
              PickedSourceFile(
                fileName: 'morning_run.gpx',
                bytes: _utf8(_sampleGpx),
              ),
            ],
          ),
        );

        await tester.pumpWidget(GpxLabApp(platformIoPort: validColdPort));
        await _settleIsolateWork(tester);

        expect(find.byKey(const Key('onboarding-screen')), findsNothing);
        expect(find.text('Overview'), findsOneWidget);
        expect(find.text('Morning Canal Run'), findsWidgets);
        expect(
          CoreEngine.decodeAppPreferences(
            validColdPort.appPreferencesJson,
          ).onboardingCompleted,
          isFalse,
        );

        // Subsequent normal cold start shows onboarding
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pumpAndSettle();
        await tester.pumpWidget(GpxLabApp(platformIoPort: validColdPort));
        await tester.pumpAndSettle();

        expect(find.byKey(const Key('onboarding-screen')), findsOneWidget);

        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pumpAndSettle();

        // 2. Invalid/unsupported file cold-start bypass
        final invalidColdPort = _OnboardingFlowFakePort(
          initialIncomingBatch: IncomingSourceBatch(
            files: [
              PickedSourceFile(
                fileName: 'notes.txt',
                bytes: _utf8('not a workout'),
              ),
            ],
          ),
        );

        await tester.pumpWidget(GpxLabApp(platformIoPort: invalidColdPort));
        await tester.pumpAndSettle();

        expect(find.byKey(const Key('onboarding-screen')), findsNothing);
        expect(find.byKey(const Key('speed-dial-fab')), findsOneWidget);
        expect(find.textContaining('Unsupported file type'), findsOneWidget);
        expect(
          CoreEngine.decodeAppPreferences(
            invalidColdPort.appPreferencesJson,
          ).onboardingCompleted,
          isFalse,
        );
      },
    );

    testWidgets(
      'Replay from Settings (Start & Workbench) pre-fills state, passes visuals/auth, and returns cleanly with Activity intact',
      (tester) async {
        final prefsJson = CoreEngine.encodeAppPreferences(
          const AppPreferences(
            unitSystem: UnitSystem.imperial,
            themeMode: AppThemeMode.dark,
            onboardingCompleted: true,
            healthConnected: true,
          ),
        );
        final port = _OnboardingFlowFakePort(
          initialAppPreferencesJson: prefsJson,
          availability: HealthPlatformAvailability.available,
          nextPickedFile: PickedSourceFile(
            fileName: 'morning_run.gpx',
            bytes: _utf8(_sampleGpx),
          ),
        );
        final authPort = _SignedInFakeAuthPort(
          const AuthState.signedIn(
            AuthAccount(
              id: 'u1',
              email: 'athlete@gpxlab.app',
              displayName: 'Alex Runner',
            ),
          ),
        );
        final visuals = OnboardingVisuals(
          welcomeVisual: (_) => const SizedBox(
            key: Key('custom-replay-welcome-visual'),
            height: 24,
          ),
        );

        await tester.pumpWidget(
          GpxLabApp(
            platformIoPort: port,
            authPort: authPort,
            onboardingVisuals: visuals,
          ),
        );
        await tester.pumpAndSettle();

        // Replay from StartScreen Settings
        await tester.tap(find.byKey(const Key('settings-button')));
        await tester.pumpAndSettle();
        await tester.tap(
          find.byKey(const Key('settings-replay-onboarding-button')),
        );
        await tester.pumpAndSettle();

        expect(find.byKey(const Key('onboarding-screen')), findsOneWidget);
        expect(
          find.byKey(const Key('custom-replay-welcome-visual')),
          findsOneWidget,
        );

        // Step 2: Imperial & Dark pre-filled
        await tester.tap(find.byKey(const Key('onboarding-next-button')));
        await tester.pumpAndSettle();
        expect(find.text('mi, ft, min/mi'), findsOneWidget);
        expect(
          tester.widget<MaterialApp>(find.byType(MaterialApp)).themeMode,
          ThemeMode.dark,
        );

        // Step 3: Health connected pre-filled
        await tester.tap(find.byKey(const Key('onboarding-next-button')));
        await tester.pumpAndSettle();
        expect(find.text('Health connected'), findsOneWidget);

        // Step 4: Signed-in account pre-filled
        await tester.tap(find.byKey(const Key('onboarding-next-button')));
        await tester.pumpAndSettle();
        expect(find.text('Alex Runner'), findsOneWidget);

        // Skip replay without changes -> preserves saved preferences on StartScreen
        await tester.tap(find.byKey(const Key('onboarding-skip-button')));
        await tester.pumpAndSettle();

        expect(find.byKey(const Key('speed-dial-fab')), findsOneWidget);
        final preserved = CoreEngine.decodeAppPreferences(
          port.appPreferencesJson,
        );
        expect(preserved.unitSystem, UnitSystem.imperial);
        expect(preserved.themeMode, AppThemeMode.dark);
        expect(preserved.healthConnected, isTrue);
        expect(preserved.onboardingCompleted, isTrue);

        // Import Activity into WorkbenchScreen
        await tapSpeedDialAction(tester, const Key('import-source-button'));
        await _settleIsolateWork(tester);
        expect(find.text('Overview'), findsOneWidget);
        expect(find.text('Morning Canal Run'), findsWidgets);

        // Replay from WorkbenchScreen Settings -> Skip returns to open Workbench
        await tester.tap(find.byKey(const Key('settings-button')));
        await tester.pumpAndSettle();
        await tester.tap(
          find.byKey(const Key('settings-replay-onboarding-button')),
        );
        await tester.pumpAndSettle();
        expect(find.byKey(const Key('onboarding-screen')), findsOneWidget);

        await tester.tap(find.byKey(const Key('onboarding-skip-button')));
        await tester.pumpAndSettle();
        expect(find.byKey(const Key('onboarding-screen')), findsNothing);
        expect(find.text('Overview'), findsOneWidget);
        expect(find.text('Morning Canal Run'), findsWidgets);

        // Replay from WorkbenchScreen Settings -> Complete returns to open Workbench
        await tester.tap(find.byKey(const Key('settings-button')));
        await tester.pumpAndSettle();
        await tester.tap(
          find.byKey(const Key('settings-replay-onboarding-button')),
        );
        await tester.pumpAndSettle();

        // Step 1 -> 2 -> 3 -> 4 -> Finish Setup
        await tester.tap(find.byKey(const Key('onboarding-next-button')));
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const Key('onboarding-next-button')));
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const Key('onboarding-next-button')));
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const Key('onboarding-next-button')));
        await tester.pumpAndSettle();

        expect(find.byKey(const Key('onboarding-screen')), findsNothing);
        expect(find.text('Overview'), findsOneWidget);
        expect(find.text('Morning Canal Run'), findsWidgets);
      },
    );

    testWidgets(
      'Importing a regular GPX source file does not mark healthConnected true or show Health connected on replay',
      (tester) async {
        final prefsJson = CoreEngine.encodeAppPreferences(
          const AppPreferences(
            onboardingCompleted: true,
            healthConnected: false,
          ),
        );
        final port = _OnboardingFlowFakePort(
          initialAppPreferencesJson: prefsJson,
          availability: HealthPlatformAvailability.available,
          nextPickedFile: PickedSourceFile(
            fileName: 'morning_run.gpx',
            bytes: _utf8(_sampleGpx),
          ),
        );

        await tester.pumpWidget(GpxLabApp(platformIoPort: port));
        await tester.pumpAndSettle();

        await tapSpeedDialAction(tester, const Key('import-source-button'));
        await _settleIsolateWork(tester);

        expect(find.text('Overview'), findsOneWidget);
        expect(
          CoreEngine.decodeAppPreferences(
            port.appPreferencesJson,
          ).healthConnected,
          isFalse,
        );

        // Replay onboarding from Workbench Settings -> Step 3 must not show "Health connected"
        await tester.tap(find.byKey(const Key('settings-button')));
        await tester.pumpAndSettle();
        await tester.tap(
          find.byKey(const Key('settings-replay-onboarding-button')),
        );
        await tester.pumpAndSettle();

        await tester.tap(find.byKey(const Key('onboarding-next-button')));
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const Key('onboarding-next-button')));
        await tester.pumpAndSettle();

        expect(find.text('Step 3 of 4'), findsOneWidget);
        expect(find.text('Health connected'), findsNothing);
        expect(
          find.byKey(const Key('onboarding-connect-health-button')),
          findsOneWidget,
        );
      },
    );

    testWidgets(
      'Replaying onboarding from WorkbenchScreen preserves selected Export tab, format, custom filename, and title edits',
      (tester) async {
        final prefsJson = CoreEngine.encodeAppPreferences(
          const AppPreferences(onboardingCompleted: true),
        );
        final port = _OnboardingFlowFakePort(
          initialAppPreferencesJson: prefsJson,
          availability: HealthPlatformAvailability.available,
          nextPickedFile: PickedSourceFile(
            fileName: 'morning_run.gpx',
            bytes: _utf8(_sampleGpx),
          ),
        );

        await tester.pumpWidget(GpxLabApp(platformIoPort: port));
        await tester.pumpAndSettle();

        // Import into WorkbenchScreen
        await tapSpeedDialAction(tester, const Key('import-source-button'));
        await _settleIsolateWork(tester);
        expect(find.text('Overview'), findsOneWidget);

        // Edit title on Edit & Channels tab
        await tester.tap(find.text('Edit & Channels'));
        await tester.pumpAndSettle();
        await tester.enterText(
          find.byKey(const Key('edit-title-field')),
          'Edited Canal Tempo',
        );
        await tester.pumpAndSettle();

        // Switch to Export tab, change format to TCX, and enter custom filename
        await tester.tap(find.text('Export'));
        await tester.pumpAndSettle();
        expect(find.byKey(const Key('export-tab-list')), findsOneWidget);

        await tester.tap(find.text('TCX'));
        await tester.pumpAndSettle();
        await tester.enterText(
          find.byKey(const Key('export-filename-field')),
          'custom-canal-run.tcx',
        );
        await tester.pumpAndSettle();

        // Replay onboarding from Workbench Settings and skip
        await tester.tap(find.byKey(const Key('settings-button')));
        await tester.pumpAndSettle();
        await tester.tap(
          find.byKey(const Key('settings-replay-onboarding-button')),
        );
        await tester.pumpAndSettle();

        expect(find.byKey(const Key('onboarding-screen')), findsOneWidget);
        await tester.tap(find.byKey(const Key('onboarding-skip-button')));
        await tester.pumpAndSettle();

        // WorkbenchScreen remained mounted on Export tab with exact format & filename
        expect(find.byKey(const Key('onboarding-screen')), findsNothing);
        expect(find.byKey(const Key('export-tab-list')), findsOneWidget);
        final formatSelector = tester.widget<SegmentedButton<ExportFormat>>(
          find.byKey(const Key('export-format-selector')),
        );
        expect(formatSelector.selected, {ExportFormat.tcx});
        final filenameField = tester.widget<TextField>(
          find.byKey(const Key('export-filename-field')),
        );
        expect(filenameField.controller?.text, 'custom-canal-run.tcx');

        // Verify title edit also remained intact
        await tester.tap(find.text('Edit & Channels'));
        await tester.pumpAndSettle();
        final titleField = tester.widget<TextField>(
          find.byKey(const Key('edit-title-field')),
        );
        expect(titleField.controller?.text, 'Edited Canal Tempo');
      },
    );

    testWidgets(
      'Transient writeAppPreferences error does not poison _prefsWriteQueue for subsequent changes and onboarding completion',
      (tester) async {
        final port = _OnboardingFlowFakePort(
          availability: HealthPlatformAvailability.unavailable,
          writeAppPreferencesErrorsRemaining: 1,
        );

        await tester.pumpWidget(GpxLabApp(platformIoPort: port));
        await tester.pumpAndSettle();

        expect(find.byKey(const Key('onboarding-screen')), findsOneWidget);

        // Step 1 -> Step 2
        await tester.tap(find.byKey(const Key('onboarding-next-button')));
        await tester.pumpAndSettle();

        // First write fails (selecting Imperial)
        await tester.tap(find.text('Imperial'));
        await tester.pumpAndSettle();

        // Second write succeeds (selecting Dark)
        await tester.tap(find.text('Dark'));
        await tester.pumpAndSettle();

        // Complete onboarding (Step 2 -> Step 3 -> Finish Setup)
        await tester.tap(find.byKey(const Key('onboarding-next-button')));
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const Key('onboarding-next-button')));
        await tester.pumpAndSettle();

        expect(find.byKey(const Key('onboarding-screen')), findsNothing);
        expect(find.byKey(const Key('speed-dial-fab')), findsOneWidget);

        final saved = CoreEngine.decodeAppPreferences(port.appPreferencesJson);
        expect(saved.onboardingCompleted, isTrue);
        expect(saved.unitSystem, UnitSystem.imperial);
        expect(saved.themeMode, AppThemeMode.dark);
        expect(port.writeAppPreferencesCalls, greaterThanOrEqualTo(3));
      },
    );

    testWidgets(
      'Startup recovers cleanly from app-loading-frame into onboarding when readAppPreferences or consumeInitialIncomingSources throws',
      (tester) async {
        // 1. readAppPreferences throws
        final readPrefsThrowPort = _OnboardingFlowFakePort(
          availability: HealthPlatformAvailability.unavailable,
          throwOnReadAppPreferences: true,
        );
        await tester.pumpWidget(GpxLabApp(platformIoPort: readPrefsThrowPort));
        await tester.pumpAndSettle();

        expect(find.byKey(const Key('app-loading-frame')), findsNothing);
        expect(find.byKey(const Key('onboarding-screen')), findsOneWidget);

        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pumpAndSettle();

        // 2. consumeInitialIncomingSources & readRecentSessionsIndex throw
        final incomingThrowPort = _OnboardingFlowFakePort(
          availability: HealthPlatformAvailability.unavailable,
          throwOnConsumeInitialIncomingSources: true,
          throwOnReadRecentSessionsIndex: true,
        );
        await tester.pumpWidget(GpxLabApp(platformIoPort: incomingThrowPort));
        await tester.pumpAndSettle();

        expect(find.byKey(const Key('app-loading-frame')), findsNothing);
        expect(find.byKey(const Key('onboarding-screen')), findsOneWidget);
      },
    );

    testWidgets(
      'Warm-start incomingSourceBatches dismisses visible OnboardingScreen without marking onboardingCompleted',
      (tester) async {
        final batchController = StreamController<IncomingSourceBatch>();
        addTearDown(batchController.close);

        final port = _OnboardingFlowFakePort(
          availability: HealthPlatformAvailability.unavailable,
          incomingBatchController: batchController,
        );

        await tester.pumpWidget(GpxLabApp(platformIoPort: port));
        await tester.pumpAndSettle();

        expect(find.byKey(const Key('onboarding-screen')), findsOneWidget);

        batchController.add(
          IncomingSourceBatch(
            files: [
              PickedSourceFile(
                fileName: 'warm_run.gpx',
                bytes: _utf8(_sampleGpx),
              ),
            ],
          ),
        );
        await _settleIsolateWork(tester);

        expect(find.byKey(const Key('onboarding-screen')), findsNothing);
        expect(find.text('Overview'), findsOneWidget);
        expect(find.text('Morning Canal Run'), findsWidgets);
        expect(
          CoreEngine.decodeAppPreferences(
            port.appPreferencesJson,
          ).onboardingCompleted,
          isFalse,
        );
      },
    );

    testWidgets(
      'Handles authStateChanges stream errors and aborts _openRecentSession when signed out mid-open',
      (tester) async {
        final authController = StreamController<AuthState>.broadcast();
        addTearDown(authController.close);

        final readCompleter = Completer<Uint8List?>();
        final session = RecentSession(
          id: 'gated-1',
          mode: RecentSessionMode.single,
          sources: const [
            RecentSessionSourceRef(
              fileName: 'morning_run.gpx',
              storedFileName: '0_morning_run.gpx',
            ),
          ],
          title: 'Gated Run',
          sportType: SportType.running,
          activityStartTime: DateTime.utc(2026, 11, 20, 6, 0),
          distanceMeters: 500,
          duration: const Duration(minutes: 5),
          createdAt: DateTime.utc(2026, 11, 20, 6, 10),
          updatedAt: DateTime.utc(2026, 11, 20, 6, 10),
          status: RecentSessionStatus.imported,
        );
        final port = _OnboardingFlowFakePort(
          initialAppPreferencesJson: CoreEngine.encodeAppPreferences(
            const AppPreferences(onboardingCompleted: true),
          ),
          readSessionSourceCompleter: readCompleter,
        )..setRecentSessionsIndexForAccount(
            'u1',
            CoreEngine.encodeRecentSessions([session]),
          );

        final authPort = _SignedInFakeAuthPort(
          const AuthState.signedIn(
            AuthAccount(id: 'u1', email: 'athlete@gpxlab.app'),
          ),
          isHistoryGatingActive: true,
          authStateChanges: authController.stream,
        );

        await tester.pumpWidget(
          GpxLabApp(platformIoPort: port, authPort: authPort),
        );
        await tester.pumpAndSettle();

        // Stream error on authStateChanges must not crash
        authController.addError(StateError('Auth listener transient error'));
        await tester.pump();

        // Tap recent session card -> starts _openRecentSession and suspends on readCompleter
        await tester.tap(find.byKey(const Key('recent-session-card-gated-1')));
        await tester.pump();

        // Sign out while _openRecentSession is in-flight
        authController.add(const AuthState.guest());
        await tester.pump();

        // Resolve file read with valid GPX
        final writesBeforeResolve = port.writeRecentSessionsIndexCalls;
        readCompleter.complete(_utf8(_sampleGpx));
        await _settleIsolateWork(tester);

        expect(find.text('Overview'), findsNothing);
        expect(find.byType(LinearProgressIndicator), findsNothing);
        expect(port.writeRecentSessionsIndexCalls, writesBeforeResolve);
      },
    );

    testWidgets(
      'Startup race: incomingSourceBatches while readAppPreferences is pending keeps WorkbenchScreen visible without marking onboardingCompleted',
      (tester) async {
        final readPrefsCompleter = Completer<String?>();
        final batchController = StreamController<IncomingSourceBatch>();
        addTearDown(batchController.close);

        final port = _OnboardingFlowFakePort(
          availability: HealthPlatformAvailability.unavailable,
          readPrefsCompleter: readPrefsCompleter,
          incomingBatchController: batchController,
        );

        await tester.pumpWidget(GpxLabApp(platformIoPort: port));
        await tester.pump();

        expect(find.byKey(const Key('app-loading-frame')), findsOneWidget);

        batchController.add(
          IncomingSourceBatch(
            files: [
              PickedSourceFile(
                fileName: 'startup_race.gpx',
                bytes: _utf8(_sampleGpx),
              ),
            ],
          ),
        );
        await tester.pump();
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 150)),
        );
        await tester.pump();

        readPrefsCompleter.complete(null);
        await tester.pumpAndSettle();

        expect(find.byKey(const Key('onboarding-screen')), findsNothing);
        expect(find.text('Overview'), findsOneWidget);
        expect(find.text('Morning Canal Run'), findsWidgets);
        expect(
          CoreEngine.decodeAppPreferences(
            port.appPreferencesJson,
          ).onboardingCompleted,
          isFalse,
        );
      },
    );

    testWidgets(
      'Signed-in account card falls back to Signed in when displayName and email are empty or whitespace',
      (tester) async {
        final port = _OnboardingFlowFakePort(
          availability: HealthPlatformAvailability.unavailable,
        );
        final authPort = _SignedInFakeAuthPort(
          const AuthState.signedIn(
            AuthAccount(
              id: 'u-blank',
              displayName: '   ',
              email: '   ',
            ),
          ),
        );

        await tester.pumpWidget(
          GpxLabApp(platformIoPort: port, authPort: authPort),
        );
        await tester.pumpAndSettle();

        await tester.tap(find.byKey(const Key('onboarding-next-button')));
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const Key('onboarding-next-button')));
        await tester.pumpAndSettle();

        expect(
          find.descendant(
            of: find.byKey(const Key('onboarding-account-status')),
            matching: find.text('Signed in'),
          ),
          findsOneWidget,
        );
      },
    );
  });
}
