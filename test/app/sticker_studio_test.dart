import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gpx_lab/app/activity_sticker_style.dart';
import 'package:gpx_lab/app/gpx_lab_app.dart';
import 'package:gpx_lab/app/sticker_studio_screen.dart';
import 'package:gpx_lab/core/core_engine.dart';
import 'package:gpx_lab/port/auth_port.dart';
import 'package:gpx_lab/port/platform_io_port.dart';

import 'test_helpers.dart';

class _StickerStudioFakePort
    with InMemoryRecentSessionsPortMixin
    implements PlatformIoPort {
  _StickerStudioFakePort({this.nextPickedFile});

  PickedSourceFile? nextPickedFile;
  final Map<String, Uint8List> savedExportFiles = <String, Uint8List>{};
  Completer<ImageSaveResult>? nextSaveCompleter;
  Completer<void>? saveStarted;
  Object? nextSaveError;
  Object? nextCopyError;
  Object? nextShareError;
  Completer<void>? nextShareCompleter;

  @override
  Future<PickedSourceFile?> pickSourceFile() async => nextPickedFile;

  @override
  Future<List<PickedSourceFile>> pickMultipleSourceFiles() async => const [];

  @override
  Future<bool> saveExportFile({
    required String suggestedFileName,
    required Uint8List bytes,
  }) async {
    savedExportFiles[suggestedFileName] = bytes;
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
  Future<ImageSaveResult> saveImageToGallery({
    required String fileName,
    required Uint8List pngBytes,
  }) async {
    savedImages.add((fileName: fileName, pngBytes: pngBytes));
    final started = saveStarted;
    if (started != null && !started.isCompleted) {
      started.complete();
    }
    final error = nextSaveError;
    if (error != null) {
      nextSaveError = null;
      throw error;
    }
    final completer = nextSaveCompleter;
    if (completer != null) {
      nextSaveCompleter = null;
      return completer.future;
    }
    return nextImageSaveResult;
  }

  @override
  Future<ImageClipboardResult> copyImageToClipboard({
    required Uint8List pngBytes,
    required String fileName,
  }) async {
    final error = nextCopyError;
    if (error != null) {
      nextCopyError = null;
      throw error;
    }
    return super.copyImageToClipboard(pngBytes: pngBytes, fileName: fileName);
  }

  @override
  Future<void> shareImageFile({
    required String fileName,
    required Uint8List pngBytes,
  }) async {
    final error = nextShareError;
    if (error != null) {
      nextShareError = null;
      throw error;
    }
    final completer = nextShareCompleter;
    if (completer != null) {
      nextShareCompleter = null;
      return completer.future;
    }
    return super.shareImageFile(fileName: fileName, pngBytes: pngBytes);
  }
}

class _TestAuthPort implements AuthPort {
  _TestAuthPort({
    required this.isHistoryGatingActive,
    AuthState initialState = const AuthState.guest(),
  }) : _currentState = initialState;

  @override
  final bool isHistoryGatingActive;

  AuthState _currentState;
  final StreamController<AuthState> _controller =
      StreamController<AuthState>.broadcast();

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
    _currentState = const AuthState.guest();
    _controller.add(_currentState);
  }
}

Uint8List _utf8(String s) => Uint8List.fromList(utf8.encode(s));

// ~2.2 km route in Manila so Pace Splits and GPS route templates are eligible.
const _gpsNoHrGpx = '''<?xml version="1.0" encoding="UTF-8"?>
<gpx version="1.1" creator="TestWatch"
  xmlns="http://www.topografix.com/GPX/1/1">
  <trk>
    <name>Morning Canal Loop</name>
    <type>running</type>
    <trkseg>
      <trkpt lat="14.600000" lon="120.984000">
        <ele>10.0</ele>
        <time>2026-11-18T05:55:00Z</time>
      </trkpt>
      <trkpt lat="14.610000" lon="120.984000">
        <ele>22.0</ele>
        <time>2026-11-18T06:01:00Z</time>
      </trkpt>
      <trkpt lat="14.620000" lon="120.988000">
        <ele>35.0</ele>
        <time>2026-11-18T06:07:30Z</time>
      </trkpt>
    </trkseg>
  </trk>
</gpx>''';

