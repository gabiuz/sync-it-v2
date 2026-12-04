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
    this.initialIncomingBatch,
    this.nextPickedFile,
  }) {
    appPreferencesJson = initialAppPreferencesJson;
  }

  Completer<String?>? readPrefsCompleter;
  HealthPlatformAvailability availability;
  bool throwOnCheckHealthAvailability;
  IncomingSourceBatch? initialIncomingBatch;
  PickedSourceFile? nextPickedFile;
  int checkHealthAvailabilityCalls = 0;

  @override
  Future<String?> readAppPreferences() async {
    final completer = readPrefsCompleter;
    if (completer != null) {
      return completer.future;
    }
    return appPreferencesJson;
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
  Future<IncomingSourceBatch?> consumeInitialIncomingSources() async {
    final batch = initialIncomingBatch;
    initialIncomingBatch = null;
    return batch;
  }

  @override
  Stream<IncomingSourceBatch> get incomingSourceBatches => const Stream.empty();
}

class _SignedInFakeAuthPort implements AuthPort {
  _SignedInFakeAuthPort(this._state);

  final AuthState _state;

  @override
  AuthState get currentState => _state;

  @override
  Stream<AuthState> get authStateChanges => const Stream<AuthState>.empty();

  @override
  bool get isHistoryGatingActive => false;

  @override
  Future<AuthSignInResult> signIn() async =>
      const AuthSignInResult(outcome: AuthSignInOutcome.signedIn);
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
        final port = _OnboardingFlowFakePort(
          readPrefsCompleter: readCompleter,
        );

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
        final upgradingPort = _OnboardingFlowFakePort(
          availability: HealthPlatformAvailability.unavailable,
        )..recentSessionsIndexJson =
            CoreEngine.encodeRecentSessions([existingSession]);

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
        final defaults =
            CoreEngine.decodeAppPreferences(freshPort.appPreferencesJson);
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
          CoreEngine.decodeAppPreferences(validColdPort.appPreferencesJson)
              .onboardingCompleted,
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
          CoreEngine.decodeAppPreferences(invalidColdPort.appPreferencesJson)
              .onboardingCompleted,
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
        final preserved = CoreEngine.decodeAppPreferences(port.appPreferencesJson);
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
          CoreEngine.decodeAppPreferences(port.appPreferencesJson)
              .healthConnected,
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
  });
}
