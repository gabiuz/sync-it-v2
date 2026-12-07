import 'package:flutter_test/flutter_test.dart';
import 'package:gpx_lab/core/core_engine.dart';

RecentSession _makeSession({
  required String id,
  required DateTime updatedAt,
  DateTime? createdAt,
  RecentSessionMode mode = RecentSessionMode.single,
  String title = 'Morning Run',
  SportType sportType = SportType.running,
  double distanceMeters = 5020.0,
  Duration duration = const Duration(minutes: 25, seconds: 10),
  RecentSessionStatus status = RecentSessionStatus.imported,
  ExportFormat? lastExportFormat,
  ActivityEdit edit = const ActivityEdit(),
  BlendConfiguration? blendConfig,
  StitchConfiguration? stitchConfig,
  List<RecentSessionSourceRef>? sources,
}) {
  return RecentSession(
    id: id,
    mode: mode,
    sources: sources ??
        const [
          RecentSessionSourceRef(
            fileName: 'morning_run.gpx',
            storedFileName: '0_morning_run.gpx',
          ),
        ],
    title: title,
    sportType: sportType,
    activityStartTime: DateTime.utc(2026, 11, 19, 6, 30),
    distanceMeters: distanceMeters,
    duration: duration,
    createdAt: createdAt ?? updatedAt,
    updatedAt: updatedAt,
    status: status,
    lastExportFormat: lastExportFormat,
    edit: edit,
    blendConfig: blendConfig,
    stitchConfig: stitchConfig,
  );
}

