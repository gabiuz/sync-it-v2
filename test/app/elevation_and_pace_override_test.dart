import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gpx_lab/app/activity_formatters.dart';
import 'package:gpx_lab/app/elevation_override_card.dart';
import 'package:gpx_lab/app/gpx_lab_app.dart';
import 'package:gpx_lab/app/pace_override_card.dart';
import 'package:gpx_lab/app/workbench_screen.dart';
import 'package:gpx_lab/core/core_engine.dart';
import 'package:gpx_lab/port/auth_port.dart';
import 'package:gpx_lab/port/platform_io_port.dart';
import 'package:xml/xml.dart';

import 'test_helpers.dart';

class _InMemoryPlatformIoPort
    with InMemoryRecentSessionsPortMixin
    implements PlatformIoPort {
  _InMemoryPlatformIoPort({
    this.nextPickedFile,
    this.healthAvailability = HealthPlatformAvailability.unavailable,
    this.biometricsPermission = HealthPermissionStatus.unavailable,
    this.biometricsPayload,
  });

  PickedSourceFile? nextPickedFile;
  HealthPlatformAvailability healthAvailability;
  HealthPermissionStatus biometricsPermission;
  HealthBiometricsPayload? biometricsPayload;
  String? lastSavedFileName;
  Uint8List? lastSavedBytes;

  @override
  Future<HealthPlatformAvailability> checkHealthAvailability() async =>
      healthAvailability;

  @override
  Future<HealthPermissionStatus> requestHealthBiometricsPermissions() async =>
      biometricsPermission;

  @override
  Future<HealthBiometricsPayload> readHealthBiometrics({
    required DateTime startTime,
    required DateTime endTime,
    Duration edgeTolerance = const Duration(seconds: 30),
  }) async =>
      biometricsPayload ??
      HealthBiometricsPayload(startTime: startTime, endTime: endTime);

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

class _InMemoryAuthPort implements AuthPort {
  _InMemoryAuthPort({
    required this.isHistoryGatingActive,
    AuthState initialState = const AuthState.guest(),
    this.signInAccount,
  }) : _currentState = initialState;

  @override
  final bool isHistoryGatingActive;

  final AuthAccount? signInAccount;
  AuthState _currentState;
  final StreamController<AuthState> _controller =
      StreamController<AuthState>.broadcast();

  Future<void> dispose() => _controller.close();

  @override
  AuthState get currentState => _currentState;

  @override
  Stream<AuthState> get authStateChanges => _controller.stream;

  @override
  Future<AuthSignInResult> signIn() async {
    final account = signInAccount;
    if (account == null) {
      return const AuthSignInResult(outcome: AuthSignInOutcome.unavailable);
    }
    _currentState = AuthState.signedIn(account);
    _controller.add(_currentState);
    return const AuthSignInResult(outcome: AuthSignInOutcome.signedIn);
  }

  @override
  Future<void> signOut() async {
    _currentState = const AuthState.guest();
    _controller.add(_currentState);
  }
}

Uint8List _utf8(String s) => Uint8List.fromList(utf8.encode(s));

const _elevationGain70Tcx = '''<?xml version="1.0" encoding="UTF-8"?>
<TrainingCenterDatabase xmlns="http://www.garmin.com/xmlschemas/TrainingCenterDatabase/v2">
  <Activities>
    <Activity Sport="Running">
      <Id>2026-11-20T06:00:00Z</Id>
      <Lap StartTime="2026-11-20T06:00:00Z">
        <TotalTimeSeconds>540.000</TotalTimeSeconds>
        <DistanceMeters>1500.00</DistanceMeters>
        <Track>
          <Trackpoint>
            <Time>2026-11-20T06:00:00Z</Time>
            <Position>
              <LatitudeDegrees>14.600000</LatitudeDegrees>
              <LongitudeDegrees>120.984000</LongitudeDegrees>
            </Position>
            <AltitudeMeters>100.0</AltitudeMeters>
            <DistanceMeters>0.00</DistanceMeters>
          </Trackpoint>
          <Trackpoint>
            <Time>2026-11-20T06:03:00Z</Time>
            <Position>
              <LatitudeDegrees>14.604497</LatitudeDegrees>
              <LongitudeDegrees>120.984000</LongitudeDegrees>
            </Position>
            <AltitudeMeters>140.0</AltitudeMeters>
            <DistanceMeters>500.00</DistanceMeters>
          </Trackpoint>
          <Trackpoint>
            <Time>2026-11-20T06:06:00Z</Time>
            <Position>
              <LatitudeDegrees>14.608993</LatitudeDegrees>
              <LongitudeDegrees>120.984000</LongitudeDegrees>
            </Position>
            <AltitudeMeters>120.0</AltitudeMeters>
            <DistanceMeters>1000.00</DistanceMeters>
          </Trackpoint>
          <Trackpoint>
            <Time>2026-11-20T06:09:00Z</Time>
            <Position>
              <LatitudeDegrees>14.613490</LatitudeDegrees>
              <LongitudeDegrees>120.984000</LongitudeDegrees>
            </Position>
            <AltitudeMeters>150.0</AltitudeMeters>
            <DistanceMeters>1500.00</DistanceMeters>
          </Trackpoint>
        </Track>
      </Lap>
    </Activity>
  </Activities>
</TrainingCenterDatabase>''';

const _missingElevationGpx = '''<?xml version="1.0" encoding="UTF-8"?>
<gpx version="1.1" creator="FlatGPS"
  xmlns="http://www.topografix.com/GPX/1/1">
  <trk>
    <name>Flat Run</name>
    <type>running</type>
    <trkseg>
      <trkpt lat="14.600000" lon="120.984000">
        <time>2026-11-20T06:00:00Z</time>
      </trkpt>
      <trkpt lat="14.604497" lon="120.984000">
        <time>2026-11-20T06:03:00Z</time>
      </trkpt>
      <trkpt lat="14.608993" lon="120.984000">
        <time>2026-11-20T06:06:00Z</time>
      </trkpt>
    </trkseg>
  </trk>
</gpx>''';

const _twoLap2500mTcx = '''<?xml version="1.0" encoding="UTF-8"?>
<TrainingCenterDatabase xmlns="http://www.garmin.com/xmlschemas/TrainingCenterDatabase/v2">
  <Activities>
    <Activity Sport="Running">
      <Id>2026-11-20T06:00:00Z</Id>
      <Lap StartTime="2026-11-20T06:00:00Z">
        <TotalTimeSeconds>360.000</TotalTimeSeconds>
        <DistanceMeters>1000.00</DistanceMeters>
        <Track>
          <Trackpoint>
            <Time>2026-11-20T06:00:00Z</Time>
            <Position>
              <LatitudeDegrees>14.600000</LatitudeDegrees>
              <LongitudeDegrees>120.984000</LongitudeDegrees>
            </Position>
            <AltitudeMeters>10.0</AltitudeMeters>
            <DistanceMeters>0.00</DistanceMeters>
          </Trackpoint>
          <Trackpoint>
            <Time>2026-11-20T06:03:00Z</Time>
            <Position>
              <LatitudeDegrees>14.604497</LatitudeDegrees>
              <LongitudeDegrees>120.984000</LongitudeDegrees>
            </Position>
            <AltitudeMeters>15.0</AltitudeMeters>
            <DistanceMeters>500.00</DistanceMeters>
          </Trackpoint>
          <Trackpoint>
            <Time>2026-11-20T06:06:00Z</Time>
            <Position>
              <LatitudeDegrees>14.608993</LatitudeDegrees>
              <LongitudeDegrees>120.984000</LongitudeDegrees>
            </Position>
            <AltitudeMeters>20.0</AltitudeMeters>
            <DistanceMeters>1000.00</DistanceMeters>
          </Trackpoint>
        </Track>
      </Lap>
      <Lap StartTime="2026-11-20T06:06:00Z">
        <TotalTimeSeconds>540.000</TotalTimeSeconds>
        <DistanceMeters>1500.00</DistanceMeters>
        <Track>
          <Trackpoint>
            <Time>2026-11-20T06:09:00Z</Time>
            <Position>
              <LatitudeDegrees>14.613490</LatitudeDegrees>
              <LongitudeDegrees>120.984000</LongitudeDegrees>
            </Position>
            <AltitudeMeters>25.0</AltitudeMeters>
            <DistanceMeters>1500.00</DistanceMeters>
          </Trackpoint>
          <Trackpoint>
            <Time>2026-11-20T06:12:00Z</Time>
            <Position>
              <LatitudeDegrees>14.617986</LatitudeDegrees>
              <LongitudeDegrees>120.984000</LongitudeDegrees>
            </Position>
            <AltitudeMeters>30.0</AltitudeMeters>
            <DistanceMeters>2000.00</DistanceMeters>
          </Trackpoint>
          <Trackpoint>
            <Time>2026-11-20T06:15:00Z</Time>
            <Position>
              <LatitudeDegrees>14.622483</LatitudeDegrees>
              <LongitudeDegrees>120.984000</LongitudeDegrees>
            </Position>
            <AltitudeMeters>35.0</AltitudeMeters>
            <DistanceMeters>2500.00</DistanceMeters>
          </Trackpoint>
        </Track>
      </Lap>
    </Activity>
  </Activities>
</TrainingCenterDatabase>''';

const _indoorZeroDistanceTcx = '''<?xml version="1.0" encoding="UTF-8"?>
<TrainingCenterDatabase xmlns="http://www.garmin.com/xmlschemas/TrainingCenterDatabase/v2">
  <Activities>
    <Activity Sport="Running">
      <Id>2026-11-20T07:00:00Z</Id>
      <Lap StartTime="2026-11-20T07:00:00Z">
        <TotalTimeSeconds>1200.000</TotalTimeSeconds>
        <DistanceMeters>0.00</DistanceMeters>
        <Track>
          <Trackpoint>
            <Time>2026-11-20T07:00:00Z</Time>
            <AltitudeMeters>10.0</AltitudeMeters>
            <DistanceMeters>0.00</DistanceMeters>
            <HeartRateBpm><Value>140</Value></HeartRateBpm>
          </Trackpoint>
          <Trackpoint>
            <Time>2026-11-20T07:20:00Z</Time>
            <AltitudeMeters>30.0</AltitudeMeters>
            <DistanceMeters>0.00</DistanceMeters>
            <HeartRateBpm><Value>155</Value></HeartRateBpm>
          </Trackpoint>
        </Track>
      </Lap>
    </Activity>
  </Activities>
</TrainingCenterDatabase>''';

const _outdoor2kmTcx = '''<?xml version="1.0" encoding="UTF-8"?>
<TrainingCenterDatabase xmlns="http://www.garmin.com/xmlschemas/TrainingCenterDatabase/v2">
  <Activities>
    <Activity Sport="Running">
      <Id>2026-11-20T08:00:00Z</Id>
      <Lap StartTime="2026-11-20T08:00:00Z">
        <TotalTimeSeconds>720.000</TotalTimeSeconds>
        <DistanceMeters>2000.00</DistanceMeters>
        <Track>
          <Trackpoint>
            <Time>2026-11-20T08:00:00Z</Time>
            <Position>
              <LatitudeDegrees>14.600000</LatitudeDegrees>
              <LongitudeDegrees>120.984000</LongitudeDegrees>
            </Position>
            <AltitudeMeters>10.0</AltitudeMeters>
            <DistanceMeters>0.00</DistanceMeters>
          </Trackpoint>
          <Trackpoint>
            <Time>2026-11-20T08:06:00Z</Time>
            <Position>
              <LatitudeDegrees>14.608993</LatitudeDegrees>
              <LongitudeDegrees>120.984000</LongitudeDegrees>
            </Position>
            <AltitudeMeters>20.0</AltitudeMeters>
            <DistanceMeters>1000.00</DistanceMeters>
          </Trackpoint>
          <Trackpoint>
            <Time>2026-11-20T08:12:00Z</Time>
            <Position>
              <LatitudeDegrees>14.617986</LatitudeDegrees>
              <LongitudeDegrees>120.984000</LongitudeDegrees>
            </Position>
            <AltitudeMeters>30.0</AltitudeMeters>
            <DistanceMeters>2000.00</DistanceMeters>
          </Trackpoint>
        </Track>
      </Lap>
    </Activity>
  </Activities>
</TrainingCenterDatabase>''';

Future<void> _importSource(
  WidgetTester tester,
  _InMemoryPlatformIoPort port, {
  AuthPort? authPort,
}) async {
  await tester.pumpWidget(
    GpxLabApp(platformIoPort: port, authPort: authPort),
  );
  await tapSpeedDialAction(tester, const Key('import-source-button'));
  await tester.pump();
  await tester.runAsync(
    () => Future<void>.delayed(const Duration(milliseconds: 100)),
  );
  await tester.pumpAndSettle();
}

Future<void> _scrollEditTo(
  WidgetTester tester,
  Finder target, {
  double delta = 200.0,
}) async {
  final editScrollable = find
      .descendant(
        of: find.byKey(const Key('edit-tab-list')),
        matching: find.byType(Scrollable),
      )
      .first;
  if (!tester.any(target)) {
    await tester.scrollUntilVisible(
      target,
      delta,
      scrollable: editScrollable,
    );
  }
  await tester.ensureVisible(target);
  await tester.pumpAndSettle();
}

Future<void> _scrollOverviewTo(
  WidgetTester tester,
  Finder target, {
  double delta = 200.0,
}) async {
  final overviewScrollable = find.byType(Scrollable).first;
  if (!tester.any(target)) {
    await tester.scrollUntilVisible(
      target,
      delta,
      scrollable: overviewScrollable,
    );
  }
  await tester.ensureVisible(target);
  await tester.pumpAndSettle();
}

Future<void> _ensureExportVisible(
  WidgetTester tester,
  Finder target, {
  double delta = 200.0,
}) async {
  final exportScrollable = find
      .descendant(
        of: find.byKey(const Key('export-tab-list')),
        matching: find.byType(Scrollable),
      )
      .first;
  if (!tester.any(target)) {
    await tester.scrollUntilVisible(
      target,
      delta,
      scrollable: exportScrollable,
    );
  }
  await tester.ensureVisible(target);
  await tester.pumpAndSettle();
}

Future<void> _selectExportFormat(WidgetTester tester, String label) async {
  final selector = find.byKey(const Key('export-format-selector'));
  await _ensureExportVisible(tester, selector, delta: -200.0);
  await tester.tap(find.descendant(of: selector, matching: find.text(label)));
  await tester.pumpAndSettle();
}

Future<void> _saveExport(WidgetTester tester, String buttonText) async {
  final btn = find.text(buttonText);
  await _ensureExportVisible(tester, btn, delta: 200.0);
  await tester.tap(btn);
  await tester.pump();
  await tester.runAsync(
    () => Future<void>.delayed(const Duration(milliseconds: 100)),
  );
  await tester.pumpAndSettle();
}

Widget _wrapCard(Widget child) {
  return MaterialApp(
    home: Scaffold(
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(16),
        child: child,
      ),
    ),
  );
}

