import 'dart:typed_data';

/// Telemetry series available on an [Activity] or [Trackpoint].
enum Channel {
  gps,
  elevation,
  distance,
  heartRate,
  cadence,
  power,
  temperature,
}

/// Channels and metadata blocks that can be toggled keep/strip before export.
enum StrippableChannel {
  heartRate('Heart Rate'),
  gps('GPS Position'),
  elevation('Elevation'),
  cadence('Cadence'),
  power('Power'),
  temperature('Temperature'),
  calories('Calories'),
  laps('Laps'),
  deviceInfo('Device / Creator Info');

  const StrippableChannel(this.displayName);

  final String displayName;
}

/// Supported Export File formats.
enum ExportFormat {
  fit('fit', 'FIT'),
  tcx('tcx', 'TCX 2.0'),
  gpx('gpx', 'GPX 1.1'),
  kml('kml', 'KML 2.2');

  const ExportFormat(this.extension, this.displayName);

  final String extension;
  final String displayName;
}

/// Canonical sport classification mapped across GPX/TCX/FIT.
enum SportType {
  running('running', 'Running', 'Running'),
  cycling('cycling', 'Biking', 'Cycling'),
  walking('walking', 'Walking', 'Walking'),
  hiking('hiking', 'Hiking', 'Hiking'),
  swimming('swimming', 'Swimming', 'Swimming'),
  other('other', 'Other', 'Other');

  const SportType(this.gpxName, this.tcxName, this.displayName);

  final String gpxName;
  final String tcxName;
  final String displayName;

  static SportType fromGpxType(String? raw) {
    if (raw == null || raw.trim().isEmpty) return SportType.other;
    final normalized = raw.trim().toLowerCase();
    for (final sport in SportType.values) {
      if (sport.gpxName == normalized ||
          sport.tcxName.toLowerCase() == normalized ||
          sport.displayName.toLowerCase() == normalized) {
        return sport;
      }
    }
    if (normalized.contains('run')) return SportType.running;
    if (normalized.contains('cycl') || normalized.contains('bik')) {
      return SportType.cycling;
    }
    if (normalized.contains('walk')) return SportType.walking;
    if (normalized.contains('hik')) return SportType.hiking;
    if (normalized.contains('swim')) return SportType.swimming;
    return SportType.other;
  }

  static SportType fromTcxSport(String? raw) => fromGpxType(raw);
}

/// Severity of a defensive-parsing or export [Diagnostic].
enum DiagnosticSeverity {
  info,
  warning,
}

/// Machine-identifiable diagnostic code for UI banners and tests.
enum DiagnosticCode {
  duplicateTimestampsNormalized,
  outOfOrderTrackpointsSorted,
  zeroHeartRateDropped,
  unsupportedExtensionsDropped,
  missingFirstPointDistanceNormalized,
  stitchOverlapTrimmed,
}

/// Non-fatal notice surfaced to the user after parsing or exporting.
class Diagnostic {
  const Diagnostic({
    required this.code,
    required this.severity,
    required this.message,
    this.count = 1,
  });

  final DiagnosticCode code;
  final DiagnosticSeverity severity;
  final String message;
  final int count;
}

/// Machine-identifiable lossy-export warning code.
enum ExportWarningCode {
  stravaIgnoresManualUploadTitle,
  gpxRequiresGps,
  gpxDropsCumulativeDistance,
  gpxDropsLapsAndCalories,
  tcxNarrowsSportCategory,
  tcxDropsTemperature,
  kmlRequiresGps,
  kmlDropsCumulativeDistance,
  kmlDropsLapsAndCalories,
  kmlNotAcceptedByStrava,
}

/// Format-specific lossy-export or blocking warning surfaced on the Export tab.
class ExportWarning {
  const ExportWarning({
    required this.code,
    required this.message,
    this.isBlocking = false,
  });

  final ExportWarningCode code;
  final String message;
  final bool isBlocking;
}

/// A single timestamped sample along an [Activity]'s timeline.
class Trackpoint {
  const Trackpoint({
    required this.timestamp,
    this.latitude,
    this.longitude,
    this.elevationMeters,
    this.cumulativeDistanceMeters,
    this.heartRateBpm,
    this.cadenceRpm,
    this.powerWatts,
    this.temperatureCelsius,
  });