void main() {
  group('RecentSession Core Engine Seam', () {
    test('round-trips single, blended, and stitched sessions with full edits and configs via JSON', () {
      final single = _makeSession(
        id: 'sess-single',
        updatedAt: DateTime.utc(2026, 11, 19, 8, 0),
        title: 'Edited Tempo Run',
        sportType: SportType.running,
        distanceMeters: 10000.0,
        duration: const Duration(minutes: 42, seconds: 15),
        status: RecentSessionStatus.exported,
        lastExportFormat: ExportFormat.fit,
        edit: const ActivityEdit(
          title: 'Edited Tempo Run',
          description: 'Negative splits',
          sportType: SportType.running,
          distanceOverrideMeters: 10000.0,
          caloriesOverride: 620,
          clearCalories: false,
          deviceInfoOverride: 'Garmin Forerunner 265',
          clearDeviceInfo: false,
          strippedChannels: {
            StrippableChannel.heartRate,
            StrippableChannel.temperature,
          },
        ),
      );

      final blended = _makeSession(
        id: 'sess-blend',
        updatedAt: DateTime.utc(2026, 11, 19, 9, 0),
        mode: RecentSessionMode.blended,
        title: 'Blended Ride',
        sportType: SportType.cycling,
        status: RecentSessionStatus.edited,
        sources: const [
          RecentSessionSourceRef(
            fileName: 'watch.fit',
            storedFileName: '0_watch.fit',
          ),
          RecentSessionSourceRef(
            fileName: 'strap.tcx',
            storedFileName: '1_strap.tcx',
          ),
        ],
        edit: const ActivityEdit(
          clearCalories: true,
          clearDeviceInfo: true,
        ),
        blendConfig: const BlendConfiguration(
          baseSourceId: 'source-0',
          channelSources: {
            Channel.gps: 'source-0',
            Channel.heartRate: 'source-1',
            Channel.power: null,
          },
          lapsSourceId: 'source-0',
          caloriesSourceId: 'source-1',
          sportTypeSourceId: 'source-0',
          deviceInfoSourceId: 'source-1',
        ),
      );

      final stitched = _makeSession(
        id: 'sess-stitch',
        updatedAt: DateTime.utc(2026, 11, 19, 10, 0),
        mode: RecentSessionMode.stitched,
        title: 'Long Trail Stitch',
        sportType: SportType.hiking,
        status: RecentSessionStatus.imported,
        sources: const [
          RecentSessionSourceRef(
            fileName: 'part1.gpx',
            storedFileName: '0_part1.gpx',
          ),
          RecentSessionSourceRef(
            fileName: 'part2.gpx',
            storedFileName: '1_part2.gpx',
          ),
        ],
        stitchConfig: const StitchConfiguration(removeGap: true),
      );

      final encoded = CoreEngine.encodeRecentSessions([single, blended, stitched]);
      final decoded = CoreEngine.decodeRecentSessions(encoded);

      // Decoded list is sorted most-recently-updated first.
      expect(decoded.map((s) => s.id).toList(), [
        'sess-stitch',
        'sess-blend',
        'sess-single',
      ]);

      final dSingle = decoded[2];
      expect(dSingle.mode, RecentSessionMode.single);
      expect(dSingle.mode.badgeLabel, isNull);
      expect(dSingle.status, RecentSessionStatus.exported);
      expect(dSingle.lastExportFormat, ExportFormat.fit);
      expect(dSingle.statusLabel, 'Exported FIT');
      expect(dSingle.edit.title, 'Edited Tempo Run');
      expect(dSingle.edit.description, 'Negative splits');
      expect(dSingle.edit.sportType, SportType.running);
      expect(dSingle.edit.distanceOverrideMeters, 10000.0);
      expect(dSingle.edit.caloriesOverride, 620);
      expect(dSingle.edit.clearCalories, isFalse);
      expect(dSingle.edit.deviceInfoOverride, 'Garmin Forerunner 265');
      expect(dSingle.edit.clearDeviceInfo, isFalse);
      expect(
        dSingle.edit.strippedChannels,
        {StrippableChannel.heartRate, StrippableChannel.temperature},
      );

      final dBlend = decoded[1];
      expect(dBlend.mode, RecentSessionMode.blended);
      expect(dBlend.mode.badgeLabel, 'Blended');
      expect(dBlend.statusLabel, 'Edited');
      expect(dBlend.sources.length, 2);
      expect(dBlend.sources[1].fileName, 'strap.tcx');
      expect(dBlend.edit.clearCalories, isTrue);
      expect(dBlend.edit.clearDeviceInfo, isTrue);
      expect(dBlend.blendConfig?.baseSourceId, 'source-0');
      expect(dBlend.blendConfig?.channelSources[Channel.heartRate], 'source-1');
      expect(dBlend.blendConfig?.channelSources.containsKey(Channel.power), isTrue);
      expect(dBlend.blendConfig?.channelSources[Channel.power], isNull);
      expect(dBlend.blendConfig?.caloriesSourceId, 'source-1');

      final dStitch = decoded[0];
      expect(dStitch.mode, RecentSessionMode.stitched);
      expect(dStitch.mode.badgeLabel, 'Stitched');
      expect(dStitch.statusLabel, 'Imported');
      expect(dStitch.stitchConfig?.removeGap, isTrue);
    });

    test('upsert updates an existing session in place without creating duplicates and moves it to top', () {
      final first = _makeSession(
        id: 'sess-1',
        title: 'First Run',
        updatedAt: DateTime.utc(2026, 11, 19, 8, 0),
        status: RecentSessionStatus.imported,
      );
      final second = _makeSession(
        id: 'sess-2',
        title: 'Second Run',
        updatedAt: DateTime.utc(2026, 11, 19, 9, 0),
        status: RecentSessionStatus.imported,
      );

      var list = CoreEngine.upsertRecentSession(const [], first).sessions;
      list = CoreEngine.upsertRecentSession(list, second).sessions;
      expect(list.map((s) => s.id).toList(), ['sess-2', 'sess-1']);

      final updatedFirst = first.copyWith(
        title: 'First Run (Edited)',
        distanceMeters: 5100.0,
        status: RecentSessionStatus.exported,
        lastExportFormat: ExportFormat.tcx,
        updatedAt: DateTime.utc(2026, 11, 19, 10, 0),
      );
      final result = CoreEngine.upsertRecentSession(list, updatedFirst);

      expect(result.pruned, isEmpty);
      expect(result.sessions.length, 2);
      expect(result.sessions.first.id, 'sess-1');
      expect(result.sessions.first.title, 'First Run (Edited)');
      expect(result.sessions.first.distanceMeters, 5100.0);
      expect(result.sessions.first.statusLabel, 'Exported TCX');
    });

    test('enforces 15-item cap sorted by most recently updated and reports pruned sessions', () {
      var list = <RecentSession>[];
      final baseTime = DateTime.utc(2026, 11, 1, 8, 0);

      for (var i = 1; i <= 15; i++) {
        final session = _makeSession(
          id: 'sess-$i',
          title: 'Run $i',
          updatedAt: baseTime.add(Duration(hours: i)),
        );
        final res = CoreEngine.upsertRecentSession(list, session);
        expect(res.pruned, isEmpty);
        list = res.sessions;
      }

      expect(list.length, CoreEngine.maxRecentSessions);
      expect(list.first.id, 'sess-15');
      expect(list.last.id, 'sess-1');

      // Adding a 16th session prunes the oldest (sess-1).
      final sixteenth = _makeSession(
        id: 'sess-16',
        title: 'Run 16',
        updatedAt: baseTime.add(const Duration(hours: 16)),
      );
      final res16 = CoreEngine.upsertRecentSession(list, sixteenth);
      expect(res16.sessions.length, 15);
      expect(res16.sessions.first.id, 'sess-16');
      expect(res16.sessions.last.id, 'sess-2');
      expect(res16.pruned.map((s) => s.id).toList(), ['sess-1']);

      // Re-opening/editing sess-2 promotes it to top so sess-3 becomes oldest.
      final reopened2 = res16.sessions.last.copyWith(
        updatedAt: baseTime.add(const Duration(hours: 17)),
      );
      final resReopen = CoreEngine.upsertRecentSession(res16.sessions, reopened2);
      expect(resReopen.pruned, isEmpty);
      expect(resReopen.sessions.first.id, 'sess-2');
      expect(resReopen.sessions.last.id, 'sess-3');

      // Adding a 17th session now prunes sess-3, keeping sess-2.
      final seventeenth = _makeSession(
        id: 'sess-17',
        title: 'Run 17',
        updatedAt: baseTime.add(const Duration(hours: 18)),
      );
      final res17 = CoreEngine.upsertRecentSession(resReopen.sessions, seventeenth);
      expect(res17.sessions.length, 15);
      expect(res17.pruned.map((s) => s.id).toList(), ['sess-3']);
      expect(res17.sessions.any((s) => s.id == 'sess-2'), isTrue);
    });

    test('removes a session by id and tolerates corrupt JSON defensively', () {
      final a = _makeSession(id: 'a', updatedAt: DateTime.utc(2026, 11, 19, 8));
      final b = _makeSession(id: 'b', updatedAt: DateTime.utc(2026, 11, 19, 9));
      final remaining = CoreEngine.removeRecentSession([b, a], 'b');
      expect(remaining.map((s) => s.id).toList(), ['a']);

      expect(CoreEngine.decodeRecentSessions('not-valid-json'), isEmpty);
      expect(CoreEngine.decodeRecentSessions('{}'), isEmpty);

      // A single corrupt entry in the array is skipped without losing valid ones.
      final validEncoded = CoreEngine.encodeRecentSessions([a]);
      final withCorrupt = validEncoded.replaceFirst(
        '"sessions":[',
        '"sessions":[{"id":"bad","blendConfig":{"baseSourceId":"s0","channelSources":{"gps":123}}},',
      );
      final decoded = CoreEngine.decodeRecentSessions(withCorrupt);
      expect(decoded.map((s) => s.id).toList(), ['a']);
    });

    test('sanitizes negative and non-numeric distances when decoding JSON', () {
      const payload = '''
{
  "version": 1,
  "sessions": [
    {
      "id": "neg-dist",
      "mode": "single",
      "sources": [{"fileName": "a.gpx", "storedFileName": "0_a.gpx"}],
      "title": "Negative Distances",
      "sportType": "running",
      "activityStartTime": "2026-11-19T06:30:00Z",
      "distanceMeters": -50.0,
      "durationMs": 60000,
      "createdAt": "2026-11-19T08:00:00Z",
      "updatedAt": "2026-11-19T08:00:00Z",
      "status": "edited",
      "edit": {
        "distanceOverrideMeters": -100.0
      }
    },
    {
      "id": "bad-type-dist",
      "mode": "single",
      "sources": [{"fileName": "b.gpx", "storedFileName": "0_b.gpx"}],
      "title": "Non-Numeric Distances",
      "sportType": "running",
      "activityStartTime": "2026-11-19T06:30:00Z",
      "distanceMeters": "not-a-number",
      "durationMs": 60000,
      "createdAt": "2026-11-19T07:00:00Z",
      "updatedAt": "2026-11-19T07:00:00Z",
      "status": "edited",
      "edit": {
        "distanceOverrideMeters": "bad"
      }
    }
  ]
}
''';

      final decoded = CoreEngine.decodeRecentSessions(payload);
      expect(decoded, hasLength(2));
      expect(decoded[0].id, 'neg-dist');
      expect(decoded[0].distanceMeters, 0.0);
      expect(decoded[0].edit.distanceOverrideMeters, isNull);

      expect(decoded[1].id, 'bad-type-dist');
      expect(decoded[1].distanceMeters, 0.0);
      expect(decoded[1].edit.distanceOverrideMeters, isNull);
    });

    test('bounds distanceOverrideMeters, splitLengthMeters, and splitIndex when decoding JSON', () {
      const payload = '''
{
  "version": 1,
  "sessions": [
    {
      "id": "bounded-overrides",
      "mode": "single",
      "sources": [{"fileName": "a.gpx", "storedFileName": "0_a.gpx"}],
      "title": "Bounded Overrides",
      "sportType": "running",
      "activityStartTime": "2026-11-19T06:30:00Z",
      "distanceMeters": 5000.0,
      "durationMs": 1500000,
      "createdAt": "2026-11-19T08:00:00Z",
      "updatedAt": "2026-11-19T08:00:00Z",
      "status": "edited",
      "edit": {
        "distanceOverrideMeters": 600000.0,
        "paceOverride": {
          "mode": "perSplit",
          "splitLengthMeters": 50.0,
          "splitPacesSecondsPerKm": {
            "1": 300.0,
            "500": 310.0,
            "501": 320.0
          }
        }
      }
    }
  ]
}
''';

      final decoded = CoreEngine.decodeRecentSessions(payload);
      expect(decoded, hasLength(1));
      final edit = decoded.single.edit;
      expect(edit.distanceOverrideMeters, isNull);
      expect(edit.paceOverride, isNotNull);
      expect(
        edit.paceOverride!.splitLengthMeters,
        PaceOverride.metricSplitLengthMeters,
      );
      expect(edit.paceOverride!.splitPacesSecondsPerKm, {1: 300.0, 500: 310.0});
      expect(
        edit.paceOverride!.splitPacesSecondsPerKm.containsKey(501),
        isFalse,
      );
    });
  });
}