void main() {
  group('Elevation and pace input formatters', () {
    test('unit labels and split lengths reflect UnitSystem', () {
      expect(elevationUnitLabel(UnitSystem.metric), 'm');
      expect(elevationUnitLabel(UnitSystem.imperial), 'ft');
      expect(paceUnitLabel(UnitSystem.metric), '/km');
      expect(paceUnitLabel(UnitSystem.imperial), '/mi');
      expect(unitSplitLengthMeters(UnitSystem.metric), 1000.0);
      expect(unitSplitLengthMeters(UnitSystem.imperial), 1609.344);
    });

    test('formatElevationInput formats metric and imperial values cleanly', () {
      expect(formatElevationInput(0, units: UnitSystem.metric), '0');
      expect(formatElevationInput(-0.0, units: UnitSystem.metric), '0');
      expect(formatElevationInput(250, units: UnitSystem.metric), '250');
      expect(formatElevationInput(-30, units: UnitSystem.metric), '-30');
      expect(formatElevationInput(12.5, units: UnitSystem.metric), '12.5');
      expect(formatElevationInput(30.48, units: UnitSystem.imperial), '100');
      expect(formatElevationInput(100, units: UnitSystem.imperial), '328.1');
    });

    test(
      'elevation and pace input parsers convert units, allow 0 gain, clamp seconds 00-59, and reject 0:00 pace',
      () {
        expect(parseElevationGainMeters('0', units: UnitSystem.metric), 0.0);
        expect(parseElevationGainMeters('-5', units: UnitSystem.metric), isNull);
        expect(parseElevationGainMeters('', units: UnitSystem.metric), isNull);
        expect(
          parseElevationGainMeters('328.084', units: UnitSystem.imperial),
          closeTo(100.0, 0.01),
        );
        expect(
          parseElevationOffsetMeters('-30', units: UnitSystem.metric),
          -30.0,
        );
        expect(
          parseElevationOffsetMeters('+98.4252', units: UnitSystem.imperial),
          closeTo(30.0, 0.01),
        );
        expect(parseElevationOffsetMeters('0', units: UnitSystem.metric), 0.0);
        expect(
          parseElevationOffsetMeters('abc', units: UnitSystem.metric),
          isNull,
        );

        expect(
          parsePaceMinutesSeconds(
            minutesRaw: '0',
            secondsRaw: '00',
            units: UnitSystem.metric,
          ),
          isNull,
        );
        expect(
          parsePaceMinutesSeconds(
            minutesRaw: '',
            secondsRaw: '',
            units: UnitSystem.metric,
          ),
          isNull,
        );
        expect(
          parsePaceMinutesSeconds(
            minutesRaw: '4',
            secondsRaw: '30',
            units: UnitSystem.metric,
          ),
          270.0,
        );
        expect(
          parsePaceMinutesSeconds(
            minutesRaw: '4',
            secondsRaw: '75',
            units: UnitSystem.metric,
          ),
          299.0,
        );
        expect(
          parsePaceMinutesSeconds(
            minutesRaw: '5',
            secondsRaw: '',
            units: UnitSystem.metric,
          ),
          300.0,
        );
        expect(
          parsePaceMinutesSeconds(
            minutesRaw: '8',
            secondsRaw: '00',
            units: UnitSystem.imperial,
          ),
          closeTo(480.0 / 1.609344, 0.01),
        );
      },
    );

    test('splitPaceMinutesSeconds converts canonical pace to min/sec', () {
      expect(
        splitPaceMinutesSeconds(270.0, units: UnitSystem.metric),
        (minutes: 4, seconds: 30),
      );
      expect(
        splitPaceMinutesSeconds(299.9, units: UnitSystem.metric),
        (minutes: 5, seconds: 0),
      );
      expect(
        splitPaceMinutesSeconds(480.0 / 1.609344, units: UnitSystem.imperial),
        (minutes: 8, seconds: 0),
      );
      expect(
        splitPaceMinutesSeconds(0, units: UnitSystem.metric),
        (minutes: 0, seconds: 0),
      );
    });
  });

  group('ElevationOverrideCard', () {
    testWidgets(
      'displays unit labels, invokes callbacks, and toggles stripped-channel precedence note',
      (tester) async {
        final gainController = TextEditingController(text: '450');
        final offsetController = TextEditingController(text: '-20');
        addTearDown(() {
          gainController.dispose();
          offsetController.dispose();
        });

        String? latestGain;
        String? latestOffset;
        var clearedGain = 0;
        var clearedOffset = 0;

        await tester.pumpWidget(
          _wrapCard(
            ElevationOverrideCard(
              gainController: gainController,
              offsetController: offsetController,
              unitSystem: UnitSystem.imperial,
              isElevationStripped: false,
              hasGainOverride: true,
              hasOffsetOverride: true,
              onGainChanged: (v) => latestGain = v,
              onClearGain: () => clearedGain++,
              onOffsetChanged: (v) => latestOffset = v,
              onClearOffset: () => clearedOffset++,
            ),
          ),
        );

        expect(find.byKey(const Key('elevation-override-card')), findsOneWidget);
        expect(find.textContaining('(ft)'), findsNWidgets(2));
        expect(
          find.byKey(const Key('elevation-override-stripped-note')),
          findsNothing,
        );

        await tester.enterText(
          find.byKey(const Key('edit-elevation-gain-field')),
          '500',
        );
        expect(latestGain, '500');

        await tester.enterText(
          find.byKey(const Key('edit-elevation-offset-field')),
          '+35',
        );
        expect(latestOffset, '+35');

        await tester.tap(find.byKey(const Key('clear-elevation-gain-button')));
        await tester.tap(
          find.byKey(const Key('clear-elevation-offset-button')),
        );
        expect(clearedGain, 1);
        expect(clearedOffset, 1);

        await tester.pumpWidget(
          _wrapCard(
            ElevationOverrideCard(
              gainController: gainController,
              offsetController: offsetController,
              unitSystem: UnitSystem.metric,
              isElevationStripped: true,
              onGainChanged: (_) {},
              onClearGain: () {},
              onOffsetChanged: (_) {},
              onClearOffset: () {},
            ),
          ),
        );

        expect(find.textContaining('(m)'), findsNWidgets(2));
        expect(
          find.byKey(const Key('elevation-override-stripped-note')),
          findsOneWidget,
        );
      },
    );

    testWidgets(
      'barometric creator switch is hidden when inactive, toggles when active, and disables when device info is cleared or elevation is stripped',
      (tester) async {
        final gainController = TextEditingController();
        final offsetController = TextEditingController();
        addTearDown(() {
          gainController.dispose();
          offsetController.dispose();
        });

        bool? latestBarometricValue;

        // Hidden when no active Elevation Override
        await tester.pumpWidget(
          _wrapCard(
            ElevationOverrideCard(
              gainController: gainController,
              offsetController: offsetController,
              unitSystem: UnitSystem.metric,
              isElevationStripped: false,
              hasActiveOverride: false,
              tagBarometricCreator: true,
              onTagBarometricCreatorChanged: (v) => latestBarometricValue = v,
              onGainChanged: (_) {},
              onClearGain: () {},
              onOffsetChanged: (_) {},
              onClearOffset: () {},
            ),
          ),
        );
        expect(
          find.byKey(const Key('elevation-barometric-creator-switch')),
          findsNothing,
        );

        // Shown and interactive when active
        await tester.pumpWidget(
          _wrapCard(
            ElevationOverrideCard(
              gainController: gainController,
              offsetController: offsetController,
              unitSystem: UnitSystem.metric,
              isElevationStripped: false,
              hasActiveOverride: true,
              tagBarometricCreator: true,
              onTagBarometricCreatorChanged: (v) => latestBarometricValue = v,
              onGainChanged: (_) {},
              onClearGain: () {},
              onOffsetChanged: (_) {},
              onClearOffset: () {},
            ),
          ),
        );
        final baroSwitchFinder = find.byKey(
          const Key('elevation-barometric-creator-switch'),
        );
        expect(baroSwitchFinder, findsOneWidget);
        expect(tester.widget<SwitchListTile>(baroSwitchFinder).value, isTrue);

        await tester.tap(baroSwitchFinder);
        await tester.pump();
        expect(latestBarometricValue, isFalse);

        // Disabled when Device / Creator Info is cleared
        await tester.pumpWidget(
          _wrapCard(
            ElevationOverrideCard(
              gainController: gainController,
              offsetController: offsetController,
              unitSystem: UnitSystem.metric,
              isElevationStripped: false,
              hasActiveOverride: true,
              isDeviceInfoCleared: true,
              tagBarometricCreator: true,
              onTagBarometricCreatorChanged: (_) {},
              onGainChanged: (_) {},
              onClearGain: () {},
              onOffsetChanged: (_) {},
              onClearOffset: () {},
            ),
          ),
        );
        expect(
          tester.widget<SwitchListTile>(baroSwitchFinder).onChanged,
          isNull,
        );

        // Disabled when Elevation Channel is stripped
        await tester.pumpWidget(
          _wrapCard(
            ElevationOverrideCard(
              gainController: gainController,
              offsetController: offsetController,
              unitSystem: UnitSystem.metric,
              isElevationStripped: true,
              hasActiveOverride: true,
              isDeviceInfoCleared: false,
              tagBarometricCreator: true,
              onTagBarometricCreatorChanged: (_) {},
              onGainChanged: (_) {},
              onClearGain: () {},
              onOffsetChanged: (_) {},
              onClearOffset: () {},
            ),
          ),
        );
        expect(
          tester.widget<SwitchListTile>(baroSwitchFinder).onChanged,
          isNull,
        );
      },
    );
  });

  group('PaceOverrideCard', () {
    testWidgets(
      'clamps seconds field above 59 to 59 and renders disabled hint when disabled',
      (tester) async {
        final overallMin = TextEditingController(text: '4');
        final overallSec = TextEditingController();
        addTearDown(() {
          overallMin.dispose();
          overallSec.dispose();
        });

        var overallChangedCount = 0;
        var clearedOverallCount = 0;

        await tester.pumpWidget(
          _wrapCard(
            PaceOverrideCard(
              isEnabled: true,
              mode: PaceOverrideMode.overall,
              unitSystem: UnitSystem.metric,
              overallMinutesController: overallMin,
              overallSecondsController: overallSec,
              hasActiveOverallOverride: true,
              overallPaceErrorText: 'Pace must be greater than 0:00',
              onModeChanged: (_) {},
              onOverallPaceChanged: () => overallChangedCount++,
              onClearOverall: () => clearedOverallCount++,
              splits: const [],
              splitMinutesControllers: const {},
              splitSecondsControllers: const {},
              onSplitPaceChanged: (_) {},
              onResetSplit: (_) {},
              onClearAllSplits: () {},
              onResetSplitUnit: () {},
            ),
          ),
        );

        expect(find.byKey(const Key('pace-override-card')), findsOneWidget);
        expect(
          find.byKey(const Key('pace-override-disabled-hint')),
          findsNothing,
        );
        expect(
          find.byKey(const Key('pace-overall-error-text')),
          findsOneWidget,
        );

        await tester.enterText(
          find.byKey(const Key('pace-overall-sec-field')),
          '75',
        );
        expect(overallSec.text, '59');
        expect(overallChangedCount, 1);

        await tester.tap(find.byKey(const Key('clear-pace-override-button')));
        expect(clearedOverallCount, 1);

        await tester.pumpWidget(
          _wrapCard(
            PaceOverrideCard(
              isEnabled: false,
              mode: PaceOverrideMode.overall,
              unitSystem: UnitSystem.metric,
              overallMinutesController: overallMin,
              overallSecondsController: overallSec,
              onModeChanged: (_) {},
              onOverallPaceChanged: () {},
              onClearOverall: () {},
              splits: const [],
              splitMinutesControllers: const {},
              splitSecondsControllers: const {},
              onSplitPaceChanged: (_) {},
              onResetSplit: (_) {},
              onClearAllSplits: () {},
              onResetSplitUnit: () {},
            ),
          ),
        );

        expect(
          find.byKey(const Key('pace-override-disabled-hint')),
          findsOneWidget,
        );
        expect(
          tester
              .widget<TextField>(find.byKey(const Key('pace-overall-min-field')))
              .enabled,
          isFalse,
        );
        expect(
          tester
              .widget<TextField>(find.byKey(const Key('pace-overall-sec-field')))
              .enabled,
          isFalse,
        );
        expect(
          tester
              .widget<SegmentedButton<PaceOverrideMode>>(
                find.byKey(const Key('pace-override-mode-selector')),
              )
              .onSelectionChanged,
          isNull,
        );
      },
    );

    testWidgets(
      'renders per-split rows, clamps split seconds, and shows unit mismatch banner with reset action',
      (tester) async {
        final overallMin = TextEditingController();
        final overallSec = TextEditingController();
        final split1Min = TextEditingController(text: '4');
        final split1Sec = TextEditingController(text: '15');
        final split2Min = TextEditingController();
        final split2Sec = TextEditingController();
        addTearDown(() {
          overallMin.dispose();
          overallSec.dispose();
          split1Min.dispose();
          split1Sec.dispose();
          split2Min.dispose();
          split2Sec.dispose();
        });

        final splits = [
          const PaceSplit(
            index: 1,
            startDistanceMeters: 0,
            endDistanceMeters: 1000,
            distanceMeters: 1000,
            sourcePaceSecondsPerKm: 300,
            effectivePaceSecondsPerKm: 255,
            isOverridden: true,
          ),
          const PaceSplit(
            index: 2,
            startDistanceMeters: 1000,
            endDistanceMeters: 1370,
            distanceMeters: 370,
            sourcePaceSecondsPerKm: 310,
            effectivePaceSecondsPerKm: 310,
            isPartial: true,
          ),
        ];

        final summary = ActivitySummary(
          trackpointCount: 20,
          startTime: DateTime.utc(2026, 12, 7, 6),
          endTime: DateTime.utc(2026, 12, 7, 6, 6, 10),
          duration: const Duration(minutes: 6, seconds: 10),
          gpsDistanceMeters: 1370,
          elevationGainMeters: 10,
          avgPaceSecondsPerKm: 270,
        );

        int? changedSplit;
        int? resetSplitIndex;
        var clearAllCount = 0;
        var resetUnitCount = 0;

        await tester.pumpWidget(
          _wrapCard(
            PaceOverrideCard(
              isEnabled: true,
              mode: PaceOverrideMode.perSplit,
              unitSystem: UnitSystem.imperial,
              splitDisplayUnits: UnitSystem.metric,
              overallMinutesController: overallMin,
              overallSecondsController: overallSec,
              onModeChanged: (_) {},
              onOverallPaceChanged: () {},
              onClearOverall: () {},
              splits: splits,
              splitMinutesControllers: {1: split1Min, 2: split2Min},
              splitSecondsControllers: {1: split1Sec, 2: split2Sec},
              effectiveSummary: summary,
              hasActiveSplitOverrides: true,
              hasSplitUnitMismatch: true,
              savedSplitLengthLabel: '1 km',
              currentSplitLengthLabel: '1 mi',
              onSplitPaceChanged: (i) => changedSplit = i,
              onResetSplit: (i) => resetSplitIndex = i,
              onClearAllSplits: () => clearAllCount++,
              onResetSplitUnit: () => resetUnitCount++,
            ),
          ),
        );

        expect(
          find.byKey(const Key('pace-split-unit-mismatch-banner')),
          findsOneWidget,
        );
        expect(find.textContaining('1 km'), findsWidgets);
        expect(find.textContaining('1 mi'), findsWidgets);
        expect(find.byKey(const Key('pace-split-summary-row')), findsOneWidget);
        expect(find.textContaining('06:10'), findsOneWidget);
        expect(find.byKey(const Key('pace-split-row-1')), findsOneWidget);
        expect(find.byKey(const Key('pace-split-row-2')), findsOneWidget);
        expect(find.textContaining('0.37 km'), findsOneWidget);
        expect(
          find.byKey(const Key('pace-split-1-reset-button')),
          findsOneWidget,
        );
        expect(
          find.byKey(const Key('pace-split-2-reset-button')),
          findsNothing,
        );

        await tester.enterText(
          find.byKey(const Key('pace-split-2-sec-field')),
          '88',
        );
        expect(split2Sec.text, '59');
        expect(changedSplit, 2);

        await tester.tap(find.byKey(const Key('pace-split-1-reset-button')));
        expect(resetSplitIndex, 1);

        await tester.ensureVisible(
          find.byKey(const Key('clear-all-pace-splits-button')),
        );
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const Key('clear-all-pace-splits-button')));
        expect(clearAllCount, 1);

        await tester.ensureVisible(
          find.byKey(const Key('pace-split-reset-unit-button')),
        );
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const Key('pace-split-reset-unit-button')));
        expect(resetUnitCount, 1);
      },
    );
  });

  group('WorkbenchScreen Elevation and Pace Override end-to-end', () {
    testWidgets(
      'Elevation Override updates Overview gain and chart live, flattens at 0, restores on clear, and respects channel stripping across FIT/TCX/GPX/KML',
      (tester) async {
        final port = _InMemoryPlatformIoPort(
          nextPickedFile: PickedSourceFile(
            fileName: 'hill_climb.tcx',
            bytes: _utf8(_elevationGain70Tcx),
          ),
        );

        await _importSource(tester, port);

        // Overview starts at 70 m gain and shows no Elevation Override controls.
        await _scrollOverviewTo(tester, find.text('Elevation Gain'));
        expect(find.text('70 m'), findsOneWidget);
        expect(find.byKey(const Key('elevation-override-card')), findsNothing);
        expect(
          find.byKey(const Key('edit-elevation-gain-field')),
          findsNothing,
        );
        expect(
          find.byKey(const Key('edit-elevation-offset-field')),
          findsNothing,
        );

        // Edit & Channels keeps Distance Override above new cards without scrolling.
        await tester.tap(find.text('Edit & Channels'));
        await tester.pumpAndSettle();
        expect(
          find.byKey(const Key('edit-distance-override-field')),
          findsOneWidget,
        );

        // Set Target Elevation Gain = 140 and Baseline Altitude Offset = -30.
        final gainField = find.byKey(const Key('edit-elevation-gain-field'));
        final offsetField =
            find.byKey(const Key('edit-elevation-offset-field'));
        await _scrollEditTo(tester, gainField);
        await tester.enterText(gainField, '140');
        await tester.pumpAndSettle();
        await _scrollEditTo(tester, offsetField);
        await tester.enterText(offsetField, '-30');
        await tester.pumpAndSettle();

        // Overview shows 140 m gain and updated Elevation chart (70 m .. 170 m),
        // with no Elevation Override controls on Overview.
        await tester.tap(find.text('Overview'));
        await tester.pumpAndSettle();
        expect(find.byKey(const Key('elevation-override-card')), findsNothing);
        await _scrollOverviewTo(
          tester,
          find.text('Elevation Gain'),
          delta: -200.0,
        );
        expect(find.text('140 m'), findsOneWidget);

        final eleChart = find.byKey(const Key('chart-elevation'));
        await _scrollOverviewTo(tester, eleChart);
        expect(eleChart, findsOneWidget);
        expect(
          find.descendant(of: eleChart, matching: find.text('Min 70 m')),
          findsOneWidget,
        );
        expect(
          find.descendant(of: eleChart, matching: find.text('Max 170 m')),
          findsOneWidget,
        );

        // Set Target Elevation Gain to 0 to flatten climbs.
        await tester.tap(find.text('Edit & Channels'));
        await tester.pumpAndSettle();
        await _scrollEditTo(tester, gainField, delta: -200.0);
        await tester.enterText(gainField, '0');
        await tester.pumpAndSettle();

        await tester.tap(find.text('Overview'));
        await tester.pumpAndSettle();
        await _scrollOverviewTo(
          tester,
          find.text('Elevation Gain'),
          delta: -200.0,
        );
        expect(find.text('0 m'), findsOneWidget);

        // Clearing both Elevation Override inputs restores original 70 m gain.
        await tester.tap(find.text('Edit & Channels'));
        await tester.pumpAndSettle();
        await _scrollEditTo(
          tester,
          find.byKey(const Key('clear-elevation-gain-button')),
          delta: -200.0,
        );
        await tester.tap(find.byKey(const Key('clear-elevation-gain-button')));
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const Key('clear-elevation-offset-button')));
        await tester.pumpAndSettle();

        await tester.tap(find.text('Overview'));
        await tester.pumpAndSettle();
        await _scrollOverviewTo(
          tester,
          find.text('Elevation Gain'),
          delta: -200.0,
        );
        expect(find.text('70 m'), findsOneWidget);

        // Re-apply Elevation Override and strip Elevation Channel -> shows note
        // and omits elevation from Overview and FIT/TCX/GPX/KML exports.
        await tester.tap(find.text('Edit & Channels'));
        await tester.pumpAndSettle();
        await _scrollEditTo(tester, gainField, delta: -200.0);
        await tester.enterText(gainField, '140');
        await tester.pumpAndSettle();
        await _scrollEditTo(tester, offsetField);
        await tester.enterText(offsetField, '-30');
        await tester.pumpAndSettle();

        final eleToggle = find.byKey(const Key('channel-toggle-elevation'));
        await _scrollEditTo(tester, eleToggle);
        await tester.tap(eleToggle);
        await tester.pumpAndSettle();

        final strippedNote =
            find.byKey(const Key('elevation-override-stripped-note'));
        await _scrollEditTo(tester, strippedNote, delta: -200.0);
        expect(strippedNote, findsOneWidget);

        await tester.tap(find.text('Overview'));
        await tester.pumpAndSettle();
        await _scrollOverviewTo(
          tester,
          find.text('Elevation Gain'),
          delta: -200.0,
        );
        expect(find.text('0 m'), findsOneWidget);
        await _scrollOverviewTo(
          tester,
          find.byKey(const Key('chart-elevation-unavailable')),
        );
        expect(
          find.byKey(const Key('chart-elevation-unavailable')),
          findsOneWidget,
        );

        await tester.tap(find.text('Export'));
        await tester.pumpAndSettle();

        await _saveExport(tester, 'Save FIT');
        final fitParsed = CoreEngine.parseFit(port.lastSavedBytes!);
        expect(
          fitParsed.activity.availableChannels.contains(Channel.elevation),
          isFalse,
        );
        expect(
          fitParsed.activity.trackpoints.every((p) => p.elevationMeters == null),
          isTrue,
        );

        await _selectExportFormat(tester, 'TCX');
        await _saveExport(tester, 'Save TCX');
        final tcxParsed = CoreEngine.parseTcx(port.lastSavedBytes!);
        expect(
          tcxParsed.activity.availableChannels.contains(Channel.elevation),
          isFalse,
        );
        expect(
          tcxParsed.activity.trackpoints.every((p) => p.elevationMeters == null),
          isTrue,
        );

        await _selectExportFormat(tester, 'GPX');
        await _saveExport(tester, 'Save GPX');
        final gpxParsed = CoreEngine.parseGpx(port.lastSavedBytes!);
        expect(
          gpxParsed.activity.availableChannels.contains(Channel.elevation),
          isFalse,
        );
        expect(
          gpxParsed.activity.trackpoints.every((p) => p.elevationMeters == null),
          isTrue,
        );

        await _selectExportFormat(tester, 'KML');
        await _saveExport(tester, 'Save KML');
        final kmlParsed = CoreEngine.parseKml(port.lastSavedBytes!);
        expect(
          kmlParsed.activity.availableChannels.contains(Channel.elevation),
          isFalse,
        );
        expect(
          kmlParsed.activity.trackpoints.every((p) => p.elevationMeters == null),
          isTrue,
        );
      },
    );

    testWidgets(
      'Missing-elevation GPX climb synthesis updates Overview from chart-elevation-unavailable to chart-elevation',
      (tester) async {
        final port = _InMemoryPlatformIoPort(
          nextPickedFile: PickedSourceFile(
            fileName: 'flat_run.gpx',
            bytes: _utf8(_missingElevationGpx),
          ),
        );

        await _importSource(tester, port);

        await _scrollOverviewTo(
          tester,
          find.byKey(const Key('chart-elevation-unavailable')),
        );
        expect(
          find.byKey(const Key('chart-elevation-unavailable')),
          findsOneWidget,
        );

        await tester.tap(find.text('Edit & Channels'));
        await tester.pumpAndSettle();

        final gainField = find.byKey(const Key('edit-elevation-gain-field'));
        await _scrollEditTo(tester, gainField);
        await tester.enterText(gainField, '120');
        await tester.pumpAndSettle();

        await tester.tap(find.text('Overview'));
        await tester.pumpAndSettle();
        expect(
          find.byKey(const Key('chart-elevation-unavailable')),
          findsNothing,
        );
        final eleChart = find.byKey(const Key('chart-elevation'));
        await _scrollOverviewTo(tester, eleChart);
        expect(eleChart, findsOneWidget);
        expect(
          find.descendant(of: eleChart, matching: find.text('Max 120 m')),
          findsOneWidget,
        );
        await _scrollOverviewTo(
          tester,
          find.text('Elevation Gain'),
          delta: -200.0,
        );
        expect(find.text('120 m'), findsOneWidget);
      },
    );

    testWidgets(
      'Pace Override updates Overview duration/pace/laps/chart live, preserves per-split overrides across distance edits, rejects 0:00, and restores timestamps on reset/clear',
      (tester) async {
        final port = _InMemoryPlatformIoPort(
          nextPickedFile: PickedSourceFile(
            fileName: 'two_lap_2500.tcx',
            bytes: _utf8(_twoLap2500mTcx),
          ),
        );

        await _importSource(tester, port);

        await tester.tap(find.text('Edit & Channels'));
        await tester.pumpAndSettle();

        final paceCard = find.byKey(const Key('pace-override-card'));
        await _scrollEditTo(tester, paceCard);

        final overallMin = find.byKey(const Key('pace-overall-min-field'));
        final overallSec = find.byKey(const Key('pace-overall-sec-field'));
        await tester.enterText(overallMin, '5');
        await tester.pumpAndSettle();
        await tester.enterText(overallSec, '00');
        await tester.pumpAndSettle();

        // Overview updates Duration, Average Pace, Lap table, and Pace chart,
        // without rendering any Pace Override edit controls.
        await tester.tap(find.text('Overview'));
        await tester.pumpAndSettle();
        expect(find.byKey(const Key('pace-override-card')), findsNothing);
        expect(find.byKey(const Key('pace-overall-min-field')), findsNothing);
        expect(find.byKey(const Key('pace-split-row-1')), findsNothing);

        await _scrollOverviewTo(tester, find.text('Average Pace'));
        expect(find.text('12:30'), findsOneWidget);
        expect(find.text('5:00 /km'), findsWidgets);

        final paceChart = find.byKey(const Key('chart-pace'));
        await _scrollOverviewTo(tester, paceChart);
        expect(
          find.descendant(
            of: paceChart,
            matching: find.textContaining('Avg 5:00 /km'),
          ),
          findsOneWidget,
        );

        final lapTable = find.byKey(const Key('lap-breakdown-table'));
        await _scrollOverviewTo(tester, lapTable);
        expect(
          find.descendant(of: lapTable, matching: find.text('05:00')),
          findsOneWidget,
        );
        expect(
          find.descendant(of: lapTable, matching: find.text('07:30')),
          findsOneWidget,
        );
        expect(
          find.descendant(of: lapTable, matching: find.text('5:00 /km')),
          findsNWidgets(2),
        );

        // Verify 0:00 is rejected in Overall mode.
        await tester.tap(find.text('Edit & Channels'));
        await tester.pumpAndSettle();
        await _scrollEditTo(tester, overallMin);
        await tester.enterText(overallMin, '0');
        await tester.pumpAndSettle();
        await tester.enterText(overallSec, '00');
        await tester.pumpAndSettle();
        expect(
          find.byKey(const Key('pace-overall-error-text')),
          findsOneWidget,
        );
        expect(find.text('Pace must be greater than 0:00'), findsOneWidget);

        await tester.tap(find.byKey(const Key('clear-pace-override-button')));
        await tester.pumpAndSettle();
        expect(
          find.byKey(const Key('pace-overall-error-text')),
          findsNothing,
        );

        // Switch to Per Pace Split mode: 3 rows including 0.50 km trailing partial.
        await _scrollEditTo(
          tester,
          find.byKey(const Key('pace-override-mode-selector')),
        );
        await tester.tap(find.text('Per Pace Split'));
        await tester.pumpAndSettle();

        expect(find.byKey(const Key('pace-split-row-1')), findsOneWidget);
        expect(find.byKey(const Key('pace-split-row-2')), findsOneWidget);
        expect(find.byKey(const Key('pace-split-row-3')), findsOneWidget);
        expect(
          find.descendant(
            of: find.byKey(const Key('pace-split-row-3')),
            matching: find.text('0.50 km'),
          ),
          findsOneWidget,
        );

        // Override Split 1 (4:30) and Split 3 (5:30).
        await _scrollEditTo(
          tester,
          find.byKey(const Key('pace-split-3-sec-field')),
        );
        await tester.enterText(
          find.byKey(const Key('pace-split-1-min-field')),
          '4',
        );
        await tester.enterText(
          find.byKey(const Key('pace-split-1-sec-field')),
          '30',
        );
        await tester.enterText(
          find.byKey(const Key('pace-split-3-min-field')),
          '5',
        );
        await tester.enterText(
          find.byKey(const Key('pace-split-3-sec-field')),
          '30',
        );
        await tester.pumpAndSettle();

        // 270s (Split 1) + 360s (Split 2 natural) + 165s (Split 3) = 795s (13:15), avg 5:18 /km.
        final summaryRow = find.byKey(const Key('pace-split-summary-row'));
        expect(
          find.descendant(
            of: summaryRow,
            matching: find.textContaining('5:18 /km'),
          ),
          findsOneWidget,
        );
        expect(
          find.descendant(
            of: summaryRow,
            matching: find.textContaining('13:15'),
          ),
          findsOneWidget,
        );

        // Increase Distance Override to 3.20 km -> Split 1 & Split 3 preserved,
        // Split 4 added at natural pace.
        final distanceField =
            find.byKey(const Key('edit-distance-override-field'));
        await _scrollEditTo(tester, distanceField, delta: -200.0);
        await tester.enterText(distanceField, '3.20');
        await tester.pumpAndSettle();

        await _scrollEditTo(
          tester,
          find.byKey(const Key('pace-split-row-4')),
        );
        expect(find.byKey(const Key('pace-split-row-1')), findsOneWidget);
        expect(find.byKey(const Key('pace-split-row-3')), findsOneWidget);
        expect(find.byKey(const Key('pace-split-row-4')), findsOneWidget);
        expect(
          find.descendant(
            of: find.byKey(const Key('pace-split-row-4')),
            matching: find.text('0.20 km'),
          ),
          findsOneWidget,
        );
        expect(
          tester
              .widget<TextField>(
                find.byKey(const Key('pace-split-1-min-field')),
              )
              .controller
              ?.text,
          '4',
        );
        expect(
          tester
              .widget<TextField>(
                find.byKey(const Key('pace-split-1-sec-field')),
              )
              .controller
              ?.text,
          '30',
        );
        expect(
          tester
              .widget<TextField>(
                find.byKey(const Key('pace-split-3-min-field')),
              )
              .controller
              ?.text,
          '5',
        );
        expect(
          tester
              .widget<TextField>(
                find.byKey(const Key('pace-split-3-sec-field')),
              )
              .controller
              ?.text,
          '30',
        );
        expect(
          tester
              .widget<TextField>(
                find.byKey(const Key('pace-split-4-min-field')),
              )
              .controller
              ?.text,
          isEmpty,
        );
        expect(
          find.byKey(const Key('pace-split-4-reset-button')),
          findsNothing,
        );

        // Decrease Distance Override to 1.50 km -> Split 3 drops while Split 1 remains.
        await _scrollEditTo(tester, distanceField, delta: -200.0);
        await tester.enterText(distanceField, '1.50');
        await tester.pumpAndSettle();

        await _scrollEditTo(
          tester,
          find.byKey(const Key('pace-split-row-2')),
        );
        expect(find.byKey(const Key('pace-split-row-1')), findsOneWidget);
        expect(find.byKey(const Key('pace-split-row-2')), findsOneWidget);
        expect(find.byKey(const Key('pace-split-row-3')), findsNothing);
        expect(
          tester
              .widget<TextField>(
                find.byKey(const Key('pace-split-1-min-field')),
              )
              .controller
              ?.text,
          '4',
        );

        // Clear Distance Override -> back to 2.50 km; Split 3 was pruned so it starts natural.
        await _scrollEditTo(
          tester,
          find.byKey(const Key('clear-distance-override-button')),
          delta: -200.0,
        );
        await tester.tap(find.byKey(const Key('clear-distance-override-button')));
        await tester.pumpAndSettle();

        await _scrollEditTo(
          tester,
          find.byKey(const Key('pace-split-row-3')),
        );
        expect(
          tester
              .widget<TextField>(
                find.byKey(const Key('pace-split-3-min-field')),
              )
              .controller
              ?.text,
          isEmpty,
        );

        // Verify 0:00 is rejected in Per Pace Split mode without changing duration.
        await tester.enterText(
          find.byKey(const Key('pace-split-2-min-field')),
          '0',
        );
        await tester.enterText(
          find.byKey(const Key('pace-split-2-sec-field')),
          '00',
        );
        await tester.pumpAndSettle();
        expect(find.text('Pace must be greater than 0:00'), findsOneWidget);
        expect(
          find.descendant(
            of: summaryRow,
            matching: find.textContaining('13:30'),
          ),
          findsOneWidget,
        );

        // Per-row reset on Split 1 clears it; clear-all restores original 15:00 timestamps.
        await _scrollEditTo(
          tester,
          find.byKey(const Key('pace-split-1-reset-button')),
          delta: -200.0,
        );
        await tester.tap(find.byKey(const Key('pace-split-1-reset-button')));
        await tester.pumpAndSettle();
        expect(
          tester
              .widget<TextField>(
                find.byKey(const Key('pace-split-1-min-field')),
              )
              .controller
              ?.text,
          isEmpty,
        );
        expect(
          find.descendant(
            of: summaryRow,
            matching: find.textContaining('15:00'),
          ),
          findsOneWidget,
        );

        // Re-override Split 1, then Clear All restores original timestamps on export.
        await tester.enterText(
          find.byKey(const Key('pace-split-1-min-field')),
          '4',
        );
        await tester.enterText(
          find.byKey(const Key('pace-split-1-sec-field')),
          '30',
        );
        await tester.pumpAndSettle();
        expect(
          find.descendant(
            of: summaryRow,
            matching: find.textContaining('13:30'),
          ),
          findsOneWidget,
        );

        await _scrollEditTo(
          tester,
          find.byKey(const Key('clear-all-pace-splits-button')),
          delta: -200.0,
        );
        await tester.tap(find.byKey(const Key('clear-all-pace-splits-button')));
        await tester.pumpAndSettle();
        expect(
          find.descendant(
            of: summaryRow,
            matching: find.textContaining('15:00'),
          ),
          findsOneWidget,
        );

        await tester.tap(find.text('Export'));
        await tester.pumpAndSettle();
        await _saveExport(tester, 'Save FIT');
        final fitParsed = CoreEngine.parseFit(port.lastSavedBytes!);
        expect(fitParsed.summary.duration, const Duration(minutes: 15));
      },
    );

    testWidgets(
      'Zero-distance indoor activity unlocks Pace Override with Distance Override, surfaces GPX/KML skewed-pace warning, and exports retimed timestamps and altitudes across FIT/TCX/GPX/KML',
      (tester) async {
        final indoorPort = _InMemoryPlatformIoPort(
          nextPickedFile: PickedSourceFile(
            fileName: 'indoor_treadmill.tcx',
            bytes: _utf8(_indoorZeroDistanceTcx),
          ),
        );

        await _importSource(tester, indoorPort);

        await tester.tap(find.text('Edit & Channels'));
        await tester.pumpAndSettle();

        await _scrollEditTo(
          tester,
          find.byKey(const Key('pace-override-disabled-hint')),
        );
        expect(
          find.byKey(const Key('pace-override-disabled-hint')),
          findsOneWidget,
        );
        expect(
          tester
              .widget<TextField>(find.byKey(const Key('pace-overall-min-field')))
              .enabled,
          isFalse,
        );

        // Positive Distance Override unlocks Pace Override.
        final distanceField =
            find.byKey(const Key('edit-distance-override-field'));
        await _scrollEditTo(tester, distanceField, delta: -200.0);
        await tester.enterText(distanceField, '5.00');
        await tester.pumpAndSettle();

        await _scrollEditTo(
          tester,
          find.byKey(const Key('pace-overall-min-field')),
        );
        expect(
          find.byKey(const Key('pace-override-disabled-hint')),
          findsNothing,
        );
        expect(
          tester
              .widget<TextField>(find.byKey(const Key('pace-overall-min-field')))
              .enabled,
          isTrue,
        );

        // Set Overall Pace = 5:00 /km (5.0 km -> 25:00) and Elevation Override.
        await tester.enterText(
          find.byKey(const Key('pace-overall-min-field')),
          '5',
        );
        await tester.enterText(
          find.byKey(const Key('pace-overall-sec-field')),
          '00',
        );
        await tester.pumpAndSettle();
        await _scrollEditTo(
          tester,
          find.byKey(const Key('edit-elevation-gain-field')),
          delta: -200.0,
        );
        await tester.enterText(
          find.byKey(const Key('edit-elevation-gain-field')),
          '80',
        );
        await tester.enterText(
          find.byKey(const Key('edit-elevation-offset-field')),
          '+15',
        );
        await tester.pumpAndSettle();

        // Export tab surfaces paired skewed-pace warning for GPX & KML and exports FIT & TCX.
        await tester.tap(find.text('Export'));
        await tester.pumpAndSettle();

        await _selectExportFormat(tester, 'GPX');
        final gpxWarn = find.byKey(const Key('gpx-distance-override-warning'));
        expect(gpxWarn, findsOneWidget);
        expect(
          find.descendant(of: gpxWarn, matching: find.textContaining('skew')),
          findsOneWidget,
        );

        await _selectExportFormat(tester, 'KML');
        final kmlWarn = find.byKey(const Key('kml-distance-override-warning'));
        expect(kmlWarn, findsOneWidget);
        expect(
          find.descendant(of: kmlWarn, matching: find.textContaining('skew')),
          findsOneWidget,
        );

        await _selectExportFormat(tester, 'FIT');
        await _saveExport(tester, 'Save FIT');
        final indoorFit = CoreEngine.parseFit(indoorPort.lastSavedBytes!);
        expect(indoorFit.summary.duration, const Duration(minutes: 25));
        expect(indoorFit.summary.gpsDistanceMeters, closeTo(5000.0, 0.5));
        expect(
          indoorFit.activity.trackpoints.first.elevationMeters,
          closeTo(25.0, 0.5),
        );
        expect(
          indoorFit.activity.trackpoints.last.elevationMeters,
          closeTo(105.0, 0.5),
        );

        await _selectExportFormat(tester, 'TCX');
        await _saveExport(tester, 'Save TCX');
        final indoorTcx = CoreEngine.parseTcx(indoorPort.lastSavedBytes!);
        expect(indoorTcx.summary.duration, const Duration(minutes: 25));
        expect(indoorTcx.summary.gpsDistanceMeters, closeTo(5000.0, 0.5));
        expect(
          indoorTcx.activity.trackpoints.first.elevationMeters,
          closeTo(25.0, 0.5),
        );
        expect(
          indoorTcx.activity.trackpoints.last.elevationMeters,
          closeTo(105.0, 0.5),
        );

        // Verify GPS-backed FIT, TCX, GPX, and KML all export retimed timestamps and altitudes.
        await tester.tap(find.byTooltip('Back to Start'));
        await tester.pumpAndSettle();
        indoorPort.nextPickedFile = PickedSourceFile(
          fileName: 'outdoor_2km.tcx',
          bytes: _utf8(_outdoor2kmTcx),
        );
        await tapSpeedDialAction(tester, const Key('import-source-button'));
        await tester.pump();
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 100)),
        );
        await tester.pumpAndSettle();

        await tester.tap(find.text('Edit & Channels'));
        await tester.pumpAndSettle();
        await tester.enterText(
          find.byKey(const Key('edit-distance-override-field')),
          '3.00',
        );
        await _scrollEditTo(
          tester,
          find.byKey(const Key('edit-elevation-offset-field')),
        );
        await tester.enterText(
          find.byKey(const Key('edit-elevation-gain-field')),
          '60',
        );
        await tester.enterText(
          find.byKey(const Key('edit-elevation-offset-field')),
          '+20',
        );
        await _scrollEditTo(
          tester,
          find.byKey(const Key('pace-overall-sec-field')),
        );
        await tester.enterText(
          find.byKey(const Key('pace-overall-min-field')),
          '4',
        );
        await tester.enterText(
          find.byKey(const Key('pace-overall-sec-field')),
          '30',
        );
        await tester.pumpAndSettle();

        await tester.tap(find.text('Export'));
        await tester.pumpAndSettle();

        await _saveExport(tester, 'Save FIT');
        final outFit = CoreEngine.parseFit(indoorPort.lastSavedBytes!);
        expect(outFit.summary.duration, const Duration(seconds: 810));
        expect(
          outFit.activity.trackpoints.first.elevationMeters,
          closeTo(30.0, 0.5),
        );
        expect(
          outFit.activity.trackpoints.last.elevationMeters,
          closeTo(90.0, 0.5),
        );

        await _selectExportFormat(tester, 'TCX');
        await _saveExport(tester, 'Save TCX');
        final outTcx = CoreEngine.parseTcx(indoorPort.lastSavedBytes!);
        expect(outTcx.summary.duration, const Duration(seconds: 810));
        expect(
          outTcx.activity.trackpoints.first.elevationMeters,
          closeTo(30.0, 0.5),
        );
        expect(
          outTcx.activity.trackpoints.last.elevationMeters,
          closeTo(90.0, 0.5),
        );

        await _selectExportFormat(tester, 'GPX');
        expect(
          find.descendant(
            of: find.byKey(const Key('gpx-distance-override-warning')),
            matching: find.textContaining('skew'),
          ),
          findsOneWidget,
        );
        await _saveExport(tester, 'Save GPX');
        final outGpx = CoreEngine.parseGpx(indoorPort.lastSavedBytes!);
        expect(outGpx.summary.duration, const Duration(seconds: 810));
        expect(
          outGpx.activity.trackpoints.first.elevationMeters,
          closeTo(30.0, 0.2),
        );
        expect(
          outGpx.activity.trackpoints.last.elevationMeters,
          closeTo(90.0, 0.2),
        );

        await _selectExportFormat(tester, 'KML');
        expect(
          find.descendant(
            of: find.byKey(const Key('kml-distance-override-warning')),
            matching: find.textContaining('skew'),
          ),
          findsOneWidget,
        );
        await _saveExport(tester, 'Save KML');
        final outKml = CoreEngine.parseKml(indoorPort.lastSavedBytes!);
        expect(outKml.summary.duration, const Duration(seconds: 810));
        expect(
          outKml.activity.trackpoints.first.elevationMeters,
          closeTo(30.0, 0.2),
        );
        expect(
          outKml.activity.trackpoints.last.elevationMeters,
          closeTo(90.0, 0.2),
        );
      },
    );

    testWidgets(
      'UnitSystem switch reformats elevation and overall pace inputs and surfaces per-split mismatch banner until reset',
      (tester) async {
        final port = _InMemoryPlatformIoPort(
          nextPickedFile: PickedSourceFile(
            fileName: 'two_lap_2500.tcx',
            bytes: _utf8(_twoLap2500mTcx),
          ),
        );

        await _importSource(tester, port);

        await tester.tap(find.text('Edit & Channels'));
        await tester.pumpAndSettle();

        await _scrollEditTo(
          tester,
          find.byKey(const Key('edit-elevation-offset-field')),
        );
        await tester.enterText(
          find.byKey(const Key('edit-elevation-gain-field')),
          '100',
        );
        await tester.enterText(
          find.byKey(const Key('edit-elevation-offset-field')),
          '-30',
        );
        await _scrollEditTo(
          tester,
          find.byKey(const Key('pace-overall-sec-field')),
        );
        await tester.enterText(
          find.byKey(const Key('pace-overall-min-field')),
          '5',
        );
        await tester.enterText(
          find.byKey(const Key('pace-overall-sec-field')),
          '00',
        );
        await tester.pumpAndSettle();

        // Switch UnitSystem to Imperial via Settings.
        await tester.tap(find.byKey(const Key('settings-button')));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Imperial'));
        await tester.pumpAndSettle();
        await tester.tapAt(const Offset(20, 20));
        await tester.pumpAndSettle();

        expect(
          tester
              .widget<TextField>(
                find.byKey(const Key('edit-elevation-gain-field')),
              )
              .controller
              ?.text,
          '328.1',
        );
        expect(
          tester
              .widget<TextField>(
                find.byKey(const Key('edit-elevation-offset-field')),
              )
              .controller
              ?.text,
          '-98.4',
        );
        expect(
          tester
              .widget<TextField>(find.byKey(const Key('pace-overall-min-field')))
              .controller
              ?.text,
          '8',
        );
        expect(
          tester
              .widget<TextField>(find.byKey(const Key('pace-overall-sec-field')))
              .controller
              ?.text,
          '03',
        );

        // Switch back to Metric, enter Per Pace Split override, then switch to Imperial.
        await tester.tap(find.byKey(const Key('settings-button')));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Metric'));
        await tester.pumpAndSettle();
        await tester.tapAt(const Offset(20, 20));
        await tester.pumpAndSettle();

        await tester.tap(find.text('Per Pace Split'));
        await tester.pumpAndSettle();
        await _scrollEditTo(
          tester,
          find.byKey(const Key('pace-split-1-sec-field')),
        );
        await tester.enterText(
          find.byKey(const Key('pace-split-1-min-field')),
          '4',
        );
        await tester.enterText(
          find.byKey(const Key('pace-split-1-sec-field')),
          '30',
        );
        await tester.pumpAndSettle();

        await tester.tap(find.byKey(const Key('settings-button')));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Imperial'));
        await tester.pumpAndSettle();
        await tester.tapAt(const Offset(20, 20));
        await tester.pumpAndSettle();

        await _scrollEditTo(
          tester,
          find.byKey(const Key('pace-split-unit-mismatch-banner')),
          delta: -200.0,
        );
        expect(
          find.byKey(const Key('pace-split-unit-mismatch-banner')),
          findsOneWidget,
        );
        expect(
          tester
              .widget<TextField>(
                find.byKey(const Key('pace-split-1-min-field')),
              )
              .controller
              ?.text,
          '4',
        );

        await tester.tap(find.byKey(const Key('pace-split-reset-unit-button')));
        await tester.pumpAndSettle();
        expect(
          find.byKey(const Key('pace-split-unit-mismatch-banner')),
          findsNothing,
        );
        expect(find.byKey(const Key('pace-split-row-1')), findsOneWidget);
        expect(find.byKey(const Key('pace-split-row-2')), findsOneWidget);
        expect(find.byKey(const Key('pace-split-row-3')), findsNothing);
        expect(
          find.descendant(
            of: find.byKey(const Key('pace-split-row-1')),
            matching: find.text('1.00 mi'),
          ),
          findsOneWidget,
        );
      },
    );
  });

  group('Activity History persistence, Guest Mode, and Health enrichment', () {
    testWidgets(
      'signed-in Account persists elevation and per-Pace Split overrides on immediate Back before debounce and restores across UnitSystem change',
      (tester) async {
        const account = AuthAccount(
          id: 'acct-pace-1',
          email: 'runner@example.com',
          displayName: 'Runner One',
        );
        final authPort = _InMemoryAuthPort(
          isHistoryGatingActive: true,
          initialState: const AuthState.signedIn(account),
          signInAccount: account,
        );
        addTearDown(authPort.dispose);

        final port = _InMemoryPlatformIoPort(
          nextPickedFile: PickedSourceFile(
            fileName: 'two_lap_2500.tcx',
            bytes: _utf8(_twoLap2500mTcx),
          ),
        );

        await _importSource(tester, port, authPort: authPort);

        await tester.tap(find.text('Edit & Channels'));
        await tester.pumpAndSettle();

        // Enter Elevation Override: gain 150 m, offset -20 m.
        await _scrollEditTo(
          tester,
          find.byKey(const Key('edit-elevation-offset-field')),
        );
        await tester.enterText(
          find.byKey(const Key('edit-elevation-gain-field')),
          '150',
        );
        await tester.enterText(
          find.byKey(const Key('edit-elevation-offset-field')),
          '-20',
        );
        await tester.pump();

        // Switch to Per Pace Split and enter Split 1 = 4:30, Split 3 = 5:00.
        await _scrollEditTo(
          tester,
          find.byKey(const Key('pace-override-mode-selector')),
        );
        await tester.tap(find.text('Per Pace Split'));
        await tester.pumpAndSettle();

        await _scrollEditTo(
          tester,
          find.byKey(const Key('pace-split-1-sec-field')),
        );
        await tester.enterText(
          find.byKey(const Key('pace-split-1-min-field')),
          '4',
        );
        await tester.enterText(
          find.byKey(const Key('pace-split-1-sec-field')),
          '30',
        );

        await _scrollEditTo(
          tester,
          find.byKey(const Key('pace-split-3-sec-field')),
        );
        await tester.enterText(
          find.byKey(const Key('pace-split-3-min-field')),
          '5',
        );
        await tester.enterText(
          find.byKey(const Key('pace-split-3-sec-field')),
          '00',
        );
        // Immediately tap Back before the 300 ms debounce timer fires.
        await tester.pump();
        await tester.tap(find.byTooltip('Back to Start'));
        await tester.pumpAndSettle();

        // Retimed duration: 270s (1km @ 4:30) + 360s (1km @ 6:00) + 150s (0.5km @ 5:00) = 780s = 13:00.
        final savedSessions = CoreEngine.decodeRecentSessions(
          port.recentSessionsIndexForAccount(account.id)!,
        );
        expect(savedSessions, hasLength(1));
        final savedSession = savedSessions.single;
        expect(savedSession.duration, const Duration(minutes: 13));
        expect(savedSession.edit.elevationGainOverrideMeters, 150.0);
        expect(savedSession.edit.elevationOffsetMeters, -20.0);
        expect(savedSession.edit.paceOverride?.mode, PaceOverrideMode.perSplit);
        expect(
          savedSession.edit.paceOverride?.splitLengthMeters,
          PaceOverride.metricSplitLengthMeters,
        );
        expect(
          savedSession.edit.paceOverride?.splitPacesSecondsPerKm,
          {1: 270.0, 3: 300.0},
        );

        final sessionCard = find.byKey(
          Key('recent-session-card-${savedSession.id}'),
        );
        expect(sessionCard, findsOneWidget);
        expect(
          find.descendant(of: sessionCard, matching: find.text('13:00')),
          findsOneWidget,
        );

        // Switch app unit preference from metric to imperial in Settings on Start screen.
        await tester.tap(find.byKey(const Key('settings-button')));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Imperial'));
        await tester.pumpAndSettle();
        await tester.tapAt(const Offset(20, 20));
        await tester.pumpAndSettle();

        // Reopen the saved session from Activity History.
        await tester.tap(sessionCard);
        await tester.pump();
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 100)),
        );
        await tester.pumpAndSettle();

        // Verify Overview reflects restored retimed duration & converted elevation gain.
        expect(find.text('13:00'), findsOneWidget);
        expect(find.text('492 ft'), findsOneWidget);

        // Verify Edit & Channels inputs show converted ft values and saved 1 km split mismatch banner.
        await tester.tap(find.text('Edit & Channels'));
        await tester.pumpAndSettle();

        await _scrollEditTo(
          tester,
          find.byKey(const Key('edit-elevation-offset-field')),
        );
        expect(
          tester
              .widget<TextField>(
                find.byKey(const Key('edit-elevation-gain-field')),
              )
              .controller
              ?.text,
          '492.1',
        );
        expect(
          tester
              .widget<TextField>(
                find.byKey(const Key('edit-elevation-offset-field')),
              )
              .controller
              ?.text,
          '-65.6',
        );

        await _scrollEditTo(
          tester,
          find.byKey(const Key('pace-split-unit-mismatch-banner')),
        );
        final mismatchBanner = find.byKey(
          const Key('pace-split-unit-mismatch-banner'),
        );
        expect(mismatchBanner, findsOneWidget);
        expect(
          find.descendant(
            of: mismatchBanner,
            matching: find.textContaining('1 km'),
          ),
          findsOneWidget,
        );
        expect(
          find.descendant(
            of: mismatchBanner,
            matching: find.textContaining('1 mi'),
          ),
          findsWidgets,
        );

        await _scrollEditTo(
          tester,
          find.byKey(const Key('pace-split-3-sec-field')),
        );
        expect(
          tester
              .widget<TextField>(
                find.byKey(const Key('pace-split-1-min-field')),
              )
              .controller
              ?.text,
          '4',
        );
        expect(
          tester
              .widget<TextField>(
                find.byKey(const Key('pace-split-1-sec-field')),
              )
              .controller
              ?.text,
          '30',
        );
        expect(
          tester
              .widget<TextField>(
                find.byKey(const Key('pace-split-3-min-field')),
              )
              .controller
              ?.text,
          '5',
        );
        expect(
          tester
              .widget<TextField>(
                find.byKey(const Key('pace-split-3-sec-field')),
              )
              .controller
              ?.text,
          '00',
        );

        // Tap pace-split-reset-unit-button to switch to 1 mi splits and clear old overrides.
        await _scrollEditTo(
          tester,
          find.byKey(const Key('pace-split-reset-unit-button')),
          delta: -200.0,
        );
        await tester.tap(find.byKey(const Key('pace-split-reset-unit-button')));
        await tester.pumpAndSettle();

        expect(mismatchBanner, findsNothing);
        expect(find.byKey(const Key('pace-split-row-1')), findsOneWidget);
        expect(find.byKey(const Key('pace-split-row-2')), findsOneWidget);
        expect(find.byKey(const Key('pace-split-row-3')), findsNothing);
        expect(
          find.descendant(
            of: find.byKey(const Key('pace-split-row-1')),
            matching: find.text('1.00 mi'),
          ),
          findsOneWidget,
        );
        expect(
          tester
              .widget<TextField>(
                find.byKey(const Key('pace-split-1-min-field')),
              )
              .controller
              ?.text,
          isEmpty,
        );
        expect(
          tester
              .widget<TextField>(
                find.byKey(const Key('pace-split-1-sec-field')),
              )
              .controller
              ?.text,
          isEmpty,
        );
      },
    );

    testWidgets(
      'Guest Mode applies Elevation Override and Pace Override to FIT export without persisting Activity History',
      (tester) async {
        final authPort = _InMemoryAuthPort(
          isHistoryGatingActive: true,
          initialState: const AuthState.guest(),
        );
        addTearDown(authPort.dispose);

        final port = _InMemoryPlatformIoPort(
          nextPickedFile: PickedSourceFile(
            fileName: 'two_lap_2500.tcx',
            bytes: _utf8(_twoLap2500mTcx),
          ),
        );

        await _importSource(tester, port, authPort: authPort);

        await tester.tap(find.text('Edit & Channels'));
        await tester.pumpAndSettle();

        await _scrollEditTo(
          tester,
          find.byKey(const Key('edit-elevation-offset-field')),
        );
        await tester.enterText(
          find.byKey(const Key('edit-elevation-gain-field')),
          '120',
        );
        await tester.enterText(
          find.byKey(const Key('edit-elevation-offset-field')),
          '-10',
        );

        await _scrollEditTo(
          tester,
          find.byKey(const Key('pace-overall-sec-field')),
        );
        await tester.enterText(
          find.byKey(const Key('pace-overall-min-field')),
          '4',
        );
        await tester.enterText(
          find.byKey(const Key('pace-overall-sec-field')),
          '00',
        );
        await tester.pumpAndSettle();

        await tester.tap(find.text('Export'));
        await tester.pumpAndSettle();
        await _saveExport(tester, 'Save FIT');

        expect(port.lastSavedBytes, isNotNull);
        final exported = CoreEngine.parseFit(port.lastSavedBytes!);
        // 2.5 km @ 4:00 /km = 600s = 10:00.
        expect(exported.summary.duration, const Duration(minutes: 10));
        expect(exported.summary.elevationGainMeters, closeTo(120.0, 1.0));
        expect(
          exported.activity.trackpoints.first.elevationMeters,
          closeTo(0.0, 0.5),
        );
        expect(
          exported.activity.trackpoints.last.elevationMeters,
          closeTo(120.0, 0.5),
        );

        // Tap Back and confirm Guest Mode persists no Activity History entry.
        await tester.tap(find.byTooltip('Back to Start'));
        await tester.pumpAndSettle();

        expect(find.text('No recent activities yet'), findsOneWidget);
        expect(port.recentSessionsIndexByAccount, isEmpty);
        expect(
          port.cachedSessionFilesByAccount.values.every((m) => m.isEmpty),
          isTrue,
        );
      },
    );

    testWidgets(
      'Pull Biometrics from Health preserves Elevation Override and Overall Pace Override in Overview and across reopen',
      (tester) async {
        const account = AuthAccount(
          id: 'acct-health-1',
          email: 'health@example.com',
          displayName: 'Health Runner',
        );
        final authPort = _InMemoryAuthPort(
          isHistoryGatingActive: true,
          initialState: const AuthState.signedIn(account),
          signInAccount: account,
        );
        addTearDown(authPort.dispose);

        final t0 = DateTime.utc(2026, 11, 20, 6, 0, 0);
        final port = _InMemoryPlatformIoPort(
          nextPickedFile: PickedSourceFile(
            fileName: 'two_lap_2500.tcx',
            bytes: _utf8(_twoLap2500mTcx),
          ),
          healthAvailability: HealthPlatformAvailability.available,
          biometricsPermission: HealthPermissionStatus.granted,
          biometricsPayload: HealthBiometricsPayload(
            startTime: t0,
            endTime: t0.add(const Duration(minutes: 15)),
            heartRateSamples: [
              HealthHeartRateSample(timestamp: t0, bpm: 148),
              HealthHeartRateSample(
                timestamp: t0.add(const Duration(minutes: 3)),
                bpm: 152,
              ),
              HealthHeartRateSample(
                timestamp: t0.add(const Duration(minutes: 6)),
                bpm: 156,
              ),
              HealthHeartRateSample(
                timestamp: t0.add(const Duration(minutes: 9)),
                bpm: 160,
              ),
              HealthHeartRateSample(
                timestamp: t0.add(const Duration(minutes: 12)),
                bpm: 164,
              ),
              HealthHeartRateSample(
                timestamp: t0.add(const Duration(minutes: 15)),
                bpm: 168,
              ),
            ],
          ),
        );

        await _importSource(tester, port, authPort: authPort);

        await tester.tap(find.text('Edit & Channels'));
        await tester.pumpAndSettle();

        // Set Elevation Override (gain 150 m, offset +20 m) and Overall Pace Override (4:40 /km -> 11:40).
        await _scrollEditTo(
          tester,
          find.byKey(const Key('edit-elevation-offset-field')),
        );
        await tester.enterText(
          find.byKey(const Key('edit-elevation-gain-field')),
          '150',
        );
        await tester.enterText(
          find.byKey(const Key('edit-elevation-offset-field')),
          '20',
        );
        await _scrollEditTo(
          tester,
          find.byKey(const Key('pace-overall-sec-field')),
        );
        await tester.enterText(
          find.byKey(const Key('pace-overall-min-field')),
          '4',
        );
        await tester.enterText(
          find.byKey(const Key('pace-overall-sec-field')),
          '40',
        );
        await tester.pumpAndSettle();

        // Switch to Overview and tap Pull Biometrics from Health.
        await tester.tap(find.text('Overview'));
        await tester.pumpAndSettle();

        final pullBtn = find.byKey(
          const Key('overview-pull-health-biometrics-button'),
        );
        await _scrollOverviewTo(tester, pullBtn);
        await tester.tap(pullBtn);
        await tester.pump();
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 250)),
        );
        await tester.pumpAndSettle();

        expect(
          find.text('Pulled Heart Rate from Health.'),
          findsOneWidget,
        );

        // Scroll back to top of Overview and confirm overrides + pulled HR are all active.
        await _scrollOverviewTo(tester, find.text('Elevation Gain'), delta: -250);
        expect(find.text('11:40'), findsOneWidget);
        expect(find.text('4:40 /km'), findsOneWidget);
        expect(find.text('150 m'), findsOneWidget);
        expect(find.text('158 bpm'), findsOneWidget);

        // Navigate back to Start and reopen the enriched session from Activity History.
        await tester.tap(find.byTooltip('Back to Start'));
        await tester.pumpAndSettle();

        final savedSessions = CoreEngine.decodeRecentSessions(
          port.recentSessionsIndexForAccount(account.id)!,
        );
        expect(savedSessions, hasLength(1));
        final sessionCard = find.byKey(
          Key('recent-session-card-${savedSessions.single.id}'),
        );
        expect(sessionCard, findsOneWidget);
        expect(
          find.descendant(of: sessionCard, matching: find.text('11:40')),
          findsOneWidget,
        );

        await tester.tap(sessionCard);
        await tester.pump();
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 100)),
        );
        await tester.pumpAndSettle();

        // Verify Overview still shows restored overrides and enriched HR after reopen.
        expect(find.text('11:40'), findsOneWidget);
        expect(find.text('4:40 /km'), findsOneWidget);
        expect(find.text('150 m'), findsOneWidget);
        expect(find.text('158 bpm'), findsOneWidget);

        // Verify Edit & Channels fields still reflect the persisted overrides.
        await tester.tap(find.text('Edit & Channels'));
        await tester.pumpAndSettle();

        await _scrollEditTo(
          tester,
          find.byKey(const Key('edit-elevation-offset-field')),
        );
        expect(
          tester
              .widget<TextField>(
                find.byKey(const Key('edit-elevation-gain-field')),
              )
              .controller
              ?.text,
          '150',
        );
        expect(
          tester
              .widget<TextField>(
                find.byKey(const Key('edit-elevation-offset-field')),
              )
              .controller
              ?.text,
          '20',
        );

        await _scrollEditTo(
          tester,
          find.byKey(const Key('pace-overall-sec-field')),
        );
        expect(
          tester
              .widget<TextField>(find.byKey(const Key('pace-overall-min-field')))
              .controller
              ?.text,
          '4',
        );
        expect(
          tester
              .widget<TextField>(find.byKey(const Key('pace-overall-sec-field')))
              .controller
              ?.text,
          '40',
        );
      },
    );

    testWidgets(
      'reopening Overall-only session after Metric->Imperial has no split mismatch and clearing/resetting mismatched splits realigns to current UnitSystem',
      (tester) async {
        const account = AuthAccount(
          id: 'acct-overall-only-1',
          email: 'overall@example.com',
          displayName: 'Overall Runner',
        );
        final authPort = _InMemoryAuthPort(
          isHistoryGatingActive: true,
          initialState: const AuthState.signedIn(account),
          signInAccount: account,
        );
        addTearDown(authPort.dispose);

        final port = _InMemoryPlatformIoPort(
          nextPickedFile: PickedSourceFile(
            fileName: 'two_lap_2500.tcx',
            bytes: _utf8(_twoLap2500mTcx),
          ),
        );

        await _importSource(tester, port, authPort: authPort);

        await tester.tap(find.text('Edit & Channels'));
        await tester.pumpAndSettle();

        // Save an Overall-only Pace Override in Metric (no per-split overrides).
        await _scrollEditTo(
          tester,
          find.byKey(const Key('pace-overall-sec-field')),
        );
        await tester.enterText(
          find.byKey(const Key('pace-overall-min-field')),
          '5',
        );
        await tester.enterText(
          find.byKey(const Key('pace-overall-sec-field')),
          '00',
        );
        await tester.pump();

        await tester.tap(find.byTooltip('Back to Start'));
        await tester.pumpAndSettle();

        final savedSessions = CoreEngine.decodeRecentSessions(
          port.recentSessionsIndexForAccount(account.id)!,
        );
        expect(savedSessions, hasLength(1));
        final savedSession = savedSessions.single;
        expect(savedSession.edit.paceOverride?.mode, PaceOverrideMode.overall);
        expect(savedSession.edit.paceOverride?.splitPacesSecondsPerKm, isEmpty);

        // Switch app UnitSystem from Metric to Imperial on Start screen.
        await tester.tap(find.byKey(const Key('settings-button')));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Imperial'));
        await tester.pumpAndSettle();
        await tester.tapAt(const Offset(20, 20));
        await tester.pumpAndSettle();

        // Reopen the Overall-only saved session under Imperial.
        await tester.tap(
          find.byKey(Key('recent-session-card-${savedSession.id}')),
        );
        await tester.pump();
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 100)),
        );
        await tester.pumpAndSettle();

        await tester.tap(find.text('Edit & Channels'));
        await tester.pumpAndSettle();

        // Toggle to Per Pace Split -> should render 1 mi slices with NO mismatch banner.
        await _scrollEditTo(
          tester,
          find.byKey(const Key('pace-override-mode-selector')),
        );
        await tester.tap(find.text('Per Pace Split'));
        await tester.pumpAndSettle();

        expect(
          find.byKey(const Key('pace-split-unit-mismatch-banner')),
          findsNothing,
        );
        await _scrollEditTo(
          tester,
          find.byKey(const Key('pace-split-row-2')),
        );
        expect(find.byKey(const Key('pace-split-row-1')), findsOneWidget);
        expect(find.byKey(const Key('pace-split-row-2')), findsOneWidget);
        expect(find.byKey(const Key('pace-split-row-3')), findsNothing);
        expect(
          find.descendant(
            of: find.byKey(const Key('pace-split-row-1')),
            matching: find.text('1.00 mi'),
          ),
          findsOneWidget,
        );

        // Create a genuine per-split unit mismatch (Metric splits, then switch to Imperial)
        // and verify Clear All clears the banner and realigns slices to 1 mi.
        await tester.tap(find.byKey(const Key('settings-button')));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Metric'));
        await tester.pumpAndSettle();
        await tester.tapAt(const Offset(20, 20));
        await tester.pumpAndSettle();

        await _scrollEditTo(
          tester,
          find.byKey(const Key('pace-split-1-sec-field')),
          delta: -200.0,
        );
        await tester.enterText(
          find.byKey(const Key('pace-split-1-min-field')),
          '4',
        );
        await tester.enterText(
          find.byKey(const Key('pace-split-1-sec-field')),
          '30',
        );
        await _scrollEditTo(
          tester,
          find.byKey(const Key('pace-split-3-sec-field')),
        );
        await tester.enterText(
          find.byKey(const Key('pace-split-3-min-field')),
          '5',
        );
        await tester.enterText(
          find.byKey(const Key('pace-split-3-sec-field')),
          '00',
        );
        await tester.pumpAndSettle();

        await tester.tap(find.byKey(const Key('settings-button')));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Imperial'));
        await tester.pumpAndSettle();
        await tester.tapAt(const Offset(20, 20));
        await tester.pumpAndSettle();

        await _scrollEditTo(
          tester,
          find.byKey(const Key('pace-split-unit-mismatch-banner')),
          delta: -200.0,
        );
        expect(
          find.byKey(const Key('pace-split-unit-mismatch-banner')),
          findsOneWidget,
        );

        await _scrollEditTo(
          tester,
          find.byKey(const Key('clear-all-pace-splits-button')),
          delta: -200.0,
        );
        await tester.tap(find.byKey(const Key('clear-all-pace-splits-button')));
        await tester.pumpAndSettle();

        expect(
          find.byKey(const Key('pace-split-unit-mismatch-banner')),
          findsNothing,
        );
        expect(find.byKey(const Key('pace-split-row-1')), findsOneWidget);
        expect(find.byKey(const Key('pace-split-row-2')), findsOneWidget);
        expect(find.byKey(const Key('pace-split-row-3')), findsNothing);
        expect(
          find.descendant(
            of: find.byKey(const Key('pace-split-row-1')),
            matching: find.text('1.00 mi'),
          ),
          findsOneWidget,
        );

        // Repeat mismatch with two splits and verify resetting the last remaining split
        // clears the mismatch banner and realigns slices to 1 mi.
        await tester.tap(find.byKey(const Key('settings-button')));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Metric'));
        await tester.pumpAndSettle();
        await tester.tapAt(const Offset(20, 20));
        await tester.pumpAndSettle();

        await _scrollEditTo(
          tester,
          find.byKey(const Key('pace-split-1-sec-field')),
        );
        await tester.enterText(
          find.byKey(const Key('pace-split-1-min-field')),
          '4',
        );
        await tester.enterText(
          find.byKey(const Key('pace-split-1-sec-field')),
          '30',
        );
        await _scrollEditTo(
          tester,
          find.byKey(const Key('pace-split-2-sec-field')),
        );
        await tester.enterText(
          find.byKey(const Key('pace-split-2-min-field')),
          '4',
        );
        await tester.enterText(
          find.byKey(const Key('pace-split-2-sec-field')),
          '45',
        );
        await tester.pumpAndSettle();

        await tester.tap(find.byKey(const Key('settings-button')));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Imperial'));
        await tester.pumpAndSettle();
        await tester.tapAt(const Offset(20, 20));
        await tester.pumpAndSettle();

        await _scrollEditTo(
          tester,
          find.byKey(const Key('pace-split-unit-mismatch-banner')),
          delta: -200.0,
        );
        expect(
          find.byKey(const Key('pace-split-unit-mismatch-banner')),
          findsOneWidget,
        );

        // Resetting Split 1 leaves Split 2 overridden, so mismatch banner remains.
        await _scrollEditTo(
          tester,
          find.byKey(const Key('pace-split-1-reset-button')),
        );
        await tester.tap(find.byKey(const Key('pace-split-1-reset-button')));
        await tester.pumpAndSettle();
        await _scrollEditTo(
          tester,
          find.byKey(const Key('pace-split-unit-mismatch-banner')),
          delta: -200.0,
        );
        expect(
          find.byKey(const Key('pace-split-unit-mismatch-banner')),
          findsOneWidget,
        );

        // Resetting the last remaining split (Split 2) clears the banner and realigns to 1 mi.
        await _scrollEditTo(
          tester,
          find.byKey(const Key('pace-split-2-reset-button')),
        );
        await tester.tap(find.byKey(const Key('pace-split-2-reset-button')));
        await tester.pumpAndSettle();

        expect(
          find.byKey(const Key('pace-split-unit-mismatch-banner')),
          findsNothing,
        );
        await _scrollEditTo(
          tester,
          find.byKey(const Key('pace-split-row-1')),
          delta: -200.0,
        );
        expect(find.byKey(const Key('pace-split-row-1')), findsOneWidget);
        expect(find.byKey(const Key('pace-split-row-2')), findsOneWidget);
        expect(find.byKey(const Key('pace-split-row-3')), findsNothing);
        expect(
          find.descendant(
            of: find.byKey(const Key('pace-split-row-1')),
            matching: find.text('1.00 mi'),
          ),
          findsOneWidget,
        );
      },
    );

    testWidgets(
      'override inputs skip redundant session edits when canonical override value is unchanged',
      (tester) async {
        final parseResult = CoreEngine.parseTcx(_utf8(_twoLap2500mTcx));
        final port = _InMemoryPlatformIoPort();
        var sessionEditCount = 0;

        await tester.pumpWidget(
          MaterialApp(
            home: WorkbenchScreen(
              sourceFileName: 'two_lap_2500.tcx',
              initialResult: parseResult,
              platformIoPort: port,
              onClose: () {},
              onSessionEdited: (_) => sessionEditCount++,
            ),
          ),
        );
        await tester.pumpAndSettle();

        await tester.tap(find.text('Edit & Channels'));
        await tester.pumpAndSettle();

        // Typing invalid / no-op values when overrides are null should not emit session edits.
        await tester.enterText(
          find.byKey(const Key('edit-distance-override-field')),
          'abc',
        );
        await _scrollEditTo(
          tester,
          find.byKey(const Key('edit-elevation-offset-field')),
        );
        await tester.enterText(
          find.byKey(const Key('edit-elevation-gain-field')),
          '-5',
        );
        await tester.enterText(
          find.byKey(const Key('edit-elevation-offset-field')),
          '-',
        );
        await _scrollEditTo(
          tester,
          find.byKey(const Key('pace-overall-sec-field')),
        );
        await tester.enterText(
          find.byKey(const Key('pace-overall-min-field')),
          '0',
        );
        await tester.enterText(
          find.byKey(const Key('pace-overall-sec-field')),
          '00',
        );
        await tester.pump(const Duration(milliseconds: 400));

        expect(
          find.byKey(const Key('pace-overall-error-text')),
          findsOneWidget,
        );
        expect(sessionEditCount, 0);

        // Entering a valid overall pace fires one session edit; re-entering equivalent text does not.
        await tester.enterText(
          find.byKey(const Key('pace-overall-min-field')),
          '5',
        );
        await tester.pump(const Duration(milliseconds: 400));
        expect(sessionEditCount, 1);

        await tester.enterText(
          find.byKey(const Key('pace-overall-min-field')),
          '05',
        );
        await tester.pump(const Duration(milliseconds: 400));
        expect(sessionEditCount, 1);

        // Entering 0:00 in a split row shows error text without emitting a session edit.
        await tester.tap(find.text('Per Pace Split'));
        await tester.pumpAndSettle();
        final countAfterModeSwitch = sessionEditCount;

        await _scrollEditTo(
          tester,
          find.byKey(const Key('pace-split-1-sec-field')),
        );
        await tester.enterText(
          find.byKey(const Key('pace-split-1-min-field')),
          '0',
        );
        await tester.enterText(
          find.byKey(const Key('pace-split-1-sec-field')),
          '00',
        );
        await tester.pump(const Duration(milliseconds: 400));

        expect(
          find.descendant(
            of: find.byKey(const Key('pace-split-row-1')),
            matching: find.text('Pace must be greater than 0:00'),
          ),
          findsOneWidget,
        );
        expect(sessionEditCount, countAfterModeSwitch);
      },
    );

    testWidgets(
      'barometric creator switch defaults on for GPX export, honors toggling off, persists across Activity History reopen, and disables when Device Info is cleared',
      (tester) async {
        final authPort = _InMemoryAuthPort(
          isHistoryGatingActive: true,
          initialState: const AuthState.signedIn(
            AuthAccount(
              id: 'uid-baro',
              email: 'runner@example.com',
              displayName: 'Track Runner',
            ),
          ),
        );
        addTearDown(authPort.dispose);

        final port = _InMemoryPlatformIoPort(
          nextPickedFile: PickedSourceFile(
            fileName: 'track.gpx',
            bytes: _utf8(_missingElevationGpx),
          ),
        );

        await _importSource(tester, port, authPort: authPort);

        // Go to Edit & Channels tab
        await tester.tap(find.text('Edit & Channels'));
        await tester.pumpAndSettle();

        final baroSwitchFinder = find.byKey(
          const Key('elevation-barometric-creator-switch'),
        );
        expect(baroSwitchFinder, findsNothing);

        // Enter Target Elevation Gain = 0 -> switch appears ON by default
        await _scrollEditTo(
          tester,
          find.byKey(const Key('edit-elevation-gain-field')),
        );
        await tester.enterText(
          find.byKey(const Key('edit-elevation-gain-field')),
          '0',
        );
        await tester.pumpAndSettle();
        expect(baroSwitchFinder, findsOneWidget);
        expect(tester.widget<SwitchListTile>(baroSwitchFinder).value, isTrue);

        // Export GPX -> creator includes "with barometer"
        await tester.tap(find.text('Export'));
        await tester.pumpAndSettle();
        await _selectExportFormat(tester, 'GPX');
        await _saveExport(tester, 'Save GPX');

        final defaultGpxDoc = XmlDocument.parse(
          utf8.decode(port.lastSavedBytes!),
        );
        expect(
          defaultGpxDoc.rootElement.getAttribute('creator'),
          'FlatGPS with barometer',
        );

        // Toggle barometric creator switch OFF and export again
        await tester.tap(find.text('Edit & Channels'));
        await tester.pumpAndSettle();
        await _scrollEditTo(tester, baroSwitchFinder);
        await tester.tap(baroSwitchFinder);
        await tester.pumpAndSettle();
        expect(tester.widget<SwitchListTile>(baroSwitchFinder).value, isFalse);

        await tester.tap(find.text('Export'));
        await tester.pumpAndSettle();
        await _selectExportFormat(tester, 'GPX');
        await _saveExport(tester, 'Save GPX');

        final disabledGpxDoc = XmlDocument.parse(
          utf8.decode(port.lastSavedBytes!),
        );
        expect(disabledGpxDoc.rootElement.getAttribute('creator'), 'FlatGPS');

        // Navigate back to Home and reopen from Activity History -> switch stays OFF
        await tester.tap(find.byTooltip('Back to Start'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Flat Run'));
        await tester.pump();
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 100)),
        );
        await tester.pumpAndSettle();

        await tester.tap(find.text('Edit & Channels'));
        await tester.pumpAndSettle();
        await _scrollEditTo(tester, baroSwitchFinder);
        expect(tester.widget<SwitchListTile>(baroSwitchFinder).value, isFalse);

        // Turn back ON, then clear Device / Creator Info -> switch disables and GPX falls back to "GPX Lab"
        await tester.tap(baroSwitchFinder);
        await tester.pumpAndSettle();
        expect(tester.widget<SwitchListTile>(baroSwitchFinder).value, isTrue);

        await _scrollEditTo(
          tester,
          find.byKey(const Key('clear-device-info-button')),
        );
        await tester.tap(find.byKey(const Key('clear-device-info-button')));
        await tester.pumpAndSettle();

        await _scrollEditTo(tester, baroSwitchFinder, delta: -200.0);
        expect(
          tester.widget<SwitchListTile>(baroSwitchFinder).onChanged,
          isNull,
        );

        await tester.tap(find.text('Export'));
        await tester.pumpAndSettle();
        await _selectExportFormat(tester, 'GPX');
        await _saveExport(tester, 'Save GPX');

        final clearedDeviceDoc = XmlDocument.parse(
          utf8.decode(port.lastSavedBytes!),
        );
        expect(clearedDeviceDoc.rootElement.getAttribute('creator'), 'GPX Lab');
      },
    );
  });
}