  final DateTime timestamp;
  final double? latitude;
  final double? longitude;
  final double? elevationMeters;
  final double? cumulativeDistanceMeters;
  final int? heartRateBpm;
  final int? cadenceRpm;
  final int? powerWatts;
  final int? temperatureCelsius;
}

/// A contiguous time-bounded interval within an [Activity].
class Lap {
  const Lap({
    required this.startTime,
    required this.endTime,
    this.distanceMeters,
    this.avgHeartRateBpm,
    this.maxHeartRateBpm,
    this.avgCadenceRpm,
    this.maxCadenceRpm,
    this.calories,
  });

  final DateTime startTime;
  final DateTime endTime;
  final double? distanceMeters;
  final int? avgHeartRateBpm;
  final int? maxHeartRateBpm;
  final int? avgCadenceRpm;
  final int? maxCadenceRpm;
  final int? calories;

  Duration get duration => endTime.isAfter(startTime)
      ? endTime.difference(startTime)
      : Duration.zero;
}

/// Format-independent representation of a single workout.
class Activity {
  const Activity({
    required this.title,
    required this.description,
    required this.sportType,
    required this.trackpoints,
    required this.laps,
    required this.availableChannels,
    this.calories,
    this.deviceInfo,
  });

  final String title;
  final String description;
  final SportType sportType;
  final List<Trackpoint> trackpoints;
  final List<Lap> laps;
  final Set<Channel> availableChannels;
  final int? calories;
  final String? deviceInfo;

  Activity copyWith({
    String? title,
    String? description,
    SportType? sportType,
    List<Trackpoint>? trackpoints,
    List<Lap>? laps,
    Set<Channel>? availableChannels,
    int? calories,
    String? deviceInfo,
  }) {
    return Activity(
      title: title ?? this.title,
      description: description ?? this.description,
      sportType: sportType ?? this.sportType,
      trackpoints: trackpoints ?? this.trackpoints,
      laps: laps ?? this.laps,
      availableChannels: availableChannels ?? this.availableChannels,
      calories: calories ?? this.calories,
      deviceInfo: deviceInfo ?? this.deviceInfo,
    );
  }
}

/// Computed summary statistics for an [Activity].
class ActivitySummary {
  const ActivitySummary({
    required this.trackpointCount,
    required this.startTime,
    required this.endTime,
    required this.duration,
    required this.gpsDistanceMeters,
    required this.elevationGainMeters,
    this.avgHeartRateBpm,
    this.maxHeartRateBpm,
    this.avgPaceSecondsPerKm,
    this.calories,
    this.deviceInfo,
    this.lapCount = 1,
  });

  final int trackpointCount;
  final DateTime startTime;
  final DateTime endTime;
  final Duration duration;
  final double gpsDistanceMeters;
  final double elevationGainMeters;
  final int? avgHeartRateBpm;
  final int? maxHeartRateBpm;
  final double? avgPaceSecondsPerKm;
  final int? calories;
  final String? deviceInfo;
  final int lapCount;
}

/// Strava Tax and floor-truncation diagnostics for an [Activity].
class DistanceDiagnostics {
  const DistanceDiagnostics({
    required this.gpsDistanceMeters,
    required this.recordedDistanceMeters,
    required this.effectiveDistanceMeters,
    required this.stravaTaxMeters,
    required this.predictedStravaDisplayValue,
    required this.isImperial,
    required this.dropsMilestone,
    this.nudgeTargetMeters,
    this.nudgeTargetDisplayValue,
  });

  final double gpsDistanceMeters;
  final double? recordedDistanceMeters;
  final double effectiveDistanceMeters;
  final double? stravaTaxMeters;
  final double predictedStravaDisplayValue;
  final bool isImperial;
  final bool dropsMilestone;
  final double? nudgeTargetMeters;
  final double? nudgeTargetDisplayValue;
}

/// Mode for overriding workout pace.
enum PaceOverrideMode {
  overall,
  perSplit,
}

/// Non-destructive pace override configuration stored in canonical metric units
/// (seconds per kilometer, meters per split).
class PaceOverride {
  const PaceOverride({
    this.mode = PaceOverrideMode.overall,
    this.overallPaceSecondsPerKm,
    this.splitPacesSecondsPerKm = const {},
    this.splitLengthMeters = metricSplitLengthMeters,
  });

