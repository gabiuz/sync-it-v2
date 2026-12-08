import 'dart:isolate';
import 'dart:typed_data';

import 'activity_sticker.dart';
import 'app_preferences.dart';
import 'channel_blender.dart';
import 'display_geometry.dart';
import 'fit_codec.dart';
import 'gpx_codec.dart';
import 'health_workout.dart';
import 'kml_codec.dart';
import 'models.dart';
import 'recent_sessions.dart';
import 'sequential_stitcher.dart';
import 'summary_calculator.dart';
import 'tcx_codec.dart';

export 'activity_sticker.dart';
export 'app_preferences.dart';
export 'health_workout.dart';
export 'models.dart';
export 'recent_sessions.dart';

/// Pure-Dart Core Engine Seam (zero Flutter imports).
class CoreEngine {
  const CoreEngine._();

  /// Parses GPX [bytes] into a canonical [Activity], [ActivitySummary], and
  /// defensive-parsing [Diagnostic]s.
  static ParseResult parseGpx(Uint8List bytes, {String? fileName}) {
    return GpxCodec.parse(bytes, fileName: fileName);
  }

  /// Parses binary FIT [bytes] into a canonical [Activity], [ActivitySummary],
  /// and defensive-parsing [Diagnostic]s.
  static ParseResult parseFit(Uint8List bytes, {String? fileName}) {
    return FitCodec.parse(bytes, fileName: fileName);
  }

  /// Parses TCX [bytes] into a canonical [Activity], [ActivitySummary], and
  /// defensive-parsing [Diagnostic]s.
  static ParseResult parseTcx(Uint8List bytes, {String? fileName}) {
    return TcxCodec.parse(bytes, fileName: fileName);
  }

  /// Parses KML [bytes] into a canonical [Activity], [ActivitySummary], and
  /// defensive-parsing [Diagnostic]s.
  static ParseResult parseKml(Uint8List bytes, {String? fileName}) {
    return KmlCodec.parse(bytes, fileName: fileName);
  }

  /// Applies [edit] to [activity] and serializes a clean GPX Export File.
  static ExportResult exportGpx(Activity activity, ActivityEdit edit) {
    return GpxCodec.export(activity, edit);
  }

  /// Applies [edit] to [activity] and serializes a clean binary FIT Export File.
  static ExportResult exportFit(Activity activity, ActivityEdit edit) {
    return FitCodec.export(activity, edit);
  }

  /// Applies [edit] to [activity] and serializes a clean TCX Export File.
  static ExportResult exportTcx(Activity activity, ActivityEdit edit) {
    return TcxCodec.export(activity, edit);
  }

  /// Applies [edit] to [activity] and serializes a clean KML Export File.
  static ExportResult exportKml(Activity activity, ActivityEdit edit) {
    return KmlCodec.export(activity, edit);
  }

  /// Runs [parseGpx] in a background Dart isolate.
  static Future<ParseResult> parseGpxInIsolate(
    Uint8List bytes, {
    String? fileName,
  }) {
    return Isolate.run(() => parseGpx(bytes, fileName: fileName));
  }

  /// Runs [parseFit] in a background Dart isolate.
  static Future<ParseResult> parseFitInIsolate(
    Uint8List bytes, {
    String? fileName,
  }) {
    return Isolate.run(() => parseFit(bytes, fileName: fileName));
  }

  /// Runs [parseTcx] in a background Dart isolate.
  static Future<ParseResult> parseTcxInIsolate(
    Uint8List bytes, {
    String? fileName,
  }) {
    return Isolate.run(() => parseTcx(bytes, fileName: fileName));
  }

  /// Runs [parseKml] in a background Dart isolate.
  static Future<ParseResult> parseKmlInIsolate(
    Uint8List bytes, {
    String? fileName,
  }) {
    return Isolate.run(() => parseKml(bytes, fileName: fileName));
  }

