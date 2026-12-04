import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gpx_lab/app/gpx_lab_theme.dart';
import 'package:gpx_lab/app/quick_guide_sheet.dart';
import 'package:gpx_lab/app/settings_sheet.dart';
import 'package:gpx_lab/app/start_screen.dart';
import 'package:gpx_lab/app/workbench_screen.dart';
import 'package:gpx_lab/core/core_engine.dart';
import 'package:gpx_lab/port/platform_io_port.dart';

import 'test_helpers.dart';

class _TestPort
    with NoOpHealthPortMixin, InMemoryRecentSessionsPortMixin
    implements PlatformIoPort {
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
}

const _sampleGpx = '''<?xml version="1.0" encoding="UTF-8"?>
<gpx version="1.1" creator="TestWatch"
  xmlns="http://www.topografix.com/GPX/1/1">
  <trk>
    <name>Morning Run</name>
    <type>running</type>
    <trkseg>
      <trkpt lat="14.600000" lon="120.984000">
        <ele>10.0</ele>
        <time>2026-11-19T06:00:00Z</time>
      </trkpt>
      <trkpt lat="14.605000" lon="120.984000">
        <ele>15.0</ele>
        <time>2026-11-19T06:03:00Z</time>
      </trkpt>
    </trkseg>
  </trk>
</gpx>''';

RecentSession _sampleSession() {
  final now = DateTime.utc(2026, 11, 19, 6, 0);
  return RecentSession(
    id: 'session-1',
    mode: RecentSessionMode.single,
    sources: const [
      RecentSessionSourceRef(
        fileName: 'morning_run.gpx',
        storedFileName: 'source_0.gpx',
      ),
    ],
    title: 'Morning Run',
    sportType: SportType.running,
    activityStartTime: now,
    distanceMeters: 5000,
    duration: const Duration(minutes: 25),
    createdAt: now,
    updatedAt: now,
    status: RecentSessionStatus.imported,
  );
}

void main() {
  test('GpxLabTheme.appTagline mentions FIT, TCX, GPX, and KML and mappers round-trip', () {
    expect(GpxLabTheme.appTagline, contains('FIT'));
    expect(GpxLabTheme.appTagline, contains('TCX'));
    expect(GpxLabTheme.appTagline, contains('GPX'));
    expect(GpxLabTheme.appTagline, contains('KML'));

    for (final mode in AppThemeMode.values) {
      expect(mode.toFlutterThemeMode().toAppThemeMode(), mode);
    }
    expect(AppThemeMode.system.toFlutterThemeMode(), ThemeMode.system);
    expect(AppThemeMode.light.toFlutterThemeMode(), ThemeMode.light);
    expect(AppThemeMode.dark.toFlutterThemeMode(), ThemeMode.dark);
  });

  testWidgets(
    'StartScreen displays Recent Activities header, Clear History copy, and help-button in AppBar',
    (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: GpxLabTheme.light(),
          home: StartScreen(
            onImportTap: () {},
            recentSessions: [_sampleSession()],
            onClearHistory: () {},
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Recent Activities'), findsOneWidget);
      expect(find.text('Recent Sessions'), findsNothing);
      expect(find.byKey(const Key('help-button')), findsOneWidget);

      await tester.tap(find.byKey(const Key('clear-history-button')));
      await tester.pumpAndSettle();
      expect(
        find.text(
          'This removes all saved activities from Activity History and deletes their cached local files.',
        ),
        findsOneWidget,
      );
    },
  );

  testWidgets(
    'Tapping help-button opens Quick Guide sheet summarizing all 4 core workflows',
    (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: GpxLabTheme.light(),
          home: StartScreen(
            onImportTap: () {},
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const Key('help-button')));
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('quick-guide-sheet')), findsOneWidget);
      expect(find.text('Quick Guide'), findsOneWidget);
      expect(find.text('Import an Activity File'), findsOneWidget);
      expect(
        find.text('Import from Apple Health or Health Connect'),
        findsOneWidget,
      );
      expect(find.text('Combine or Stitch Multiple Files'), findsOneWidget);
      expect(find.text('Fix Strava Tax & Export'), findsOneWidget);
    },
  );

  testWidgets(
    'showSettingsSheet displays Help & Setup with Quick Guide and Run Setup Wizard Again actions',
    (tester) async {
      var replayCount = 0;

      await tester.pumpWidget(
        MaterialApp(
          theme: GpxLabTheme.light(),
          home: Builder(
            builder: (context) {
              return Scaffold(
                body: Center(
                  child: FilledButton(
                    key: const Key('open-settings'),
                    onPressed: () {
                      showSettingsSheet(
                        context,
                        initialUnitSystem: UnitSystem.metric,
                        initialThemeMode: ThemeMode.system,
                        onUnitSystemChanged: (_) {},
                        onThemeModeChanged: (_) {},
                        onOpenQuickGuide: () => showQuickGuideSheet(context),
                        onReplayOnboarding: () => replayCount++,
                      );
                    },
                    child: const Text('Open Settings'),
                  ),
                ),
              );
            },
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Open Settings and tap Quick Guide.
      await tester.tap(find.byKey(const Key('open-settings')));
      await tester.pumpAndSettle();

      expect(find.text('Help & Setup'), findsOneWidget);
      expect(find.text('Quick Guide'), findsOneWidget);
      expect(find.text('Run Setup Wizard Again'), findsOneWidget);

      await tester.ensureVisible(find.byKey(const Key('settings-quick-guide-button')));
      await tester.tap(find.byKey(const Key('settings-quick-guide-button')));
      await tester.pumpAndSettle();

      expect(find.text('Settings'), findsNothing);
      expect(find.byKey(const Key('quick-guide-sheet')), findsOneWidget);

      // Dismiss Quick Guide.
      await tester.tapAt(const Offset(20, 20));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('quick-guide-sheet')), findsNothing);

      // Reopen Settings and tap Run Setup Wizard Again.
      await tester.tap(find.byKey(const Key('open-settings')));
      await tester.pumpAndSettle();

      await tester.ensureVisible(
        find.byKey(const Key('settings-replay-onboarding-button')),
      );
      await tester.tap(find.byKey(const Key('settings-replay-onboarding-button')));
      await tester.pumpAndSettle();

      expect(find.text('Settings'), findsNothing);
      expect(replayCount, 1);
    },
  );

  testWidgets(
    'WorkbenchScreen Settings shows Help & Setup and invokes onReplayOnboarding without discarding WorkbenchScreen',
    (tester) async {
      final parseResult = CoreEngine.parseGpx(
        Uint8List.fromList(utf8.encode(_sampleGpx)),
        fileName: 'morning_run.gpx',
      );
      var replayCount = 0;

      await tester.pumpWidget(
        MaterialApp(
          theme: GpxLabTheme.light(),
          home: WorkbenchScreen(
            initialResult: parseResult,
            sourceFileName: 'morning_run.gpx',
            platformIoPort: _TestPort(),
            onClose: () {},
            onReplayOnboarding: () => replayCount++,
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const Key('settings-button')));
      await tester.pumpAndSettle();

      expect(find.text('Help & Setup'), findsOneWidget);
      await tester.ensureVisible(
        find.byKey(const Key('settings-replay-onboarding-button')),
      );
      await tester.tap(find.byKey(const Key('settings-replay-onboarding-button')));
      await tester.pumpAndSettle();

      expect(replayCount, 1);
      expect(find.byType(WorkbenchScreen), findsOneWidget);
    },
  );
}