const _gpsWithHrGpx = '''<?xml version="1.0" encoding="UTF-8"?>
<gpx version="1.1" creator="TestWatch"
  xmlns="http://www.topografix.com/GPX/1/1"
  xmlns:gpxtpx="http://www.garmin.com/xmlschemas/TrackPointExtension/v1">
  <trk>
    <name>Tempo With HR</name>
    <type>running</type>
    <trkseg>
      <trkpt lat="14.600000" lon="120.984000">
        <ele>10.0</ele>
        <time>2026-11-19T06:00:00Z</time>
        <extensions>
          <gpxtpx:TrackPointExtension>
            <gpxtpx:hr>152</gpxtpx:hr>
          </gpxtpx:TrackPointExtension>
        </extensions>
      </trkpt>
      <trkpt lat="14.610000" lon="120.985000">
        <ele>24.0</ele>
        <time>2026-11-19T06:05:30Z</time>
        <extensions>
          <gpxtpx:TrackPointExtension>
            <gpxtpx:hr>166</gpxtpx:hr>
          </gpxtpx:TrackPointExtension>
        </extensions>
      </trkpt>
    </trkseg>
  </trk>
</gpx>''';

// Indoor treadmill TCX with distance and duration but zero GPS coordinates.
const _indoorNoGpsTcx = '''<?xml version="1.0" encoding="UTF-8"?>
<TrainingCenterDatabase xmlns="http://www.garmin.com/xmlschemas/TrainingCenterDatabase/v2">
  <Activities>
    <Activity Sport="Running">
      <Id>2026-11-20T07:00:00Z</Id>
      <Lap StartTime="2026-11-20T07:00:00Z">
        <TotalTimeSeconds>1200</TotalTimeSeconds>
        <DistanceMeters>3200</DistanceMeters>
        <Calories>240</Calories>
        <Track>
          <Trackpoint>
            <Time>2026-11-20T07:00:00Z</Time>
            <DistanceMeters>0</DistanceMeters>
          </Trackpoint>
          <Trackpoint>
            <Time>2026-11-20T07:10:00Z</Time>
            <DistanceMeters>1600</DistanceMeters>
          </Trackpoint>
          <Trackpoint>
            <Time>2026-11-20T07:20:00Z</Time>
            <DistanceMeters>3200</DistanceMeters>
          </Trackpoint>
        </Track>
      </Lap>
    </Activity>
  </Activities>
</TrainingCenterDatabase>''';

Future<void> _settleAsyncWork(WidgetTester tester, {int delayMs = 150}) async {
  await tester.pump();
  await tester.runAsync(
    () => Future<void>.delayed(Duration(milliseconds: delayMs)),
  );
  await tester.pumpAndSettle();
}

Future<void> _importViaSpeedDial(
  WidgetTester tester,
  _StickerStudioFakePort port, {
  AuthPort? authPort,
  Key? appKey,
}) async {
  await tester.pumpWidget(
    GpxLabApp(
      key: appKey,
      platformIoPort: port,
      authPort: authPort,
    ),
  );
  await tester.pumpAndSettle();
  await tapSpeedDialAction(tester, const Key('import-source-button'));
  await _settleAsyncWork(tester);
}

Future<void> _openStickerStudioFromExportTab(WidgetTester tester) async {
  await tester.tap(find.text('Export'));
  await tester.pumpAndSettle();
  final openButton = find.byKey(const Key('open-sticker-studio-button'));
  await tester.scrollUntilVisible(
    openButton,
    200,
    scrollable: find
        .descendant(
          of: find.byKey(const Key('export-tab-list')),
          matching: find.byType(Scrollable),
        )
        .first,
  );
  await tester.pumpAndSettle();
  await tester.tap(openButton);
  await tester.pumpAndSettle();
}

Future<void> _waitForCompleter(
  WidgetTester tester,
  Completer<void> completer,
) async {
  for (var i = 0; i < 40 && !completer.isCompleted; i++) {
    await tester.pump();
    if (completer.isCompleted) break;
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 25)),
    );
  }
  expect(completer.isCompleted, isTrue);
}