  /// Runs [exportGpx] in a background Dart isolate.
  static Future<ExportResult> exportGpxInIsolate(
    Activity activity,
    ActivityEdit edit,
  ) {
    return Isolate.run(() => exportGpx(activity, edit));
  }

  /// Runs [exportFit] in a background Dart isolate.
  static Future<ExportResult> exportFitInIsolate(
    Activity activity,
    ActivityEdit edit,
  ) {
    return Isolate.run(() => exportFit(activity, edit));
  }

  /// Runs [exportTcx] in a background Dart isolate.
  static Future<ExportResult> exportTcxInIsolate(
    Activity activity,
    ActivityEdit edit,
  ) {
    return Isolate.run(() => exportTcx(activity, edit));
  }

  /// Runs [exportKml] in a background Dart isolate.
  static Future<ExportResult> exportKmlInIsolate(
    Activity activity,
    ActivityEdit edit,
  ) {
    return Isolate.run(() => exportKml(activity, edit));
  }

  /// Builds downsampled display geometry for map and Channel charts without
  /// mutating canonical [Activity.trackpoints].
  static ActivityDisplayGeometry buildDisplayGeometry(
    Activity activity, {
    int maxPoints = DisplayGeometryBuilder.defaultMaxPoints,
  }) {
    return DisplayGeometryBuilder.build(activity, maxPoints: maxPoints);
  }

  /// Runs [buildDisplayGeometry] in a background Dart isolate.
  static Future<ActivityDisplayGeometry> buildDisplayGeometryInIsolate(
    Activity activity, {
    int maxPoints = DisplayGeometryBuilder.defaultMaxPoints,
  }) {
    return Isolate.run(
      () => buildDisplayGeometry(activity, maxPoints: maxPoints),
    );
  }

  /// Computes Strava Tax and floor-truncation diagnostics for [activity].
  static DistanceDiagnostics analyzeDistance(
    Activity activity, {
    required bool isImperial,
    double? distanceOverrideMeters,
  }) {
    return SummaryCalculator.analyzeDistance(
      activity,
      isImperial: isImperial,
      distanceOverrideMeters: distanceOverrideMeters,
    );
  }

  /// Proportionally scales cumulative distance across [activity]'s
  /// trackpoints and recomputes all [Lap] distances without mutating [activity].
  static Activity applyDistanceOverride(
    Activity activity,
    double? targetDistanceMeters,
  ) {
    return SummaryCalculator.applyDistanceOverride(
      activity,
      targetDistanceMeters,
    );
  }

  /// Applies [edit] (metadata, Distance Override, Pace Override, Elevation
  /// Override, and Channel stripping) to [activity] without mutating the input.
  static Activity applyEdits(Activity activity, ActivityEdit edit) {
    return SummaryCalculator.applyEdits(activity, edit);
  }

  /// Computes canonical [ActivitySummary] metrics for [activity].
  static ActivitySummary computeSummary(Activity activity) {
    return SummaryCalculator.compute(activity);
  }

  /// Computes distance-bounded [PaceSplit] rows for [activity] after optional
  /// [distanceOverrideMeters] and optional [paceOverride].
  static List<PaceSplit> computePaceSplits(
    Activity activity, {
    double? distanceOverrideMeters,
    PaceOverride? paceOverride,
    double splitLengthMeters = PaceOverride.metricSplitLengthMeters,
  }) {
    return SummaryCalculator.computePaceSplits(
      activity,
      distanceOverrideMeters: distanceOverrideMeters,
      paceOverride: paceOverride,
      splitLengthMeters: splitLengthMeters,
    );
  }

  /// Builds an immutable [ActivityStickerData] view model and template
  /// eligibility map for all Activity Sticker templates without mutating
  /// [activity] or its [Trackpoint]s.
  static ActivityStickerData buildActivityStickerData({
    required Activity activity,
    required ActivitySummary summary,
    required ActivityDisplayGeometry geometry,
    required UnitSystem unitSystem,
    int? manualAvgHeartRateBpm,
  }) {
    return ActivityStickerBuilder.build(
      activity: activity,
      summary: summary,
      geometry: geometry,
      unitSystem: unitSystem,
      manualAvgHeartRateBpm: manualAvgHeartRateBpm,
    );
  }

