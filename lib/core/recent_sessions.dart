import 'dart:convert';

import 'models.dart';
import 'summary_calculator.dart';

T? _enumByName<T extends Enum>(List<T> values, Object? raw) {
  if (raw is! String) return null;
  for (final value in values) {
    if (value.name == raw) return value;
  }
  return null;
}

/// How a [RecentSession] was constructed from Source File(s).
enum RecentSessionMode {
  single(null),
  blended('Blended'),
  stitched('Stitched');

  const RecentSessionMode(this.badgeLabel);

  /// Optional mode tag shown on a Recent Session card (`null` for single).
  final String? badgeLabel;

  static RecentSessionMode fromName(Object? raw) =>
      _enumByName(RecentSessionMode.values, raw) ?? RecentSessionMode.single;
}

/// Lifecycle status displayed as a pill on a [RecentSession] card.
enum RecentSessionStatus {
  imported,
  edited,
  exported;

  static RecentSessionStatus fromName(Object? raw) =>
      _enumByName(RecentSessionStatus.values, raw) ??
      RecentSessionStatus.imported;
}

/// Reference to a cached Source File persisted under a [RecentSession].
class RecentSessionSourceRef {
  const RecentSessionSourceRef({
    required this.fileName,
    required this.storedFileName,
  });

  final String fileName;
  final String storedFileName;

  Map<String, Object?> toJson() => {
        'fileName': fileName,
        'storedFileName': storedFileName,
      };

  static RecentSessionSourceRef? fromJson(Object? raw) {
    if (raw is! Map) return null;
    final fileName = raw['fileName'];
    final storedFileName = raw['storedFileName'];
    if (fileName is! String ||
        fileName.isEmpty ||
        storedFileName is! String ||
        storedFileName.isEmpty) {
      return null;
    }
    return RecentSessionSourceRef(
      fileName: fileName,
      storedFileName: storedFileName,
    );
  }
}

/// Persisted metadata, edits, and combination config for a locally cached
/// Workbench session.
class RecentSession {
  const RecentSession({
    required this.id,
    required this.mode,
    required this.sources,
    required this.title,
    required this.sportType,
    required this.activityStartTime,
    required this.distanceMeters,
    required this.duration,
    required this.createdAt,
    required this.updatedAt,
    required this.status,
    this.lastExportFormat,
    this.edit = const ActivityEdit(),
    this.blendConfig,
    this.stitchConfig,
  });

  final String id;
  final RecentSessionMode mode;
  final List<RecentSessionSourceRef> sources;
  final String title;
  final SportType sportType;
  final DateTime activityStartTime;
  final double distanceMeters;
  final Duration duration;
  final DateTime createdAt;
  final DateTime updatedAt;
  final RecentSessionStatus status;
  final ExportFormat? lastExportFormat;
  final ActivityEdit edit;
  final BlendConfiguration? blendConfig;
  final StitchConfiguration? stitchConfig;

  /// Human-readable status pill label (`Imported`, `Edited`, `Exported FIT`, …).
  String get statusLabel {
    if (status == RecentSessionStatus.exported && lastExportFormat != null) {
      return 'Exported ${lastExportFormat!.extension.toUpperCase()}';
    }
    if (status == RecentSessionStatus.edited) {
      return 'Edited';
    }
    return 'Imported';
  }

  RecentSession copyWith({
    String? id,
    RecentSessionMode? mode,
    List<RecentSessionSourceRef>? sources,
    String? title,
    SportType? sportType,
    DateTime? activityStartTime,
    double? distanceMeters,
    Duration? duration,
    DateTime? createdAt,
    DateTime? updatedAt,
    RecentSessionStatus? status,
    ExportFormat? lastExportFormat,
    bool clearLastExportFormat = false,
    ActivityEdit? edit,
    BlendConfiguration? blendConfig,
    StitchConfiguration? stitchConfig,
  }) {
    return RecentSession(
      id: id ?? this.id,
      mode: mode ?? this.mode,
      sources: sources ?? this.sources,
      title: title ?? this.title,
      sportType: sportType ?? this.sportType,
      activityStartTime: activityStartTime ?? this.activityStartTime,
      distanceMeters: distanceMeters ?? this.distanceMeters,
      duration: duration ?? this.duration,
      createdAt: createdAt ?? this.createdAt,
      updatedAt: updatedAt ?? this.updatedAt,
      status: status ?? this.status,
      lastExportFormat: clearLastExportFormat
          ? null
          : (lastExportFormat ?? this.lastExportFormat),
      edit: edit ?? this.edit,
      blendConfig: blendConfig ?? this.blendConfig,
      stitchConfig: stitchConfig ?? this.stitchConfig,
    );
  }
}

