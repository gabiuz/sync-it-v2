import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gpx_lab/app/gpx_lab_app.dart';
import 'package:gpx_lab/app/gpx_lab_brand_header.dart';
import 'package:gpx_lab/core/core_engine.dart';
import 'package:gpx_lab/port/platform_io_port.dart';

import 'test_helpers.dart';

class _RecentSessionsFakePort
    with
        NoOpHealthPortMixin,
        InMemoryAppPreferencesPortMixin,
        NoOpStickerImagePortMixin
    implements PlatformIoPort {
  _RecentSessionsFakePort({
    this.nextPickedFile,
    this.nextPickedMultiple = const [],
  });

  PickedSourceFile? nextPickedFile;
  List<PickedSourceFile> nextPickedMultiple;

  String? recentSessionsIndexJson;
  final Map<String, Map<String, Uint8List>> cachedSessionFiles =
      <String, Map<String, Uint8List>>{};
  final List<String> deletedSessionIds = <String>[];
  bool clearedAllFiles = false;
  bool throwOnReadIndex = false;
  int writeIndexFailuresRemaining = 0;
  int writeIndexCalls = 0;
  Completer<void>? nextWriteIndexCompleter;
  Completer<void>? writeIndexStarted;

  @override
  Future<PickedSourceFile?> pickSourceFile() async => nextPickedFile;

  @override
  Future<List<PickedSourceFile>> pickMultipleSourceFiles() async =>
      nextPickedMultiple;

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
  Future<String?> readRecentSessionsIndex({String? accountId}) async {
    if (throwOnReadIndex) {
      throw StateError('Transient disk read failure');
    }
    return recentSessionsIndexJson;
  }

  @override
  Future<void> writeRecentSessionsIndex(
    String json, {
    String? accountId,
  }) async {
    writeIndexCalls++;
    final started = writeIndexStarted;
    if (started != null && !started.isCompleted) {
      started.complete();
    }
    final completer = nextWriteIndexCompleter;
    if (completer != null) {
      nextWriteIndexCompleter = null;
      await completer.future;
    }
    if (writeIndexFailuresRemaining > 0) {
      writeIndexFailuresRemaining--;
      throw StateError('Transient disk write failure');
    }
    recentSessionsIndexJson = json;
  }

  @override
  Future<void> writeRecentSessionSourceFile({
    required String sessionId,
    required String storedFileName,
    required Uint8List bytes,
    String? accountId,
  }) async {
    cachedSessionFiles.putIfAbsent(sessionId, () => <String, Uint8List>{})[
        storedFileName] = bytes;
  }

  @override
  Future<Uint8List?> readRecentSessionSourceFile({
    required String sessionId,
    required String storedFileName,
    String? accountId,
  }) async {
    return cachedSessionFiles[sessionId]?[storedFileName];
  }

  @override
  Future<void> deleteRecentSessionFiles(
    String sessionId, {
    String? accountId,
  }) async {
    deletedSessionIds.add(sessionId);
    cachedSessionFiles.remove(sessionId);
  }

  @override
  Future<void> clearAllRecentSessionFiles({String? accountId}) async {
    clearedAllFiles = true;
    recentSessionsIndexJson = null;
    cachedSessionFiles.clear();
  }
}

Uint8List _utf8(String s) => Uint8List.fromList(utf8.encode(s));