  /// Evaluates format-specific lossy-export and blocking warnings for
  /// [activity] with [edit] applied under [format].
  static List<ExportWarning> analyzeExportWarnings(
    Activity activity,
    ActivityEdit edit,
    ExportFormat format,
  ) {
    return SummaryCalculator.analyzeExportWarnings(activity, edit, format);
  }

  /// Builds a default [BlendConfiguration] from [sources], defaulting
  /// metadata and present Channels to [baseSourceId] (or the first source) and
  /// filling missing Channels from the first source that supplies them.
  static BlendConfiguration defaultBlendConfiguration(
    List<BlendSource> sources, {
    String? baseSourceId,
  }) {
    return ChannelBlender.defaultConfiguration(
      sources,
      baseSourceId: baseSourceId,
    );
  }

  /// Blends [sources] according to [config] on the Base Timeline, aligning
  /// secondary Channels via ±5s linear interpolation and recomputing summaries.
  static ParseResult blendActivities(
    List<BlendSource> sources,
    BlendConfiguration config,
  ) {
    return ChannelBlender.blend(sources, config);
  }

  /// Runs [blendActivities] in a background Dart isolate.
  static Future<ParseResult> blendActivitiesInIsolate(
    List<BlendSource> sources,
    BlendConfiguration config,
  ) {
    return Isolate.run(() => blendActivities(sources, config));
  }

  /// Concatenates 2 or more [sources] chronologically into one continuous
  /// [Activity] with continuous cumulative distance, Channel unions, Lap
  /// boundaries, optional gap removal, and overlap head-trimming.
  static StitchResult stitchActivities(
    List<StitchSource> sources, [
    StitchConfiguration config = const StitchConfiguration(),
  ]) {
    return SequentialStitcher.stitch(sources, config);
  }

  /// Runs [stitchActivities] in a background Dart isolate.
  static Future<StitchResult> stitchActivitiesInIsolate(
    List<StitchSource> sources, [
    StitchConfiguration config = const StitchConfiguration(),
  ]) {
    return Isolate.run(() => stitchActivities(sources, config));
  }

  /// Suggests [MultiFileCombinationMode.channelBlending] when any pair of
  /// [activities] has overlapping timestamp ranges, or
  /// [MultiFileCombinationMode.sequentialStitching] when they are sequential.
  static MultiFileModeSuggestion suggestMultiFileMode(
    List<Activity> activities,
  ) {
    final ranges = <({DateTime start, DateTime end})>[];
    for (final activity in activities) {
      if (activity.trackpoints.isEmpty) continue;
      var minTime = activity.trackpoints.first.timestamp;
      var maxTime = minTime;
      for (final point in activity.trackpoints) {
        if (point.timestamp.isBefore(minTime)) minTime = point.timestamp;
        if (point.timestamp.isAfter(maxTime)) maxTime = point.timestamp;
      }
      ranges.add((start: minTime, end: maxTime));
    }

    if (ranges.length < 2) {
      return const MultiFileModeSuggestion(
        recommendedMode: MultiFileCombinationMode.sequentialStitching,
        overlapDuration: Duration.zero,
      );
    }

    ranges.sort((a, b) => a.start.compareTo(b.start));
    var maxOverlap = Duration.zero;
    var activeEnd = ranges.first.end;

    for (var i = 1; i < ranges.length; i++) {
      final current = ranges[i];
      if (activeEnd.isAfter(current.start)) {
        final overlapEnd =
            activeEnd.isBefore(current.end) ? activeEnd : current.end;
        final overlap = overlapEnd.difference(current.start);
        if (overlap > maxOverlap) {
          maxOverlap = overlap;
        }
      }
      if (current.end.isAfter(activeEnd)) {
        activeEnd = current.end;
      }
    }

    return MultiFileModeSuggestion(
      recommendedMode: maxOverlap > Duration.zero
          ? MultiFileCombinationMode.channelBlending
          : MultiFileCombinationMode.sequentialStitching,
      overlapDuration: maxOverlap,
    );
  }