  static const double metricSplitLengthMeters = 1000.0;
  static const double imperialSplitLengthMeters = 1609.344;
  static const double minSplitLengthMeters = 100.0;
  static const int maxPaceSplits = 500;

  final PaceOverrideMode mode;
  final double? overallPaceSecondsPerKm;
  final Map<int, double> splitPacesSecondsPerKm;
  final double splitLengthMeters;

  bool get isActive {
    if (mode == PaceOverrideMode.overall) {
      return overallPaceSecondsPerKm != null &&
          overallPaceSecondsPerKm!.isFinite &&
          overallPaceSecondsPerKm! > 0;
    }
    if (!splitLengthMeters.isFinite ||
        splitLengthMeters < minSplitLengthMeters) {
      return false;
    }
    return splitPacesSecondsPerKm.values.any(
      (pace) => pace.isFinite && pace > 0,
    );
  }

  PaceOverride copyWith({
    PaceOverrideMode? mode,
    double? overallPaceSecondsPerKm,
    bool clearOverallPace = false,
    Map<int, double>? splitPacesSecondsPerKm,
    double? splitLengthMeters,
  }) {
    return PaceOverride(
      mode: mode ?? this.mode,
      overallPaceSecondsPerKm: clearOverallPace
          ? null
          : (overallPaceSecondsPerKm ?? this.overallPaceSecondsPerKm),
      splitPacesSecondsPerKm:
          splitPacesSecondsPerKm ?? this.splitPacesSecondsPerKm,
      splitLengthMeters: splitLengthMeters ?? this.splitLengthMeters,
    );
  }

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    if (other is! PaceOverride) return false;
    return mode == other.mode &&
        overallPaceSecondsPerKm == other.overallPaceSecondsPerKm &&
        splitLengthMeters == other.splitLengthMeters &&
        _mapEquals(splitPacesSecondsPerKm, other.splitPacesSecondsPerKm);
  }

  @override
  int get hashCode => Object.hash(
        mode,
        overallPaceSecondsPerKm,
        splitLengthMeters,
        Object.hashAllUnordered(
          splitPacesSecondsPerKm.entries.map(
            (entry) => Object.hash(entry.key, entry.value),
          ),
        ),
      );

  static bool _mapEquals(Map<int, double> a, Map<int, double> b) {
    if (identical(a, b)) return true;
    if (a.length != b.length) return false;
    for (final entry in a.entries) {
      if (!b.containsKey(entry.key) || b[entry.key] != entry.value) {
        return false;
      }
    }
    return true;
  }
}

/// A single distance split row for Pace Override inspection and editing.
class PaceSplit {
  const PaceSplit({
    required this.index,
    required this.startDistanceMeters,
    required this.endDistanceMeters,
    required this.distanceMeters,
    this.sourcePaceSecondsPerKm,
    this.effectivePaceSecondsPerKm,
    this.isOverridden = false,
    this.isPartial = false,
  });

  final int index;
  final double startDistanceMeters;
  final double endDistanceMeters;
  final double distanceMeters;
  final double? sourcePaceSecondsPerKm;
  final double? effectivePaceSecondsPerKm;
  final bool isOverridden;
  final bool isPartial;
}

/// User edits applied when producing an Export File.
class ActivityEdit {
  const ActivityEdit({
    this.title,
    this.description,
    this.sportType,
    this.distanceOverrideMeters,
    this.elevationGainOverrideMeters,
    this.elevationOffsetMeters,
    this.tagBarometricCreator = true,
    this.paceOverride,
    this.caloriesOverride,
    this.clearCalories = false,
    this.deviceInfoOverride,
    this.clearDeviceInfo = false,
    this.strippedChannels = const {},
  });

  final String? title;
  final String? description;
  final SportType? sportType;
  final double? distanceOverrideMeters;
  final double? elevationGainOverrideMeters;
  final double? elevationOffsetMeters;
  final bool tagBarometricCreator;
  final PaceOverride? paceOverride;
  final int? caloriesOverride;
  final bool clearCalories;
  final String? deviceInfoOverride;
  final bool clearDeviceInfo;
  final Set<StrippableChannel> strippedChannels;

