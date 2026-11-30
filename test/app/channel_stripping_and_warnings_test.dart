import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gpx_lab/app/gpx_lab_app.dart';
import 'package:gpx_lab/core/core_engine.dart';
import 'package:gpx_lab/port/platform_io_port.dart';

import 'test_helpers.dart';

class _InMemoryPlatformIoPort
    with InMemoryRecentSessionsPortMixin
    implements PlatformIoPort {
  _InMemoryPlatformIoPort({this.nextPickedFile});

  PickedSourceFile? nextPickedFile;
  String? lastSavedFileName;
  Uint8List? lastSavedBytes;

  @override
  Future<PickedSourceFile?> pickSourceFile() async => nextPickedFile;

  @override
  Future<List<PickedSourceFile>> pickMultipleSourceFiles() async => const [];

  @override
  Future<bool> saveExportFile({
    required String suggestedFileName,
    required Uint8List bytes,
  }) async {
    lastSavedFileName = suggestedFileName;
    lastSavedBytes = bytes;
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
}

Uint8List _utf8(String s) => Uint8List.fromList(utf8.encode(s));

const _richTcx = '''<?xml version="1.0" encoding="UTF-8"?>
<TrainingCenterDatabase
  xmlns="http://www.garmin.com/xmlschemas/TrainingCenterDatabase/v2"
  xmlns:xsi="http://www.w3.org/2001/XMLSchema-instance"
  xmlns:ns3="http://www.garmin.com/xmlschemas/ActivityExtension/v2">
  <Activities>
    <Activity Sport="Running">
      <Id>2026-11-20T06:00:00Z</Id>
      <Lap StartTime="2026-11-20T06:00:00Z">
        <TotalTimeSeconds>300.000</TotalTimeSeconds>
        <DistanceMeters>500.00</DistanceMeters>
        <Calories>150</Calories>
        <AverageHeartRateBpm><Value>145</Value></AverageHeartRateBpm>
        <MaximumHeartRateBpm><Value>155</Value></MaximumHeartRateBpm>
        <Track>
          <Trackpoint>
            <Time>2026-11-20T06:00:00Z</Time>
            <Position>
              <LatitudeDegrees>14.600000</LatitudeDegrees>
              <LongitudeDegrees>120.984000</LongitudeDegrees>
            </Position>
            <AltitudeMeters>10.0</AltitudeMeters>
            <DistanceMeters>0.00</DistanceMeters>
            <HeartRateBpm><Value>140</Value></HeartRateBpm>
          </Trackpoint>
          <Trackpoint>
            <Time>2026-11-20T06:05:00Z</Time>
            <Position>
              <LatitudeDegrees>14.604500</LatitudeDegrees>
              <LongitudeDegrees>120.984000</LongitudeDegrees>
            </Position>
            <AltitudeMeters>25.0</AltitudeMeters>
            <DistanceMeters>500.00</DistanceMeters>
            <HeartRateBpm><Value>155</Value></HeartRateBpm>
          </Trackpoint>
        </Track>
      </Lap>
      <Lap StartTime="2026-11-20T06:05:00Z">
        <TotalTimeSeconds>300.000</TotalTimeSeconds>
        <DistanceMeters>500.00</DistanceMeters>
        <Calories>160</Calories>
        <AverageHeartRateBpm><Value>160</Value></AverageHeartRateBpm>
        <MaximumHeartRateBpm><Value>165</Value></MaximumHeartRateBpm>
        <Track>
          <Trackpoint>
            <Time>2026-11-20T06:10:00Z</Time>
            <Position>
              <LatitudeDegrees>14.609000</LatitudeDegrees>
              <LongitudeDegrees>120.984000</LongitudeDegrees>
            </Position>
            <AltitudeMeters>30.0</AltitudeMeters>
            <DistanceMeters>1000.00</DistanceMeters>
            <HeartRateBpm><Value>165</Value></HeartRateBpm>
          </Trackpoint>
        </Track>
      </Lap>
      <Notes>Morning Tempo</Notes>
      <Creator xsi:type="Device_t">
        <Name>Garmin Forerunner 965</Name>
      </Creator>
    </Activity>
  </Activities>
</TrainingCenterDatabase>''';

Future<void> _importRichTcx(
  WidgetTester tester,
  _InMemoryPlatformIoPort port,
) async {
  await tester.pumpWidget(GpxLabApp(platformIoPort: port));
  await tapSpeedDialAction(tester, const Key('import-source-button'));
  await tester.pump();
  await tester.runAsync(
    () => Future<void>.delayed(const Duration(milliseconds: 100)),
  );
  await tester.pumpAndSettle();
}

void main() {
  testWidgets(
    'Edit & Channels shows all 9 toggles, Device Info note, GPS-stripped GPX blocking, and Export warnings',
    (tester) async {
      final port = _InMemoryPlatformIoPort(
        nextPickedFile: PickedSourceFile(
          fileName: 'morning_tempo.tcx',
          bytes: _utf8(_richTcx),
        ),
      );

      await _importRichTcx(tester, port);

      // Navigate to Edit & Channels
      await tester.tap(find.text('Edit & Channels'));
      await tester.pumpAndSettle();

      final editScrollable = find
          .descendant(
            of: find.byKey(const Key('edit-tab-list')),
            matching: find.byType(Scrollable),
          )
          .first;

      // Editable Calories & Device / Creator Info fields replace toggles
      expect(find.byKey(const Key('channel-toggle-calories')), findsNothing);
      expect(find.byKey(const Key('channel-toggle-deviceInfo')), findsNothing);
      await tester.scrollUntilVisible(
        find.byKey(const Key('edit-calories-field')),
        200.0,
        scrollable: editScrollable,
      );
      expect(find.byKey(const Key('edit-calories-field')), findsOneWidget);
      await tester.scrollUntilVisible(
        find.byKey(const Key('edit-device-info-field')),
        200.0,
        scrollable: editScrollable,
      );
      expect(find.byKey(const Key('edit-device-info-field')), findsOneWidget);

      // Present channels & Laps are visible at the top
      for (final channel in [
        StrippableChannel.heartRate,
        StrippableChannel.gps,
        StrippableChannel.elevation,
        StrippableChannel.laps,
      ]) {
        final toggleFinder = find.byKey(Key('channel-toggle-${channel.name}'));
        await tester.scrollUntilVisible(
          toggleFinder,
          200.0,
          scrollable: editScrollable,
        );
        expect(toggleFinder, findsOneWidget);
      }

      // Absent sensor channels (cadence, power, temperature) are collapsed under "Not in this Source File"
      final absentSection = find.byKey(const Key('absent-channels-section'));
      await tester.scrollUntilVisible(
        absentSection,
        200.0,
        scrollable: editScrollable,
      );
      expect(absentSection, findsOneWidget);
      expect(find.text('Not in this Source File'), findsOneWidget);
      expect(find.byKey(const Key('channel-toggle-cadence')), findsNothing);
      expect(find.byKey(const Key('channel-toggle-power')), findsNothing);
      await tester.tap(absentSection);
      await tester.pumpAndSettle();
      expect(find.textContaining('Channel Blending'), findsOneWidget);
      await tester.scrollUntilVisible(
        find.byKey(const Key('channel-toggle-temperature')),
        200.0,
        scrollable: editScrollable,
      );
      expect(find.byKey(const Key('channel-toggle-cadence')), findsOneWidget);
      expect(find.byKey(const Key('channel-toggle-power')), findsOneWidget);
      expect(find.byKey(const Key('channel-toggle-temperature')), findsOneWidget);

      // Scroll back up to sport dropdown
      final sportDropdown = find.byKey(const Key('edit-sport-dropdown'));
      await tester.scrollUntilVisible(
        sportDropdown,
        -200.0,
        scrollable: editScrollable,
      );
      await tester.pumpAndSettle();
      await tester.tap(sportDropdown);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Hiking').last);
      await tester.pumpAndSettle();

      // Override Device / Creator Info -> Overview reflects updated value, then Clear -> Strava note appears
      final deviceField = find.byKey(const Key('edit-device-info-field'));
      await tester.scrollUntilVisible(
        deviceField,
        200.0,
        scrollable: editScrollable,
      );
      await tester.enterText(deviceField, 'Garmin Edge 840');
      await tester.pumpAndSettle();
      await tester.tap(find.text('Overview'));
      await tester.pumpAndSettle();
      expect(find.text('Garmin Edge 840'), findsOneWidget);

      await tester.tap(find.text('Edit & Channels'));
      await tester.pumpAndSettle();
      final clearDeviceBtn = find.byKey(const Key('clear-device-info-button'));
      await tester.scrollUntilVisible(
        clearDeviceBtn,
        200.0,
        scrollable: editScrollable,
      );
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('device-info-strip-note')), findsNothing);
      await tester.tap(clearDeviceBtn);
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('device-info-strip-note')), findsOneWidget);
      expect(find.textContaining('elevation correction'), findsOneWidget);

      // Edit Calories -> Overview reflects updated value, Clear removes it
      final caloriesField = find.byKey(const Key('edit-calories-field'));
      await tester.scrollUntilVisible(
        caloriesField,
        -200.0,
        scrollable: editScrollable,
      );
      await tester.enterText(caloriesField, '515');
      await tester.pumpAndSettle();
      await tester.tap(find.text('Overview'));
      await tester.pumpAndSettle();
      expect(find.text('515 kcal'), findsOneWidget);

      await tester.tap(find.text('Edit & Channels'));
      await tester.pumpAndSettle();
      final clearCaloriesBtn = find.byKey(const Key('clear-calories-button'));
      await tester.scrollUntilVisible(
        clearCaloriesBtn,
        200.0,
        scrollable: editScrollable,
      );
      await tester.tap(clearCaloriesBtn);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Overview'));
      await tester.pumpAndSettle();
      expect(find.text('515 kcal'), findsNothing);

      await tester.tap(find.text('Edit & Channels'));
      await tester.pumpAndSettle();

      // Strip Heart Rate and GPS Position
      for (final ch in [StrippableChannel.heartRate, StrippableChannel.gps]) {
        final finder = find.byKey(Key('channel-toggle-${ch.name}'));
        await tester.scrollUntilVisible(
          finder,
          200.0,
          scrollable: editScrollable,
        );
        await tester.pumpAndSettle();
        await tester.tap(finder);
        await tester.pumpAndSettle();
      }

      // Navigate to Export tab and select TCX
      await tester.tap(find.text('Export'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('TCX'));
      await tester.pumpAndSettle();

      // TCX shows Strava title warning + sport narrowing warning
      final exportScrollable = find
          .descendant(
            of: find.byKey(const Key('export-tab-list')),
            matching: find.byType(Scrollable),
          )
          .first;
      final tcxTitleWarning = find.byKey(
        Key('export-warning-${ExportWarningCode.stravaIgnoresManualUploadTitle.name}'),
      );
      await tester.scrollUntilVisible(
        tcxTitleWarning,
        200.0,
        scrollable: exportScrollable,
      );
      expect(tcxTitleWarning, findsOneWidget);
      final tcxSportWarning = find.byKey(
        Key('export-warning-${ExportWarningCode.tcxNarrowsSportCategory.name}'),
      );
      await tester.scrollUntilVisible(
        tcxSportWarning,
        200.0,
        scrollable: exportScrollable,
      );
      expect(tcxSportWarning, findsOneWidget);

      // Switch to GPX -> Save GPX & Share GPX are disabled and blocking warning is shown
      await tester.scrollUntilVisible(
        find.text('GPX'),
        -200.0,
        scrollable: exportScrollable,
      );
      await tester.tap(find.text('GPX'));
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('export-blocking-warning')), findsOneWidget);
      final saveGpxButton = tester.widget<ButtonStyleButton>(
        find.widgetWithText(FilledButton, 'Save GPX'),
      );
      final shareGpxButton = tester.widget<ButtonStyleButton>(
        find.widgetWithText(OutlinedButton, 'Share GPX'),
      );
      expect(saveGpxButton.onPressed, isNull);
      expect(shareGpxButton.onPressed, isNull);

      // Switch to FIT -> Save FIT is enabled and exports mapless, HR-free, device-free FIT
      await tester.tap(find.text('FIT'));
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('export-blocking-warning')), findsNothing);
      final fitTitleWarning = find.byKey(
        Key('export-warning-${ExportWarningCode.stravaIgnoresManualUploadTitle.name}'),
      );
      await tester.scrollUntilVisible(
        fitTitleWarning,
        200.0,
        scrollable: exportScrollable,
      );
      expect(fitTitleWarning, findsOneWidget);

      final saveFitBtn = find.text('Save FIT');
      await tester.scrollUntilVisible(
        saveFitBtn,
        -200.0,
        scrollable: exportScrollable,
      );
      await tester.tap(saveFitBtn);
      await tester.pump();
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 100)),
      );
      await tester.pumpAndSettle();

      expect(port.lastSavedBytes, isNotNull);
      final exportedFit = CoreEngine.parseFit(port.lastSavedBytes!);
      expect(exportedFit.activity.deviceInfo, isNull);
      expect(exportedFit.summary.avgHeartRateBpm, isNull);
      expect(exportedFit.activity.trackpoints.first.latitude, isNull);
      expect(
        exportedFit.activity.trackpoints.last.cumulativeDistanceMeters,
        closeTo(1000.0, 0.5),
      );
    },
  );

  testWidgets(
    'Edit & Channels allows adding Calories and Device / Creator Info when absent from Source File',
    (tester) async {
      const bareGpx = '''<?xml version="1.0" encoding="UTF-8"?>
<gpx version="1.1" xmlns="http://www.topografix.com/GPX/1/1">
  <trk>
    <name>Bare Walk</name>
    <trkseg>
      <trkpt lat="14.600000" lon="120.984000"><time>2026-11-20T06:00:00Z</time></trkpt>
      <trkpt lat="14.601000" lon="120.984000"><time>2026-11-20T06:02:00Z</time></trkpt>
    </trkseg>
  </trk>
</gpx>''';

      final port = _InMemoryPlatformIoPort(
        nextPickedFile: PickedSourceFile(
          fileName: 'bare_walk.gpx',
          bytes: _utf8(bareGpx),
        ),
      );

      await _importRichTcx(tester, port);

      await tester.tap(find.text('Edit & Channels'));
      await tester.pumpAndSettle();

      final editScrollable = find
          .descendant(
            of: find.byKey(const Key('edit-tab-list')),
            matching: find.byType(Scrollable),
          )
          .first;

      final caloriesField = find.byKey(const Key('edit-calories-field'));
      await tester.scrollUntilVisible(
        caloriesField,
        200.0,
        scrollable: editScrollable,
      );
      // Invalid / non-finite / decimal calories input shows inline error without throwing
      for (final invalid in ['Infinity', 'NaN', '-5', '12.6', 'abc']) {
        await tester.enterText(caloriesField, invalid);
        await tester.pumpAndSettle();
        expect(find.text('Enter a whole number (0 or greater)'), findsOneWidget);
      }

      // While Calories is invalid, Export disables Save/Share with a blocking notice
      await tester.tap(find.text('Export'));
      await tester.pumpAndSettle();
      expect(
        find.byKey(const Key('export-invalid-calories-warning')),
        findsOneWidget,
      );
      expect(
        tester
            .widget<ButtonStyleButton>(
              find.widgetWithText(FilledButton, 'Save FIT'),
            )
            .onPressed,
        isNull,
      );
      expect(
        tester
            .widget<ButtonStyleButton>(
              find.widgetWithText(OutlinedButton, 'Share FIT'),
            )
            .onPressed,
        isNull,
      );

      await tester.tap(find.text('Edit & Channels'));
      await tester.pumpAndSettle();
      await tester.enterText(caloriesField, '280');
      await tester.pumpAndSettle();
      expect(find.text('Enter a whole number (0 or greater)'), findsNothing);

      final deviceField = find.byKey(const Key('edit-device-info-field'));
      await tester.scrollUntilVisible(
        deviceField,
        200.0,
        scrollable: editScrollable,
      );
      expect(find.byKey(const Key('device-info-strip-note')), findsNothing);
      await tester.enterText(deviceField, 'Apple Watch Ultra');
      await tester.pumpAndSettle();

      // Clearing newly typed Device Info when Source File had none does not show Strava strip note
      await tester.tap(find.byKey(const Key('clear-device-info-button')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('device-info-strip-note')), findsNothing);

      await tester.enterText(deviceField, 'Apple Watch Ultra');
      await tester.pumpAndSettle();

      // Overview reflects added Calories and Device / Creator Info
      await tester.tap(find.text('Overview'));
      await tester.pumpAndSettle();
      expect(find.text('280 kcal'), findsOneWidget);
      expect(find.text('Apple Watch Ultra'), findsOneWidget);

      // Export FIT preserves added Calories and Device / Creator Info
      await tester.tap(find.text('Export'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Save FIT'));
      await tester.pump();
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 100)),
      );
      await tester.pumpAndSettle();

      expect(port.lastSavedBytes, isNotNull);
      final exportedFit = CoreEngine.parseFit(port.lastSavedBytes!);
      expect(exportedFit.activity.calories, 280);
      expect(exportedFit.activity.deviceInfo, 'Apple Watch Ultra');
    },
  );
}