const _runGpx = '''<?xml version="1.0" encoding="UTF-8"?>
<gpx version="1.1" creator="Garmin Watch"
  xmlns="http://www.topografix.com/GPX/1/1"
  xmlns:gpxtpx="http://www.garmin.com/xmlschemas/TrackPointExtension/v1">
  <trk>
    <name>Morning Tempo</name>
    <desc>Steady effort</desc>
    <type>running</type>
    <trkseg>
      <trkpt lat="14.600000" lon="120.984000">
        <ele>10.0</ele>
        <time>2026-11-19T06:00:00Z</time>
        <extensions>
          <gpxtpx:TrackPointExtension>
            <gpxtpx:hr>142</gpxtpx:hr>
          </gpxtpx:TrackPointExtension>
        </extensions>
      </trkpt>
      <trkpt lat="14.609000" lon="120.984000">
        <ele>25.0</ele>
        <time>2026-11-19T06:05:00Z</time>
        <extensions>
          <gpxtpx:TrackPointExtension>
            <gpxtpx:hr>160</gpxtpx:hr>
          </gpxtpx:TrackPointExtension>
        </extensions>
      </trkpt>
    </trkseg>
  </trk>
</gpx>''';

const _overlapHrGpx = '''<?xml version="1.0" encoding="UTF-8"?>
<gpx version="1.1" creator="Chest Strap"
  xmlns="http://www.topografix.com/GPX/1/1"
  xmlns:gpxtpx="http://www.garmin.com/xmlschemas/TrackPointExtension/v1">
  <trk>
    <name>Strap HR</name>
    <type>running</type>
    <trkseg>
      <trkpt lat="14.600000" lon="120.984000">
        <time>2026-11-19T06:00:00Z</time>
        <extensions>
          <gpxtpx:TrackPointExtension>
            <gpxtpx:hr>150</gpxtpx:hr>
            <gpxtpx:cad>88</gpxtpx:cad>
          </gpxtpx:TrackPointExtension>
        </extensions>
      </trkpt>
      <trkpt lat="14.609000" lon="120.984000">
        <time>2026-11-19T06:05:00Z</time>
        <extensions>
          <gpxtpx:TrackPointExtension>
            <gpxtpx:hr>172</gpxtpx:hr>
            <gpxtpx:cad>92</gpxtpx:cad>
          </gpxtpx:TrackPointExtension>
        </extensions>
      </trkpt>
    </trkseg>
  </trk>
</gpx>''';