  /// Maximum number of Recent Sessions retained in local history.
  static const int maxRecentSessions = RecentSessionStore.maxItems;

  /// Encodes [sessions] sorted most-recently-updated first into JSON.
  static String encodeRecentSessions(List<RecentSession> sessions) {
    return RecentSessionStore.encode(sessions);
  }

  /// Decodes a Recent Sessions JSON payload into sessions sorted newest-first.
  static List<RecentSession> decodeRecentSessions(String rawJson) {
    return RecentSessionStore.decode(rawJson);
  }

  /// Upserts [session] in place by id, sorts newest-first, and prunes any
  /// entries beyond [maxItems].
  static RecentSessionUpsertResult upsertRecentSession(
    List<RecentSession> existing,
    RecentSession session, {
    int maxItems = maxRecentSessions,
  }) {
    return RecentSessionStore.upsert(existing, session, maxItems: maxItems);
  }

  /// Removes the session matching [sessionId].
  static List<RecentSession> removeRecentSession(
    List<RecentSession> existing,
    String sessionId,
  ) {
    return RecentSessionStore.remove(existing, sessionId);
  }

  /// Encodes user [preferences] into a JSON payload.
  static String encodeAppPreferences(AppPreferences preferences) {
    return AppPreferencesStore.encode(preferences);
  }

  /// Decodes a JSON payload into [AppPreferences] with defensive fallbacks.
  static AppPreferences decodeAppPreferences(String? rawJson) {
    return AppPreferencesStore.decode(rawJson);
  }

  /// Assembles an on-device Health Connect / Apple HealthKit [payload] into a
  /// canonical [Activity], [ActivitySummary], and defensive [Diagnostic]s.
  static ParseResult assembleHealthWorkout(HealthWorkoutPayload payload) {
    return HealthWorkoutAssembler.assemble(payload);
  }

  /// Runs [assembleHealthWorkout] in a background Dart isolate.
  static Future<ParseResult> assembleHealthWorkoutInIsolate(
    HealthWorkoutPayload payload,
  ) {
    return Isolate.run(() => assembleHealthWorkout(payload));
  }

  /// Enriches [baseActivity] with missing Heart Rate, Cadence, and Calories
  /// from on-device Health [payload] via [ChannelBlender] without clobbering
  /// existing GPS, elevation, recorded distance, or already-present Channels.
  static HealthEnrichmentResult enrichWithHealthBiometrics(
    Activity baseActivity,
    HealthBiometricsPayload payload, {
    List<Diagnostic> baseDiagnostics = const [],
    Duration edgeTolerance = HealthBiometricsEnricher.defaultEdgeTolerance,
  }) {
    return HealthBiometricsEnricher.enrich(
      baseActivity,
      payload,
      baseDiagnostics: baseDiagnostics,
      edgeTolerance: edgeTolerance,
    );
  }

  /// Runs [enrichWithHealthBiometrics] in a background Dart isolate.
  static Future<HealthEnrichmentResult> enrichWithHealthBiometricsInIsolate(
    Activity baseActivity,
    HealthBiometricsPayload payload, {
    List<Diagnostic> baseDiagnostics = const [],
    Duration edgeTolerance = HealthBiometricsEnricher.defaultEdgeTolerance,
  }) {
    return Isolate.run(
      () => enrichWithHealthBiometrics(
        baseActivity,
        payload,
        baseDiagnostics: baseDiagnostics,
        edgeTolerance: edgeTolerance,
      ),
    );
  }
}
