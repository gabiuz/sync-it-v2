import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gpx_lab/app/activity_formatters.dart';
import 'package:gpx_lab/app/elevation_override_card.dart';
import 'package:gpx_lab/app/pace_override_card.dart';
import 'package:gpx_lab/core/core_engine.dart';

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

        await tester.tap(find.byKey(const Key('clear-all-pace-splits-button')));
        expect(clearAllCount, 1);

        await tester.tap(find.byKey(const Key('pace-split-reset-unit-button')));
        expect(resetUnitCount, 1);
      },
    );
  });
}