  bool get hasActiveElevationOverride =>
      (elevationGainOverrideMeters != null &&
          elevationGainOverrideMeters!.isFinite &&
          elevationGainOverrideMeters! >= 0) ||
      (elevationOffsetMeters != null &&
          elevationOffsetMeters!.isFinite &&
          elevationOffsetMeters! != 0.0);

  bool get shouldTagBarometricCreator =>
      tagBarometricCreator &&
      hasActiveElevationOverride &&
      !strippedChannels.contains(StrippableChannel.elevation) &&
      !clearDeviceInfo &&
      !strippedChannels.contains(StrippableChannel.deviceInfo);

  bool get hasActivePaceOverride => paceOverride?.isActive ?? false;

  ActivityEdit copyWith({
    String? title,
    String? description,
    SportType? sportType,
    double? distanceOverrideMeters,
    bool clearDistanceOverride = false,
    double? elevationGainOverrideMeters,
    bool clearElevationGainOverride = false,
    double? elevationOffsetMeters,
    bool clearElevationOffset = false,
    bool? tagBarometricCreator,
    PaceOverride? paceOverride,
    bool clearPaceOverride = false,
    int? caloriesOverride,
    bool? clearCalories,
    String? deviceInfoOverride,
    bool? clearDeviceInfo,
    Set<StrippableChannel>? strippedChannels,
  }) {
    return ActivityEdit(
      title: title ?? this.title,
      description: description ?? this.description,
      sportType: sportType ?? this.sportType,
      distanceOverrideMeters: clearDistanceOverride
          ? null
          : (distanceOverrideMeters ?? this.distanceOverrideMeters),
      elevationGainOverrideMeters: clearElevationGainOverride
          ? null
          : (elevationGainOverrideMeters ?? this.elevationGainOverrideMeters),
      elevationOffsetMeters: clearElevationOffset
          ? null
          : (elevationOffsetMeters ?? this.elevationOffsetMeters),
      tagBarometricCreator: tagBarometricCreator ?? this.tagBarometricCreator,
      paceOverride:
          clearPaceOverride ? null : (paceOverride ?? this.paceOverride),
      caloriesOverride: caloriesOverride ?? this.caloriesOverride,
      clearCalories: clearCalories ?? this.clearCalories,
      deviceInfoOverride: deviceInfoOverride ?? this.deviceInfoOverride,
      clearDeviceInfo: clearDeviceInfo ?? this.clearDeviceInfo,
      strippedChannels: strippedChannels ?? this.strippedChannels,
    );
  }
}

/// Result returned by parsing a Source File.
class ParseResult {
  const ParseResult({
    required this.activity,
    required this.summary,
    required this.diagnostics,
  });

  final Activity activity;
  final ActivitySummary summary;
  final List<Diagnostic> diagnostics;
}

/// Result returned by serializing an Export File.
class ExportResult {
  const ExportResult({
    required this.bytes,
    required this.activity,
    required this.summary,
    required this.diagnostics,
  });

  final Uint8List bytes;
  final Activity activity;
  final ActivitySummary summary;
  final List<Diagnostic> diagnostics;
}

/// Actionable error thrown when a Source File cannot be parsed.
class ActivityParseException implements Exception {
  const ActivityParseException(this.message);

  final String message;

  @override
  String toString() => message;
}

/// A 2D geographic coordinate for map display.
class GeoPoint {
  const GeoPoint({
    required this.latitude,
    required this.longitude,
  });

  final double latitude;
  final double longitude;
}

/// A single downsampled sample for a Channel chart.
class ChartSample {
  const ChartSample({
    required this.elapsedSeconds,
    required this.distanceMeters,
    required this.value,
  });

  final double elapsedSeconds;
  final double distanceMeters;
  final double value;
}

/// Downsampled display geometry for smooth map and chart rendering.
class ActivityDisplayGeometry {
  const ActivityDisplayGeometry({
    required this.routePoints,
    required this.heartRateSeries,
    required this.elevationSeries,
    required this.paceSeries,
    required this.sourceTrackpointCount,
  });