const _part2Gpx = '''<?xml version="1.0" encoding="UTF-8"?>
<gpx version="1.1" creator="Garmin Watch"
  xmlns="http://www.topografix.com/GPX/1/1">
  <trk>
    <name>Part 2 Cooldown</name>
    <type>running</type>
    <trkseg>
      <trkpt lat="14.609000" lon="120.984000">
        <ele>25.0</ele>
        <time>2026-11-19T06:15:00Z</time>
      </trkpt>
      <trkpt lat="14.614000" lon="120.984000">
        <ele>20.0</ele>
        <time>2026-11-19T06:20:00Z</time>
      </trkpt>
    </trkseg>
  </trk>
</gpx>''';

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
  testWidgets(
    'Empty homepage renders top bar with GPX Lab & Settings, empty hero state, and expandable Speed-Dial FAB',
    (tester) async {
      final port = _RecentSessionsFakePort();
      await tester.pumpWidget(GpxLabApp(platformIoPort: port));
      await tester.pumpAndSettle();

      // Top bar has GPX Lab branding and Settings, but no Clear History when empty.
      expect(find.text('GPX Lab'), findsOneWidget);
      expect(find.byKey(const Key('app-bar-brand-logo')), findsOneWidget);
      expect(find.byKey(const Key('settings-button')), findsOneWidget);
      expect(find.byKey(const Key('clear-history-button')), findsNothing);

      // Empty hero state renders the mascot-first brand logo and does not show three stacked buttons.
      expect(find.byType(GpxLabBrandHeader), findsOneWidget);
      expect(find.byKey(const Key('brand-logo-slot')), findsOneWidget);
      expect(find.byKey(const Key('brand-logo-mark')), findsOneWidget);
      expect(find.byKey(const Key('brand-persona-slot')), findsNothing);
      expect(find.textContaining('No recent activities yet'), findsOneWidget);
      expect(find.byKey(const Key('import-source-button')), findsNothing);
      expect(find.byKey(const Key('blend-channels-button')), findsNothing);
      expect(find.byKey(const Key('stitch-parts-button')), findsNothing);

      // Speed-Dial FAB expands upward over a scrim to reveal all three actions.
      final fab = find.byKey(const Key('speed-dial-fab'));
      expect(fab, findsOneWidget);
      await tester.tap(fab);
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('speed-dial-scrim')), findsOneWidget);
      expect(find.byKey(const Key('import-source-button')), findsOneWidget);
      expect(find.byKey(const Key('blend-channels-button')), findsOneWidget);
      expect(find.byKey(const Key('stitch-parts-button')), findsOneWidget);
      expect(find.text('Import Source File'), findsOneWidget);
      expect(find.text('Blend Channels'), findsOneWidget);
      expect(find.text('Stitch Parts'), findsOneWidget);

      // Tapping scrim dismisses Speed-Dial cleanly.
      await tester.tap(find.byKey(const Key('speed-dial-scrim')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('import-source-button')), findsNothing);
      expect(find.byKey(const Key('speed-dial-scrim')), findsNothing);

      // Settings is accessible directly from home and updates theme immediately.
      await tester.tap(find.byKey(const Key('settings-button')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Dark'));
      await tester.pumpAndSettle();
      expect(
        tester.widget<MaterialApp>(find.byType(MaterialApp)).themeMode,
        ThemeMode.dark,
      );
    },
  );

  testWidgets(
    'Import records Recent Session, edits & export update it in place, and tapping card re-opens Workbench with all edits intact',
    (tester) async {
      final port = _RecentSessionsFakePort(
        nextPickedFile: PickedSourceFile(
          fileName: 'morning_tempo.gpx',
          bytes: _utf8(_runGpx),
        ),
      );
      await tester.pumpWidget(GpxLabApp(platformIoPort: port));
      await tester.pumpAndSettle();

      // Open Speed-Dial and import.
      await tester.tap(find.byKey(const Key('speed-dial-fab')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('import-source-button')));
      await _settleAsync(tester);

      // Now in Workbench; close back to home to inspect Recent Session card.
      await tester.tap(find.byTooltip('Back to Start'));
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('clear-history-button')), findsOneWidget);
      expect(find.text('Morning Tempo'), findsOneWidget);
      expect(find.text('Imported'), findsOneWidget);
      expect(find.textContaining(' km'), findsOneWidget);
      expect(find.textContaining('05:00'), findsOneWidget);

      // Switch Units to Imperial from home Settings and verify card distance updates.
      await tester.tap(find.byKey(const Key('settings-button')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Imperial'));
      await tester.pumpAndSettle();
      await tester.tapAt(const Offset(20, 20));
      await tester.pumpAndSettle();
      expect(find.textContaining(' mi'), findsOneWidget);

      // Switch back to Metric for clear assertions.
      await tester.tap(find.byKey(const Key('settings-button')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Metric'));
      await tester.pumpAndSettle();
      await tester.tapAt(const Offset(20, 20));
      await tester.pumpAndSettle();

      // Tap Recent Session card to re-open Workbench.
      await tester.tap(find.text('Morning Tempo'));
      await _settleAsync(tester);

      // Edit title, description, distance override, and strip Heart Rate.
      await tester.tap(find.text('Edit & Channels'));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byKey(const Key('edit-title-field')),
        'Tempo Run 5K',
      );
      await tester.enterText(
        find.byKey(const Key('edit-description-field')),
        'Strong finish',
      );
      await tester.enterText(
        find.byKey(const Key('edit-distance-override-field')),
        '5.00',
      );
      await tester.pumpAndSettle();

      final hrToggle = find.byKey(const Key('channel-toggle-heartRate'));
      await tester.scrollUntilVisible(
        hrToggle,
        300,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.pumpAndSettle();
      await tester.tap(hrToggle);
      await tester.pumpAndSettle();

      // Close back to home: same entry updated in place (no duplicate).
      await tester.tap(find.byTooltip('Back to Start'));
      await tester.pumpAndSettle();

      expect(find.text('Tempo Run 5K'), findsOneWidget);
      expect(find.text('Morning Tempo'), findsNothing);
      expect(find.text('Edited'), findsOneWidget);
      expect(find.text('5.00 km'), findsOneWidget);

      // Re-open card and verify edits are restored!
      await tester.tap(find.text('Tempo Run 5K'));
      await _settleAsync(tester);

      await tester.tap(find.text('Edit & Channels'));
      await tester.pumpAndSettle();
      expect(
        tester
            .widget<TextField>(find.byKey(const Key('edit-title-field')))
            .controller
            ?.text,
        'Tempo Run 5K',
      );
      expect(
        tester
            .widget<TextField>(find.byKey(const Key('edit-description-field')))
            .controller
            ?.text,
        'Strong finish',
      );
      expect(
        tester
            .widget<TextField>(
              find.byKey(const Key('edit-distance-override-field')),
            )
            .controller
            ?.text,
        '5.00',
      );
      final restoredHrToggle =
          find.byKey(const Key('channel-toggle-heartRate'));
      await tester.scrollUntilVisible(
        restoredHrToggle,
        300,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.pumpAndSettle();
      final hrSwitch = tester.widget<SwitchListTile>(restoredHrToggle);
      expect(hrSwitch.value, isFalse);

      // Export as FIT and verify status pill updates in place to "Exported FIT".
      await tester.tap(find.text('Export'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Save FIT'));
      await _settleAsync(tester);

      await tester.tap(find.byTooltip('Back to Start'));
      await tester.pumpAndSettle();

      expect(find.text('Tempo Run 5K'), findsOneWidget);
      expect(find.text('Exported FIT'), findsOneWidget);
      expect(
        CoreEngine.decodeRecentSessions(port.recentSessionsIndexJson!).length,
        1,
      );

      // Re-opening and merely focusing the title field without changing text
      // must NOT falsely flip "Exported FIT" back to "Edited".
      await tester.tap(find.text('Tempo Run 5K'));
      await _settleAsync(tester);
      await tester.tap(find.text('Edit & Channels'));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('edit-title-field')));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Back to Start'));
      await tester.pumpAndSettle();
      expect(find.text('Exported FIT'), findsOneWidget);
    },
  );

  testWidgets(
    'Channel Blending and Sequential Stitching record tagged Recent Sessions and restore their configurations on reopen',
    (tester) async {
      final port = _RecentSessionsFakePort(
        nextPickedMultiple: [
          PickedSourceFile(fileName: 'watch.gpx', bytes: _utf8(_runGpx)),
          PickedSourceFile(fileName: 'strap.gpx', bytes: _utf8(_overlapHrGpx)),
        ],
      );
      await tester.pumpWidget(GpxLabApp(platformIoPort: port));
      await tester.pumpAndSettle();

      // Blend 2 files via Speed-Dial.
      await tester.tap(find.byKey(const Key('speed-dial-fab')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('blend-channels-button')));
      await _settleAsync(tester);

      // Close back to home -> Blended tag visible.
      await tester.tap(find.byTooltip('Back to Start'));
      await tester.pumpAndSettle();
      expect(find.text('Blended'), findsOneWidget);

      // Stitch 2 sequential files via Speed-Dial.
      port.nextPickedMultiple = [
        PickedSourceFile(fileName: 'part1.gpx', bytes: _utf8(_runGpx)),
        PickedSourceFile(fileName: 'part2.gpx', bytes: _utf8(_part2Gpx)),
      ];
      await tester.tap(find.byKey(const Key('speed-dial-fab')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('stitch-parts-button')));
      await _settleAsync(tester);

      // Toggle Remove gap in Workbench (Edit & Channels tab).
      await tester.tap(find.text('Edit & Channels'));
      await tester.pumpAndSettle();
      final removeGapToggle = find.byKey(const Key('stitch-remove-gap-switch'));
      await tester.ensureVisible(removeGapToggle);
      await tester.pumpAndSettle();
      await tester.tap(removeGapToggle);
      await _settleAsync(tester);

      // Close back to home -> Stitched tag visible alongside Blended.
      await tester.tap(find.byTooltip('Back to Start'));
      await tester.pumpAndSettle();
      expect(find.text('Stitched'), findsOneWidget);
      expect(find.text('Blended'), findsOneWidget);

      // Re-open Stitched session -> Remove gap toggle is still true.
      await tester.tap(find.text('Stitched'));
      await _settleAsync(tester);
      await tester.tap(find.text('Edit & Channels'));
      await tester.pumpAndSettle();
      final restoredToggle = tester.widget<SwitchListTile>(
        find.byKey(const Key('stitch-remove-gap-switch')),
      );
      expect(restoredToggle.value, isTrue);

      // Close back and re-open Blended session -> Blend controls are restored.
      await tester.tap(find.byTooltip('Back to Start'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Blended'));
      await _settleAsync(tester);
      await tester.tap(find.text('Edit & Channels'));
      await tester.pumpAndSettle();
      expect(find.textContaining('Channel Blending'), findsWidgets);
      expect(find.textContaining('watch.gpx'), findsWidgets);
    },
  );

  testWidgets(
    'Per-item delete, Clear History confirmation, and 15-item auto-pruning clean up cached files',
    (tester) async {
      final port = _RecentSessionsFakePort(
        nextPickedFile: PickedSourceFile(
          fileName: 'new_run.gpx',
          bytes: _utf8(_runGpx),
        ),
      );

      // Pre-seed 15 sessions so importing a 16th prunes the oldest (seed-1).
      final base = DateTime.utc(2026, 11, 1, 8, 0);
      final seeded = <RecentSession>[
        for (var i = 1; i <= 15; i++)
          RecentSession(
            id: 'seed-$i',
            mode: RecentSessionMode.single,
            sources: const [
              RecentSessionSourceRef(
                fileName: 'seed.gpx',
                storedFileName: '0_seed.gpx',
              ),
            ],
            title: 'Seeded Run $i',
            sportType: SportType.running,
            activityStartTime: base.add(Duration(hours: i)),
            distanceMeters: 5000,
            duration: const Duration(minutes: 25),
            createdAt: base.add(Duration(hours: i)),
            updatedAt: base.add(Duration(hours: i)),
            status: RecentSessionStatus.imported,
          ),
      ];
      port.recentSessionsIndexJson = CoreEngine.encodeRecentSessions(seeded);
      for (final s in seeded) {
        port.cachedSessionFiles[s.id] = {'0_seed.gpx': _utf8(_runGpx)};
      }

      await tester.pumpWidget(GpxLabApp(platformIoPort: port));
      await tester.pumpAndSettle();

      // Import a 16th session -> seed-1 should be pruned and its files deleted.
      await tester.tap(find.byKey(const Key('speed-dial-fab')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('import-source-button')));
      await _settleAsync(tester);

      await tester.tap(find.byTooltip('Back to Start'));
      await tester.pumpAndSettle();

      expect(port.deletedSessionIds, contains('seed-1'));
      expect(port.cachedSessionFiles.containsKey('seed-1'), isFalse);
      expect(
        CoreEngine.decodeRecentSessions(port.recentSessionsIndexJson!).length,
        15,
      );

      // Delete a single item (seed-15).
      await tester.tap(find.byKey(const Key('delete-session-seed-15')));
      await tester.pumpAndSettle();
      expect(find.text('Seeded Run 15'), findsNothing);
      expect(port.deletedSessionIds, contains('seed-15'));

      // Tap Clear History -> Cancel keeps items.
      await tester.tap(find.byKey(const Key('clear-history-button')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('clear-history-dialog')), findsOneWidget);
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      expect(find.text('Morning Tempo'), findsOneWidget);

      // Tap Clear History -> Confirm wipes everything and shows empty state.
      await tester.tap(find.byKey(const Key('clear-history-button')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('confirm-clear-history-button')));
      await tester.pumpAndSettle();

      expect(port.clearedAllFiles, isTrue);
      expect(port.cachedSessionFiles, isEmpty);
      expect(find.textContaining('No recent activities yet'), findsOneWidget);
      expect(find.byKey(const Key('clear-history-button')), findsNothing);
    },
  );

  testWidgets(
    'Failed or corrupt index.json load does not overwrite persisted index on subsequent import',
    (tester) async {
      // 1. Transient read failure preserves existing index on disk.
      const existingIndex = '{"version":1,"sessions":[]}';
      final readFailPort = _RecentSessionsFakePort(
        nextPickedFile: PickedSourceFile(
          fileName: 'morning_tempo.gpx',
          bytes: _utf8(_runGpx),
        ),
      )
        ..recentSessionsIndexJson = existingIndex
        ..throwOnReadIndex = true;

      await tester.pumpWidget(GpxLabApp(platformIoPort: readFailPort));
      await tester.pumpAndSettle();

      await tapSpeedDialAction(tester, const Key('import-source-button'));
      await _settleAsync(tester);

      expect(find.text('Overview'), findsOneWidget);
      expect(readFailPort.writeIndexCalls, 0);
      expect(readFailPort.recentSessionsIndexJson, existingIndex);

      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpAndSettle();

      // 2. Corrupt index.json also refuses to silently overwrite disk.
      final corruptPort = _RecentSessionsFakePort(
        nextPickedFile: PickedSourceFile(
          fileName: 'morning_tempo.gpx',
          bytes: _utf8(_runGpx),
        ),
      )..recentSessionsIndexJson = '{corrupt-json';

      await tester.pumpWidget(GpxLabApp(platformIoPort: corruptPort));
      await tester.pumpAndSettle();

      await tapSpeedDialAction(tester, const Key('import-source-button'));
      await _settleAsync(tester);

      expect(find.text('Overview'), findsOneWidget);
      expect(corruptPort.writeIndexCalls, 0);
      expect(corruptPort.recentSessionsIndexJson, '{corrupt-json');
    },
  );

  testWidgets(
    'Transient writeRecentSessionsIndex failure does not poison _persistQueue for subsequent edits',
    (tester) async {
      final port = _RecentSessionsFakePort(
        nextPickedFile: PickedSourceFile(
          fileName: 'morning_tempo.gpx',
          bytes: _utf8(_runGpx),
        ),
      )..writeIndexFailuresRemaining = 1;

      await tester.pumpWidget(GpxLabApp(platformIoPort: port));
      await tester.pumpAndSettle();

      // Initial import write fails transiently.
      await tapSpeedDialAction(tester, const Key('import-source-button'));
      await _settleAsync(tester);
      expect(port.writeIndexCalls, 1);
      expect(port.recentSessionsIndexJson, isNull);

      // Subsequent edit must recover and persist cleanly after debounce.
      await tester.tap(find.text('Edit & Channels'));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byKey(const Key('edit-title-field')),
        'Recovered After Disk Error',
      );
      await tester.pump(const Duration(milliseconds: 350));
      await tester.pumpAndSettle();

      expect(port.writeIndexCalls, greaterThanOrEqualTo(2));
      expect(port.recentSessionsIndexJson, isNotNull);
      expect(
        CoreEngine.decodeRecentSessions(port.recentSessionsIndexJson!)
            .single
            .title,
        'Recovered After Disk Error',
      );
    },
  );

  testWidgets(
    'Clear History serializes behind in-flight _persistQueue writes so deleted history is not resurrected',
    (tester) async {
      final port = _RecentSessionsFakePort(
        nextPickedFile: PickedSourceFile(
          fileName: 'morning_tempo.gpx',
          bytes: _utf8(_runGpx),
        ),
      );

      await tester.pumpWidget(GpxLabApp(platformIoPort: port));
      await tester.pumpAndSettle();

      await tapSpeedDialAction(tester, const Key('import-source-button'));
      await _settleAsync(tester);

      // Queue an edit whose disk write stays in flight while user navigates back and clears history.
      final writeStarted = Completer<void>();
      final writeGate = Completer<void>();
      port
        ..writeIndexStarted = writeStarted
        ..nextWriteIndexCompleter = writeGate;

      await tester.tap(find.text('Edit & Channels'));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byKey(const Key('edit-title-field')),
        'In-Flight Edit',
      );
      await tester.pump(const Duration(milliseconds: 350));
      expect(writeStarted.isCompleted, isTrue);

      await tester.tap(find.byTooltip('Back to Start'));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('clear-history-button')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('confirm-clear-history-button')));
      await tester.pump();

      // Release the in-flight edit write -> Clear History must run AFTER it.
      writeGate.complete();
      await tester.pumpAndSettle();

      expect(port.clearedAllFiles, isTrue);
      expect(port.recentSessionsIndexJson, isNull);
      expect(port.cachedSessionFiles, isEmpty);
    },
  );

  testWidgets(
    'Rapid text edits debounce into a single disk write and flush on close',
    (tester) async {
      final port = _RecentSessionsFakePort(
        nextPickedFile: PickedSourceFile(
          fileName: 'morning_tempo.gpx',
          bytes: _utf8(_runGpx),
        ),
      );

      await tester.pumpWidget(GpxLabApp(platformIoPort: port));
      await tester.pumpAndSettle();

      await tapSpeedDialAction(tester, const Key('import-source-button'));
      await _settleAsync(tester);
      final writesAfterImport = port.writeIndexCalls;

      await tester.tap(find.text('Edit & Channels'));
      await tester.pumpAndSettle();

      // Rapid keystrokes within the 300 ms debounce window must coalesce.
      final titleField = find.byKey(const Key('edit-title-field'));
      await tester.enterText(titleField, 'T');
      await tester.pump(const Duration(milliseconds: 50));
      await tester.enterText(titleField, 'Te');
      await tester.pump(const Duration(milliseconds: 50));
      await tester.enterText(titleField, 'Tempo Debounced');
      await tester.pump(const Duration(milliseconds: 50));

      expect(port.writeIndexCalls, writesAfterImport);

      // After debounce window elapses, exactly one write persists the latest value.
      await tester.pump(const Duration(milliseconds: 350));
      await tester.pumpAndSettle();
      expect(port.writeIndexCalls, writesAfterImport + 1);
      expect(
        CoreEngine.decodeRecentSessions(port.recentSessionsIndexJson!)
            .single
            .title,
        'Tempo Debounced',
      );

      // Typing again and immediately tapping Back within the 300 ms window must
      // flush the edit before clearing _activeSessionId without throwing.
      await tester.enterText(titleField, 'Flushed On Close');
      await tester.pump(const Duration(milliseconds: 50));
      expect(port.writeIndexCalls, writesAfterImport + 1);

      await tester.tap(find.byTooltip('Back to Start'));
      await tester.pumpAndSettle();

      expect(tester.takeException(), isNull);
      expect(port.writeIndexCalls, writesAfterImport + 2);
      expect(find.text('Flushed On Close'), findsOneWidget);
      expect(
        CoreEngine.decodeRecentSessions(port.recentSessionsIndexJson!)
            .single
            .title,
        'Flushed On Close',
      );

      // Re-open, type, and unmount the entire app tree within 300 ms:
      // dispose() must cancel the timer without calling setState during lock.
      await tester.tap(find.text('Flushed On Close'));
      await _settleAsync(tester);
      await tester.tap(find.text('Edit & Channels'));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byKey(const Key('edit-title-field')),
        'Unmounted Pending',
      );
      await tester.pump(const Duration(milliseconds: 50));

      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    },
  );
}