void main() {
  testWidgets(
    'opens Sticker Studio from Export tab in Guest Mode and reflects live overrides',
    (tester) async {
      final port = _StickerStudioFakePort(
        nextPickedFile: PickedSourceFile(
          fileName: 'canal.gpx',
          bytes: _utf8(_gpsNoHrGpx),
        ),
      );
      final authPort = _TestAuthPort(
        isHistoryGatingActive: true,
        initialState: const AuthState.guest(),
      );
      addTearDown(authPort.dispose);

      await _importViaSpeedDial(tester, port, authPort: authPort);

      // Overview app bar must NOT have a Sticker Studio action button.
      final appBar = tester.widget<AppBar>(find.byType(AppBar));
      expect(appBar.actions?.length ?? 0, 1);
      expect(find.byKey(const Key('open-sticker-studio-button')), findsNothing);

      // Edit title, distance override, and calories in Edit & Channels.
      await tester.tap(find.text('Edit & Channels'));
      await tester.pumpAndSettle();

      await tester.enterText(
        find.byKey(const Key('edit-title-field')),
        'Sunrise Tempo',
      );
      await tester.enterText(
        find.byKey(const Key('edit-distance-override-field')),
        '10.00',
      );
      await tester.scrollUntilVisible(
        find.byKey(const Key('edit-calories-field')),
        300,
        scrollable: find
            .descendant(
              of: find.byKey(const Key('edit-tab-list')),
              matching: find.byType(Scrollable),
            )
            .first,
      );
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byKey(const Key('edit-calories-field')),
        '640',
      );
      await tester.pumpAndSettle();

      // Switch to Export tab; Create Activity Stickers remains enabled even on KML.
      await tester.tap(find.text('Export'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('KML'));
      await tester.pumpAndSettle();

      final openButton = find.byKey(const Key('open-sticker-studio-button'));
      await tester.scrollUntilVisible(
        openButton,
        200,
        scrollable: find
            .descendant(
              of: find.byKey(const Key('export-tab-list')),
              matching: find.byType(Scrollable),
            )
            .first,
      );
      await tester.pumpAndSettle();
      expect(
        tester.widget<ButtonStyleButton>(openButton).onPressed,
        isNotNull,
      );

      await tester.tap(openButton);
      await tester.pumpAndSettle();

      for (final template in ActivityStickerTemplate.values) {
        expect(
          find.byKey(Key('sticker-card-${template.name}')),
          findsOneWidget,
        );
      }

      // Edited distance, calories, and title reflect on the sticker views.
      expect(find.text('10.00 km'), findsWidgets);
      expect(find.text('640 Cal'), findsWidgets);
      expect(find.textContaining('SUNRISE TEMPO'), findsWidgets);
    },
  );

  testWidgets(
    'opens Sticker Studio from Activity History for signed-in Account',
    (tester) async {
      final port = _StickerStudioFakePort(
        nextPickedFile: PickedSourceFile(
          fileName: 'hr_run.gpx',
          bytes: _utf8(_gpsWithHrGpx),
        ),
      );
      final authPort = _TestAuthPort(
        isHistoryGatingActive: true,
        initialState: const AuthState.signedIn(
          AuthAccount(
            id: 'acct-1',
            displayName: 'Runner One',
            email: 'runner@example.com',
          ),
        ),
      );
      addTearDown(authPort.dispose);

      await _importViaSpeedDial(tester, port, authPort: authPort);

      await tester.tap(find.text('Edit & Channels'));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byKey(const Key('edit-title-field')),
        'History Tempo Run',
      );
      await tester.pumpAndSettle();

      // Return to Start screen so the session is reopened from Activity History.
      await tester.tap(find.byTooltip('Back to Start'));
      await _settleAsyncWork(tester);

      expect(find.text('Recent Activities'), findsOneWidget);
      await tester.tap(find.text('History Tempo Run'));
      await _settleAsyncWork(tester);

      await _openStickerStudioFromExportTab(tester);

      expect(find.textContaining('HISTORY TEMPO RUN'), findsWidgets);
      expect(find.text('159 bpm'), findsWidgets);
      for (final template in ActivityStickerTemplate.values) {
        expect(
          find.byKey(Key('sticker-card-${template.name}')),
          findsOneWidget,
        );
      }
    },
  );

  testWidgets(
    'persists dark/light ink mode, accent preset, and watermark toggle across app restarts',
    (tester) async {
      final port = _StickerStudioFakePort(
        nextPickedFile: PickedSourceFile(
          fileName: 'canal.gpx',
          bytes: _utf8(_gpsNoHrGpx),
        ),
      );

      await _importViaSpeedDial(
        tester,
        port,
        appKey: const ValueKey('app-session-1'),
      );
      await _openStickerStudioFromExportTab(tester);

      // Default appearance shows watermark and dark-background primary ink.
      expect(find.text('GPX LAB'), findsWidgets);
      final initialSwitch = tester.widget<Switch>(
        find.byKey(const Key('sticker-watermark-switch')),
      );
      expect(initialSwitch.value, isTrue);

      // Change ink mode -> lightBackground, accent -> orange, watermark -> off.
      await tester.tap(find.byKey(const Key('sticker-ink-light-button')));
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const Key('sticker-accent-orange')));
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const Key('sticker-watermark-switch')));
      await _settleAsyncWork(tester);

      expect(find.text('GPX LAB'), findsNothing);
      final updatedSwitch = tester.widget<Switch>(
        find.byKey(const Key('sticker-watermark-switch')),
      );
      expect(updatedSwitch.value, isFalse);

      // Pop back and rebuild a brand-new GpxLabApp using the same Port.
      await tester.pageBack();
      await tester.pumpAndSettle();

      await _importViaSpeedDial(
        tester,
        port,
        appKey: const ValueKey('app-session-2'),
      );
      await _openStickerStudioFromExportTab(tester);

      // All 3 persisted sticker appearance values must be restored.
      final restoredSwitch = tester.widget<Switch>(
        find.byKey(const Key('sticker-watermark-switch')),
      );
      expect(restoredSwitch.value, isFalse);
      expect(find.text('GPX LAB'), findsNothing);

      // Light ink mode renders primary ink as #0F172A.
      final metricText = tester.widget<Text>(find.textContaining(' km').first);
      expect(
        metricText.style?.color,
        ActivityStickerPalette.lightInkPrimary,
      );

      // Selected accent swatch orange stays active on orange preset.
      final decoded = CoreEngine.decodeAppPreferences(port.appPreferencesJson);
      expect(decoded.stickerInkMode, StickerInkMode.lightBackground);
      expect(decoded.stickerAccent, StickerAccentPreset.orange);
      expect(decoded.stickerShowWatermark, isFalse);
    },
  );

  testWidgets(
    'shows inline Manual Avg HR only when HR missing, validates bad input, and never mutates Export Files',
    (tester) async {
      final port = _StickerStudioFakePort(
        nextPickedFile: PickedSourceFile(
          fileName: 'no_hr.gpx',
          bytes: _utf8(_gpsNoHrGpx),
        ),
      );

      await _importViaSpeedDial(tester, port);
      await _openStickerStudioFromExportTab(tester);

      final hrField = find.byKey(const Key('sticker-manual-hr-field'));
      expect(hrField, findsOneWidget);

      for (final badValue in const ['0', '-5', '999', 'abc']) {
        await tester.enterText(hrField, badValue);
        await tester.pumpAndSettle();
        expect(find.text('Enter 30 to 250 bpm'), findsOneWidget);
        expect(find.text('Avg HR'), findsNothing);
      }

      await tester.enterText(hrField, '158');
      await tester.pumpAndSettle();
      expect(find.text('Enter 30 to 250 bpm'), findsNothing);
      expect(find.text('158 bpm'), findsWidgets);

      // Pop and reopen Sticker Studio in the same Workbench session -> manual HR persists in session state.
      await tester.pageBack();
      await tester.pumpAndSettle();
      await _openStickerStudioFromExportTab(tester);
      expect(
        tester.widget<TextField>(hrField).controller?.text,
        '158',
      );

      // Return to Export tab and export GPX, FIT, and TCX -> HR must stay absent.
      await tester.pageBack();
      await tester.pumpAndSettle();

      await tester.scrollUntilVisible(
        find.byKey(const Key('export-format-selector')),
        -200,
        scrollable: find
            .descendant(
              of: find.byKey(const Key('export-tab-list')),
              matching: find.byType(Scrollable),
            )
            .first,
      );
      await tester.pumpAndSettle();

      for (final formatLabel in const ['GPX', 'FIT', 'TCX']) {
        await tester.tap(find.text(formatLabel));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Save $formatLabel'));
        await _settleAsyncWork(tester);
      }

      final gpxEntry = port.savedExportFiles.entries
          .firstWhere((e) => e.key.endsWith('.gpx'));
      final fitEntry = port.savedExportFiles.entries
          .firstWhere((e) => e.key.endsWith('.fit'));
      final tcxEntry = port.savedExportFiles.entries
          .firstWhere((e) => e.key.endsWith('.tcx'));

      final reparsedGpx = CoreEngine.parseGpx(gpxEntry.value);
      final reparsedFit = CoreEngine.parseFit(fitEntry.value);
      final reparsedTcx = CoreEngine.parseTcx(tcxEntry.value);

      expect(
        reparsedGpx.activity.availableChannels.contains(Channel.heartRate),
        isFalse,
      );
      expect(reparsedGpx.summary.avgHeartRateBpm, isNull);
      expect(
        reparsedFit.activity.availableChannels.contains(Channel.heartRate),
        isFalse,
      );
      expect(reparsedFit.summary.avgHeartRateBpm, isNull);
      expect(
        reparsedTcx.activity.availableChannels.contains(Channel.heartRate),
        isFalse,
      );
      expect(reparsedTcx.summary.avgHeartRateBpm, isNull);

      // Activity with real HR must NOT render sticker-manual-hr-field.
      await tester.tap(find.byTooltip('Back to Start'));
      await _settleAsyncWork(tester);

      port.nextPickedFile = PickedSourceFile(
        fileName: 'with_hr.gpx',
        bytes: _utf8(_gpsWithHrGpx),
      );
      await tapSpeedDialAction(tester, const Key('import-source-button'));
      await _settleAsyncWork(tester);
      await _openStickerStudioFromExportTab(tester);

      expect(find.byKey(const Key('sticker-manual-hr-field')), findsNothing);
      expect(find.text('159 bpm'), findsWidgets);
    },
  );

  testWidgets(
    'auto-selects eligible template on GPS-less Activity and disables GPS-dependent cards with Requires GPS',
    (tester) async {
      final port = _StickerStudioFakePort(
        nextPickedFile: PickedSourceFile(
          fileName: 'treadmill.tcx',
          bytes: _utf8(_indoorNoGpsTcx),
        ),
      );

      await _importViaSpeedDial(tester, port);
      await _openStickerStudioFromExportTab(tester);

      expect(find.text('Requires GPS'), findsNWidgets(3));

      // Tapping a disabled GPS-only card must not switch selection or break actions.
      final disabledCard = find.byKey(
        Key('sticker-card-${ActivityStickerTemplate.routeThreeStatBar.name}'),
      );
      await tester.ensureVisible(disabledCard);
      await tester.pumpAndSettle();
      await tester.tap(disabledCard);
      await tester.pumpAndSettle();

      // Save, Copy, and Share remain enabled for the auto-selected eligible template.
      final copyButton = find.byKey(const Key('sticker-copy-button'));
      expect(
        tester.widget<ButtonStyleButton>(copyButton).onPressed,
        isNotNull,
      );

      await tester.tap(copyButton);
      await _settleAsyncWork(tester);

      expect(port.copiedImages, hasLength(1));
      expect(
        port.copiedImages.single.fileName,
        endsWith('_vertical_stack_route.png'),
      );
    },
  );

  testWidgets(
    'Save, Copy, and Share deliver valid transparent PNG bytes, guard double-tap, and report permission denial',
    (tester) async {
      final port = _StickerStudioFakePort(
        nextPickedFile: PickedSourceFile(
          fileName: 'canal.gpx',
          bytes: _utf8(_gpsNoHrGpx),
        ),
      );

      await _importViaSpeedDial(tester, port);
      await _openStickerStudioFromExportTab(tester);

      // Copy produces valid transparent PNG with zero checkerboard in exported bytes.
      await tester.tap(find.byKey(const Key('sticker-copy-button')));
      await _settleAsyncWork(tester);

      expect(port.copiedImages, hasLength(1));
      final copied = port.copiedImages.single;
      expect(copied.fileName, endsWith('.png'));
      expect(
        copied.pngBytes.sublist(0, 8),
        equals(<int>[0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A]),
      );

      final decoded = await tester.runAsync(() async {
        final codec = await ui.instantiateImageCodec(copied.pngBytes);
        final frame = await codec.getNextFrame();
        final image = frame.image;
        final rgba = await image.toByteData(format: ui.ImageByteFormat.rawRgba);
        final result = (
          width: image.width,
          height: image.height,
          bytes: rgba!.buffer.asUint8List(),
        );
        image.dispose();
        codec.dispose();
        return result;
      });
      expect(decoded, isNotNull);
      expect(decoded!.width, greaterThanOrEqualTo(900));
      // Transparent outer padding -> corner pixel alpha must be 0.
      expect(decoded.bytes[3], 0);
      final bottomRightAlpha =
          decoded.bytes[((decoded.height - 1) * decoded.width +
                      (decoded.width - 1)) *
                  4 +
              3];
      expect(bottomRightAlpha, 0);

      // Share delivers valid .png bytes.
      await tester.tap(find.byKey(const Key('sticker-share-button')));
      await _settleAsyncWork(tester);
      expect(port.sharedImages, hasLength(1));
      expect(port.sharedImages.single.fileName, endsWith('.png'));
      expect(
        port.sharedImages.single.pngBytes.sublist(0, 8),
        equals(<int>[0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A]),
      );

      // Permission denial displays SnackBar and re-enables buttons.
      port.nextImageSaveResult = const ImageSaveResult(
        status: ImageSaveStatus.permissionDenied,
      );
      await tester.tap(find.byKey(const Key('sticker-save-button')));
      await _settleAsyncWork(tester);

      expect(find.textContaining('permission denied'), findsOneWidget);
      expect(
        tester
            .widget<ButtonStyleButton>(
              find.byKey(const Key('sticker-save-button')),
            )
            .onPressed,
        isNotNull,
      );

      // Double-tap guard while Save is pending on a Completer.
      final saveCompleter = Completer<ImageSaveResult>();
      final saveStarted = Completer<void>();
      port.nextImageSaveResult = const ImageSaveResult(
        status: ImageSaveStatus.saved,
      );
      port.nextSaveCompleter = saveCompleter;
      port.saveStarted = saveStarted;

      final previousSavedCount = port.savedImages.length;
      await tester.tap(find.byKey(const Key('sticker-save-button')));
      await _waitForCompleter(tester, saveStarted);
      await tester.pump();

      // Buttons must be disabled while in flight.
      expect(
        tester
            .widget<ButtonStyleButton>(
              find.byKey(const Key('sticker-save-button')),
            )
            .onPressed,
        isNull,
      );
      expect(
        tester
            .widget<ButtonStyleButton>(
              find.byKey(const Key('sticker-copy-button')),
            )
            .onPressed,
        isNull,
      );
      expect(
        tester
            .widget<ButtonStyleButton>(
              find.byKey(const Key('sticker-share-button')),
            )
            .onPressed,
        isNull,
      );

      await tester.tap(
        find.byKey(const Key('sticker-save-button')),
        warnIfMissed: false,
      );
      await tester.tap(
        find.byKey(const Key('sticker-copy-button')),
        warnIfMissed: false,
      );
      await tester.tap(
        find.byKey(const Key('sticker-share-button')),
        warnIfMissed: false,
      );
      await tester.pump();

      expect(port.savedImages.length, previousSavedCount + 1);
      expect(port.copiedImages, hasLength(1));
      expect(port.sharedImages, hasLength(1));

      saveCompleter.complete(
        const ImageSaveResult(status: ImageSaveStatus.saved),
      );
      await _settleAsyncWork(tester);

      // Switching template updates the exported filename and rendered PNG.
      final heroCard = find.byKey(
        Key('sticker-card-${ActivityStickerTemplate.bigHeroMetric.name}'),
      );
      await tester.ensureVisible(heroCard);
      await tester.pumpAndSettle();
      await tester.tap(heroCard);
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const Key('sticker-copy-button')));
      await _settleAsyncWork(tester);
      expect(port.copiedImages, hasLength(2));
      expect(port.copiedImages.last.fileName, endsWith('_big_hero_metric.png'));

      // Unavailable gallery save result surfaces feedback without wedging UI.
      port.nextImageSaveResult = const ImageSaveResult(
        status: ImageSaveStatus.unavailable,
      );
      await tester.tap(find.byKey(const Key('sticker-save-button')));
      await _settleAsyncWork(tester);
      expect(find.textContaining('unavailable'), findsOneWidget);
      expect(
        tester
            .widget<ButtonStyleButton>(
              find.byKey(const Key('sticker-save-button')),
            )
            .onPressed,
        isNotNull,
      );
    },
  );

  testWidgets(
    'recovers and shows SnackBar when an image action throws, times out, or clipboard copy returns false',
    (tester) async {
      final port = _StickerStudioFakePort();
      final parsed = CoreEngine.parseGpx(_utf8(_gpsNoHrGpx));

      Future<void> pumpStudio({
        Duration actionTimeout = const Duration(seconds: 15),
      }) async {
        await tester.pumpWidget(
          MaterialApp(
            home: StickerStudioScreen(
              activity: parsed.activity,
              summary: parsed.summary,
              geometry: CoreEngine.buildDisplayGeometry(parsed.activity),
              unitSystem: UnitSystem.metric,
              platformIoPort: port,
              actionTimeout: actionTimeout,
              rasterizer: (_) async =>
                  Uint8List.fromList(const [0x89, 0x50, 0x4E, 0x47]),
            ),
          ),
        );
        await tester.pumpAndSettle();
      }

      void expectAllThreeButtonsEnabled() {
        for (final key in const [
          Key('sticker-save-button'),
          Key('sticker-copy-button'),
          Key('sticker-share-button'),
        ]) {
          expect(
            tester.widget<ButtonStyleButton>(find.byKey(key)).onPressed,
            isNotNull,
          );
        }
      }

      // 1. Image action throws an exception -> SnackBar error + all 3 buttons enabled.
      await pumpStudio();
      port.nextShareError = StateError('Share failed');
      await tester.tap(find.byKey(const Key('sticker-share-button')));
      await tester.pumpAndSettle();

      expect(find.byType(SnackBar), findsOneWidget);
      expect(
        find.text('Could not share Activity Sticker. Try again.'),
        findsOneWidget,
      );
      expectAllThreeButtonsEnabled();

      // 2. Image action times out against short actionTimeout -> SnackBar error + all 3 buttons enabled.
      await pumpStudio(actionTimeout: const Duration(milliseconds: 30));
      port.nextSaveCompleter = Completer<ImageSaveResult>();
      await tester.tap(find.byKey(const Key('sticker-save-button')));
      await tester.pump(const Duration(milliseconds: 50));
      await tester.pumpAndSettle();

      expect(find.byType(SnackBar), findsOneWidget);
      expect(
        find.text('Could not save Activity Sticker. Try again.'),
        findsOneWidget,
      );
      expectAllThreeButtonsEnabled();

      // 3. copyImageToClipboard returns ImageClipboardResult(copied: false) -> SnackBar error + all 3 buttons enabled.
      port.nextClipboardResult = const ImageClipboardResult(copied: false);
      await tester.tap(find.byKey(const Key('sticker-copy-button')));
      await tester.pumpAndSettle();

      expect(find.byType(SnackBar), findsOneWidget);
      expect(
        find.text('Could not copy Activity Sticker to clipboard.'),
        findsOneWidget,
      );
      expectAllThreeButtonsEnabled();
    },
  );
}