/// Result of upserting a [RecentSession], including any older sessions pruned
/// by the 15-item history cap so callers can clean up cached local files.
class RecentSessionUpsertResult {
  const RecentSessionUpsertResult({
    required this.sessions,
    required this.pruned,
  });

  final List<RecentSession> sessions;
  final List<RecentSession> pruned;
}

/// Pure-Dart serialization, ordering, in-place update, and 15-item pruning
/// logic for [RecentSession] history.
class RecentSessionStore {
  const RecentSessionStore._();

  static const int maxItems = 15;

  /// Encodes [sessions] sorted by most recently updated into a JSON string.
  static String encode(List<RecentSession> sessions) {
    final sorted = _sortNewestFirst(sessions);
    final payload = {
      'version': 1,
      'sessions': sorted.map(_sessionToJson).toList(),
    };
    return jsonEncode(payload);
  }

  /// Decodes a JSON string into [RecentSession]s sorted newest-first.
  /// Malformed payloads or individual corrupt entries are ignored defensively.
  static List<RecentSession> decode(String rawJson) {
    try {
      final decoded = jsonDecode(rawJson);
      final List<dynamic> rawList;
      if (decoded is Map && decoded['sessions'] is List) {
        rawList = decoded['sessions'] as List<dynamic>;
      } else if (decoded is List) {
        rawList = decoded;
      } else {
        return const [];
      }

      final sessions = <RecentSession>[];
      for (final item in rawList) {
        try {
          final parsed = _sessionFromJson(item);
          if (parsed != null) {
            sessions.add(parsed);
          }
        } catch (_) {
          // Skip corrupt individual entries without losing valid history.
        }
      }
      final sorted = _sortNewestFirst(sessions);
      final capped = sorted.length > maxItems
          ? sorted.sublist(0, maxItems)
          : sorted;
      return List.unmodifiable(capped);
    } catch (_) {
      return const [];
    }
  }

  /// Inserts or updates [session] in place by [RecentSession.id], sorts by
  /// most recently updated, and prunes any entries beyond [maxItems].
  static RecentSessionUpsertResult upsert(
    List<RecentSession> existing,
    RecentSession session, {
    int maxItems = RecentSessionStore.maxItems,
  }) {
    final merged = <RecentSession>[
      for (final item in existing)
        if (item.id != session.id) item,
      session,
    ];

    final sorted = _sortNewestFirst(merged);
    if (sorted.length <= maxItems) {
      return RecentSessionUpsertResult(
        sessions: List.unmodifiable(sorted),
        pruned: const [],
      );
    }

    return RecentSessionUpsertResult(
      sessions: List.unmodifiable(sorted.sublist(0, maxItems)),
      pruned: List.unmodifiable(sorted.sublist(maxItems)),
    );
  }

  /// Removes the session matching [sessionId] while preserving order.
  static List<RecentSession> remove(
    List<RecentSession> existing,
    String sessionId,
  ) {
    return List.unmodifiable([
      for (final item in existing)
        if (item.id != sessionId) item,
    ]);
  }

  static List<RecentSession> _sortNewestFirst(List<RecentSession> sessions) {
    final copy = List<RecentSession>.from(sessions);
    copy.sort((a, b) {
      final cmp = b.updatedAt.compareTo(a.updatedAt);
      if (cmp != 0) return cmp;
      return b.createdAt.compareTo(a.createdAt);
    });
    return copy;
  }

  static Map<String, Object?> _sessionToJson(RecentSession session) {
    return {
      'id': session.id,
      'mode': session.mode.name,
      'sources': session.sources.map((s) => s.toJson()).toList(),
      'title': session.title,
      'sportType': session.sportType.name,
      'activityStartTime': session.activityStartTime.toUtc().toIso8601String(),
      'distanceMeters': session.distanceMeters,
      'durationMs': session.duration.inMilliseconds,
      'createdAt': session.createdAt.toUtc().toIso8601String(),
      'updatedAt': session.updatedAt.toUtc().toIso8601String(),
      'status': session.status.name,
      'lastExportFormat': session.lastExportFormat?.name,
      'edit': _editToJson(session.edit),
      if (session.blendConfig != null)
        'blendConfig': _blendConfigToJson(session.blendConfig!),
      if (session.stitchConfig != null)
        'stitchConfig': _stitchConfigToJson(session.stitchConfig!),
    };
  }