  final List<GeoPoint> routePoints;
  final List<ChartSample> heartRateSeries;
  final List<ChartSample> elevationSeries;
  final List<ChartSample> paceSeries;
  final int sourceTrackpointCount;
}

/// A parsed Source File participating in multi-file Channel Blending.
class BlendSource {
  const BlendSource({
    required this.id,
    required this.fileName,
    required this.activity,
    this.diagnostics = const [],
  });

  final String id;
  final String fileName;
  final Activity activity;
  final List<Diagnostic> diagnostics;
}

/// Configuration selecting the Base Timeline, per-Channel sources, and
/// Activity-level metadata sources for Channel Blending.
class BlendConfiguration {
  const BlendConfiguration({
    required this.baseSourceId,
    this.channelSources = const {},
    this.lapsSourceId,
    this.caloriesSourceId,
    this.sportTypeSourceId,
    this.deviceInfoSourceId,
  });

  final String baseSourceId;
  final Map<Channel, String?> channelSources;
  final String? lapsSourceId;
  final String? caloriesSourceId;
  final String? sportTypeSourceId;
  final String? deviceInfoSourceId;

  BlendConfiguration copyWith({
    String? baseSourceId,
    Map<Channel, String?>? channelSources,
    String? lapsSourceId,
    String? caloriesSourceId,
    String? sportTypeSourceId,
    String? deviceInfoSourceId,
  }) {
    return BlendConfiguration(
      baseSourceId: baseSourceId ?? this.baseSourceId,
      channelSources: channelSources ?? this.channelSources,
      lapsSourceId: lapsSourceId ?? this.lapsSourceId,
      caloriesSourceId: caloriesSourceId ?? this.caloriesSourceId,
      sportTypeSourceId: sportTypeSourceId ?? this.sportTypeSourceId,
      deviceInfoSourceId: deviceInfoSourceId ?? this.deviceInfoSourceId,
    );
  }
}

/// A parsed Source File participating in multi-file Sequential Stitching.
class StitchSource {
  const StitchSource({
    required this.id,
    required this.fileName,
    required this.activity,
    this.diagnostics = const [],
  });

  final String id;
  final String fileName;
  final Activity activity;
  final List<Diagnostic> diagnostics;
}

/// Configuration controlling multi-file Sequential Stitching behavior.
class StitchConfiguration {
  const StitchConfiguration({
    this.removeGap = false,
  });

  final bool removeGap;

  StitchConfiguration copyWith({bool? removeGap}) {
    return StitchConfiguration(
      removeGap: removeGap ?? this.removeGap,
    );
  }
}

/// Summary metadata for a single chronologically ordered part in a stitch.
class StitchedPartInfo {
  const StitchedPartInfo({
    required this.id,
    required this.fileName,
    required this.effectiveStartTime,
    required this.effectiveEndTime,
    required this.originalTrackpointCount,
    required this.keptTrackpointCount,
    required this.trimmedHeadCount,
    required this.distanceMeters,
    required this.channels,
  });

  final String id;
  final String fileName;
  final DateTime effectiveStartTime;
  final DateTime effectiveEndTime;
  final int originalTrackpointCount;
  final int keptTrackpointCount;
  final int trimmedHeadCount;
  final double distanceMeters;
  final Set<Channel> channels;
}

/// Result returned by Sequential Stitching across 2 or more Source Files.
class StitchResult {
  const StitchResult({
    required this.activity,
    required this.summary,
    required this.diagnostics,
    required this.parts,
  });

  final Activity activity;
  final ActivitySummary summary;
  final List<Diagnostic> diagnostics;
  final List<StitchedPartInfo> parts;

  ParseResult get asParseResult => ParseResult(
        activity: activity,
        summary: summary,
        diagnostics: diagnostics,
      );
}

/// Combination mode suggested when 2 or more Source Files arrive together.
enum MultiFileCombinationMode {
  channelBlending,
  sequentialStitching,
}

/// Recommendation produced by analyzing timestamp overlap across Source Files.
class MultiFileModeSuggestion {
  const MultiFileModeSuggestion({
    required this.recommendedMode,
    required this.overlapDuration,
  });

  final MultiFileCombinationMode recommendedMode;
  final Duration overlapDuration;

  bool get timestampsOverlap => overlapDuration > Duration.zero;
}