  static RecentSession? _sessionFromJson(Object? raw) {
    if (raw is! Map) return null;
    final id = raw['id'];
    final title = raw['title'];
    final activityStartRaw = raw['activityStartTime'];
    final createdAtRaw = raw['createdAt'];
    final updatedAtRaw = raw['updatedAt'];
    final rawSources = raw['sources'];
    if (id is! String ||
        id.isEmpty ||
        title is! String ||
        activityStartRaw is! String ||
        createdAtRaw is! String ||
        updatedAtRaw is! String ||
        rawSources is! List) {
      return null;
    }

    final activityStartTime = DateTime.tryParse(activityStartRaw)?.toUtc();
    final createdAt = DateTime.tryParse(createdAtRaw)?.toUtc();
    final updatedAt = DateTime.tryParse(updatedAtRaw)?.toUtc();
    if (activityStartTime == null || createdAt == null || updatedAt == null) {
      return null;
    }

    final sources = <RecentSessionSourceRef>[];
    for (final s in rawSources) {
      final parsed = RecentSessionSourceRef.fromJson(s);
      if (parsed != null) sources.add(parsed);
    }
    if (sources.isEmpty) return null;

    final distanceMeters = _finiteNonNegativeDouble(raw['distanceMeters']) ?? 0.0;
    final durationMs = (raw['durationMs'] as num?)?.toInt() ?? 0;

    return RecentSession(
      id: id,
      mode: RecentSessionMode.fromName(raw['mode'] as String?),
      sources: List.unmodifiable(sources),
      title: title,
      sportType: _enumByName(SportType.values, raw['sportType']) ?? SportType.other,
      activityStartTime: activityStartTime,
      distanceMeters: distanceMeters,
      duration: Duration(milliseconds: durationMs < 0 ? 0 : durationMs),
      createdAt: createdAt,
      updatedAt: updatedAt,
      status: RecentSessionStatus.fromName(raw['status']),
      lastExportFormat:
          _enumByName(ExportFormat.values, raw['lastExportFormat']),
      edit: _editFromJson(raw['edit']),
      blendConfig: _blendConfigFromJson(raw['blendConfig']),
      stitchConfig: _stitchConfigFromJson(raw['stitchConfig']),
    );
  }

  static Map<String, Object?> _editToJson(ActivityEdit edit) {
    final paceOverride = edit.paceOverride;
    return {
      'title': edit.title,
      'description': edit.description,
      'sportType': edit.sportType?.name,
      'distanceOverrideMeters': edit.distanceOverrideMeters,
      'elevationGainOverrideMeters': _finiteNonNegativeDouble(
        edit.elevationGainOverrideMeters,
      ),
      'elevationOffsetMeters': _finiteDouble(edit.elevationOffsetMeters),
      'tagBarometricCreator': edit.tagBarometricCreator,
      if (paceOverride != null && paceOverride.isActive)
        'paceOverride': _paceOverrideToJson(paceOverride),
      'caloriesOverride': edit.caloriesOverride,
      'clearCalories': edit.clearCalories,
      'deviceInfoOverride': edit.deviceInfoOverride,
      'clearDeviceInfo': edit.clearDeviceInfo,
      'strippedChannels': edit.strippedChannels.map((c) => c.name).toList(),
    };
  }

  static ActivityEdit _editFromJson(Object? raw) {
    if (raw is! Map) return const ActivityEdit();
    final stripped = <StrippableChannel>{};
    final rawStripped = raw['strippedChannels'];
    if (rawStripped is List) {
      for (final name in rawStripped) {
        final parsed = _enumByName(StrippableChannel.values, name);
        if (parsed != null) stripped.add(parsed);
      }
    }

    final rawDistanceOverride =
        _finiteNonNegativeDouble(raw['distanceOverrideMeters']);
    final distanceOverrideMeters = rawDistanceOverride != null &&
            rawDistanceOverride <= SummaryCalculator.maxDistanceOverrideMeters
        ? rawDistanceOverride
        : null;

    return ActivityEdit(
      title: raw['title'] as String?,
      description: raw['description'] as String?,
      sportType: _enumByName(SportType.values, raw['sportType']),
      distanceOverrideMeters: distanceOverrideMeters,
      elevationGainOverrideMeters: _finiteNonNegativeDouble(
        raw['elevationGainOverrideMeters'],
      ),
      elevationOffsetMeters: _finiteDouble(raw['elevationOffsetMeters']),
      tagBarometricCreator: raw['tagBarometricCreator'] is bool
          ? raw['tagBarometricCreator'] as bool
          : true,
      paceOverride: _paceOverrideFromJson(raw['paceOverride']),
      caloriesOverride: (raw['caloriesOverride'] as num?)?.toInt(),
      clearCalories: raw['clearCalories'] == true,
      deviceInfoOverride: raw['deviceInfoOverride'] as String?,
      clearDeviceInfo: raw['clearDeviceInfo'] == true,
      strippedChannels: Set.unmodifiable(stripped),
    );
  }

  static Map<String, Object?> _paceOverrideToJson(PaceOverride paceOverride) {
    final overall = paceOverride.overallPaceSecondsPerKm;
    final validSplits = <String, double>{
      for (final entry in paceOverride.splitPacesSecondsPerKm.entries)
        if (entry.key >= 1 && entry.value.isFinite && entry.value > 0)
          entry.key.toString(): entry.value,
    };
    return {
      'mode': paceOverride.mode.name,
      if (overall != null && overall.isFinite && overall > 0)
        'overallPaceSecondsPerKm': overall,
      if (validSplits.isNotEmpty) 'splitPacesSecondsPerKm': validSplits,
      'splitLengthMeters':
          _finitePositiveDouble(paceOverride.splitLengthMeters) ??
          PaceOverride.metricSplitLengthMeters,
    };
  }

  static PaceOverride? _paceOverrideFromJson(Object? raw) {
    if (raw is! Map) return null;
    final mode = _enumByName(PaceOverrideMode.values, raw['mode']);
    if (mode == null) return null;

    final overall = _finitePositiveDouble(raw['overallPaceSecondsPerKm']);

    final splitPaces = <int, double>{};
    final rawSplits = raw['splitPacesSecondsPerKm'];
    if (rawSplits is Map) {
      for (final entry in rawSplits.entries) {
        final key = entry.key;
        final splitIndex = key is int
            ? key
            : (key is String ? int.tryParse(key) : null);
        final pace = _finitePositiveDouble(entry.value);
        if (splitIndex != null &&
            splitIndex >= 1 &&
            splitIndex <= PaceOverride.maxPaceSplits &&
            pace != null) {
          splitPaces[splitIndex] = pace;
        }
      }
    }

    final rawSplitLength = _finitePositiveDouble(raw['splitLengthMeters']);
    final splitLengthMeters = (rawSplitLength != null &&
            rawSplitLength >= PaceOverride.minSplitLengthMeters)
        ? rawSplitLength
        : PaceOverride.metricSplitLengthMeters;

    final parsed = PaceOverride(
      mode: mode,
      overallPaceSecondsPerKm: overall,
      splitPacesSecondsPerKm: Map.unmodifiable(splitPaces),
      splitLengthMeters: splitLengthMeters,
    );
    return parsed.isActive ? parsed : null;
  }

  static double? _finiteDouble(Object? raw) {
    if (raw is! num) return null;
    final value = raw.toDouble();
    return value.isFinite ? value : null;
  }

  static double? _finiteNonNegativeDouble(Object? raw) {
    final value = _finiteDouble(raw);
    if (value == null || value < 0) return null;
    return value;
  }

  static double? _finitePositiveDouble(Object? raw) {
    final value = _finiteDouble(raw);
    if (value == null || value <= 0) return null;
    return value;
  }

  static Map<String, Object?> _blendConfigToJson(BlendConfiguration config) {
    return {
      'baseSourceId': config.baseSourceId,
      'channelSources': {
        for (final entry in config.channelSources.entries)
          entry.key.name: entry.value,
      },
      'lapsSourceId': config.lapsSourceId,
      'caloriesSourceId': config.caloriesSourceId,
      'sportTypeSourceId': config.sportTypeSourceId,
      'deviceInfoSourceId': config.deviceInfoSourceId,
    };
  }

  static BlendConfiguration? _blendConfigFromJson(Object? raw) {
    if (raw is! Map) return null;
    final baseSourceId = raw['baseSourceId'];
    if (baseSourceId is! String || baseSourceId.isEmpty) return null;

    final channelSources = <Channel, String?>{};
    final rawChannels = raw['channelSources'];
    if (rawChannels is Map) {
      for (final entry in rawChannels.entries) {
        final channel = _enumByName(Channel.values, entry.key);
        if (channel != null) {
          final val = entry.value;
          channelSources[channel] = val is String ? val : null;
        }
      }
    }

    return BlendConfiguration(
      baseSourceId: baseSourceId,
      channelSources: Map.unmodifiable(channelSources),
      lapsSourceId: raw['lapsSourceId'] is String
          ? raw['lapsSourceId'] as String
          : null,
      caloriesSourceId: raw['caloriesSourceId'] is String
          ? raw['caloriesSourceId'] as String
          : null,
      sportTypeSourceId: raw['sportTypeSourceId'] is String
          ? raw['sportTypeSourceId'] as String
          : null,
      deviceInfoSourceId: raw['deviceInfoSourceId'] is String
          ? raw['deviceInfoSourceId'] as String
          : null,
    );
  }

  static Map<String, Object?> _stitchConfigToJson(StitchConfiguration config) {
    return {'removeGap': config.removeGap};
  }

  static StitchConfiguration? _stitchConfigFromJson(Object? raw) {
    if (raw is! Map) return null;
    return StitchConfiguration(removeGap: raw['removeGap'] == true);
  }
}
