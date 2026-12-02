import 'channel_blender.dart';
import 'models.dart';
import 'summary_calculator.dart';

/// Availability status of on-device Health storage (Android Health Connect or
/// iOS Apple HealthKit).
enum HealthPlatformAvailability {
  available,
  unavailable,
  updateRequired,
}

/// Read-only permission status for on-device Health storage.
enum HealthPermissionStatus {
  granted,
  denied,
  unavailable,
}

/// Summary metadata for a single workout stored in on-device Health storage.
class HealthWorkoutSummary {
  const HealthWorkoutSummary({
    required this.id,
    required this.sportType,
    required this.startTime,
    required this.endTime,
    this.title,
    this.distanceMeters,
    this.calories,
    this.sourceAppName,
    this.availableChannels = const {},
  });

  final String id;
  final String? title;
  final SportType sportType;
  final DateTime startTime;
  final DateTime endTime;
  final double? distanceMeters;
  final int? calories;
  final String? sourceAppName;
  final Set<Channel> availableChannels;

  Duration get duration => endTime.isAfter(startTime)
      ? endTime.difference(startTime)
      : Duration.zero;
}

/// A single timestamped GPS route location from Health Connect or HealthKit.
class HealthRoutePoint {
  const HealthRoutePoint({
    required this.timestamp,
    required this.latitude,
    required this.longitude,
    this.elevationMeters,
  });

  final DateTime timestamp;
  final double latitude;
  final double longitude;
  final double? elevationMeters;
}

/// A single instantaneous heart-rate sample (beats per minute).
class HealthHeartRateSample {
  const HealthHeartRateSample({
    required this.timestamp,
    required this.bpm,
  });

  final DateTime timestamp;
  final int bpm;
}

/// A single instantaneous cadence sample (steps/min or cycles/min).
class HealthCadenceSample {
  const HealthCadenceSample({
    required this.timestamp,
    required this.rpm,
  });

  final DateTime timestamp;
  final int rpm;
}

/// A step-count interval used to derive cadence when instantaneous cadence
/// records are absent (common on Apple HealthKit and some Health Connect syncs).
class HealthStepIntervalSample {
  const HealthStepIntervalSample({
    required this.startTime,
    required this.endTime,
    required this.steps,
  });

  final DateTime startTime;
  final DateTime endTime;
  final int steps;
}

/// A time-bounded distance delta recorded during a workout.
class HealthDistanceSample {
  const HealthDistanceSample({
    required this.startTime,
    required this.endTime,
    required this.distanceMeters,
  });

  final DateTime startTime;
  final DateTime endTime;
  final double distanceMeters;
}

/// Full raw telemetry payload fetched from on-device Health storage for one
/// workout, ready for pure-Dart assembly into a canonical [Activity].
class HealthWorkoutPayload {
  const HealthWorkoutPayload({
    required this.summary,
    this.routePoints = const [],
    this.heartRateSamples = const [],
    this.cadenceSamples = const [],
    this.stepIntervals = const [],
    this.distanceSamples = const [],
    this.totalDistanceMeters,
    this.totalCalories,
  });

  final HealthWorkoutSummary summary;
  final List<HealthRoutePoint> routePoints;
  final List<HealthHeartRateSample> heartRateSamples;
  final List<HealthCadenceSample> cadenceSamples;
  final List<HealthStepIntervalSample> stepIntervals;
  final List<HealthDistanceSample> distanceSamples;
  final double? totalDistanceMeters;
  final int? totalCalories;
}

/// Time-bounded biometric telemetry payload fetched from on-device Health
/// storage to enrich an imported [Activity] without clobbering its route.
class HealthBiometricsPayload {
  const HealthBiometricsPayload({
    required this.startTime,
    required this.endTime,
    this.heartRateSamples = const [],
    this.cadenceSamples = const [],
    this.stepIntervals = const [],
    this.totalCalories,
  });

  final DateTime startTime;
  final DateTime endTime;
  final List<HealthHeartRateSample> heartRateSamples;
  final List<HealthCadenceSample> cadenceSamples;
  final List<HealthStepIntervalSample> stepIntervals;
  final int? totalCalories;
}

/// Outcome of enriching an [Activity] with on-device Health biometrics.
class HealthEnrichmentResult {
  const HealthEnrichmentResult({
    required this.parseResult,
    required this.addedChannels,
    required this.addedCalories,
  });

  final ParseResult parseResult;
  final Set<Channel> addedChannels;
  final bool addedCalories;

  bool get hasChanges => addedChannels.isNotEmpty || addedCalories;
}

/// Pure-Dart mapper from platform-specific Health Connect / HealthKit sport
/// identifiers to canonical [SportType].
class HealthSportMapper {
  const HealthSportMapper._();

  static SportType fromRaw(String? raw) {
    if (raw == null || raw.trim().isEmpty) return SportType.other;
    final normalized = raw.trim().toLowerCase();

    if (normalized.contains('run') ||
        normalized.contains('jog') ||
        normalized.contains('treadmill') ||
        normalized == '56' || // Health Connect EXERCISE_TYPE_RUNNING
        normalized == '57') {
      // Health Connect EXERCISE_TYPE_RUNNING_TREADMILL
      return SportType.running;
    }
    if (normalized.contains('cycl') ||
        normalized.contains('bik') ||
        normalized.contains('spin') ||
        normalized == '8' || // Health Connect EXERCISE_TYPE_BIKING
        normalized == '9') {
      // Health Connect EXERCISE_TYPE_BIKING_STATIONARY
      return SportType.cycling;
    }
    if (normalized.contains('hik') ||
        normalized == '37') {
      // Health Connect EXERCISE_TYPE_HIKING
      return SportType.hiking;
    }
    if (normalized.contains('walk') ||
        normalized == '79') {
      // Health Connect EXERCISE_TYPE_WALKING
      return SportType.walking;
    }
    if (normalized.contains('swim') ||
        normalized == '73' || // Health Connect EXERCISE_TYPE_SWIMMING_OPEN_WATER
        normalized == '74') {
      // Health Connect EXERCISE_TYPE_SWIMMING_POOL
      return SportType.swimming;
    }
    return SportType.fromGpxType(normalized);
  }
}

/// Pure-Dart assembler that converts on-device Health Connect / HealthKit
/// workout records and telemetry samples into a canonical [Activity].
class HealthWorkoutAssembler {
  const HealthWorkoutAssembler._();

  static const Duration _alignmentWindow = Duration(seconds: 15);
  static const Duration _sampleGraceWindow = Duration(seconds: 5);

  static ParseResult assemble(HealthWorkoutPayload payload) {
    final summary = payload.summary;
    var startTime = summary.startTime.toUtc();
    var endTime = summary.endTime.toUtc();
    if (endTime.isBefore(startTime)) {
      final tmp = startTime;
      startTime = endTime;
      endTime = tmp;
    }

    final diagnostics = <Diagnostic>[];
    final windowStart = startTime.subtract(_sampleGraceWindow);
    final windowEnd = endTime.add(_sampleGraceWindow);

    // 1. Clean & normalize heart-rate samples (drop <= 0 bpm).
    final hrChannelSamples = _cleanHeartRateSamples(
      payload.heartRateSamples,
      windowStart: windowStart,
      windowEnd: windowEnd,
      diagnostics: diagnostics,
    );

    // 2. Clean & normalize cadence samples (with step-interval fallback).
    final cadenceChannelSamples = _cleanCadenceSamples(
      cadenceSamples: payload.cadenceSamples,
      stepIntervals: payload.stepIntervals,
      windowStart: windowStart,
      windowEnd: windowEnd,
    );

    // 3. Clean & sort distance delta samples.
    final validDistances = <HealthDistanceSample>[];
    for (final sample in payload.distanceSamples) {
      if (sample.distanceMeters < 0 || !sample.distanceMeters.isFinite) {
        continue;
      }
      final sStart = sample.startTime.toUtc();
      final sEnd = sample.endTime.toUtc();
      if (sEnd.isBefore(windowStart) || sStart.isAfter(windowEnd)) continue;
      validDistances.add(
        HealthDistanceSample(
          startTime: sStart,
          endTime: sEnd.isBefore(sStart) ? sStart : sEnd,
          distanceMeters: sample.distanceMeters,
        ),
      );
    }
    validDistances.sort((a, b) => a.endTime.compareTo(b.endTime));

    // 4. Determine recorded total distance if present.
    final double? recordedTotalDistance = _resolveRecordedTotalDistance(
      payloadTotal: payload.totalDistanceMeters,
      summaryTotal: summary.distanceMeters,
      distanceSamples: validDistances,
    );

    // 5. Build master timeline (GPS route if present, else telemetry timeline).
    final List<Trackpoint> trackpoints;
    if (payload.routePoints.isNotEmpty) {
      trackpoints = _buildGpsTrackpoints(
        routePoints: payload.routePoints,
        hrSamples: hrChannelSamples,
        cadenceSamples: cadenceChannelSamples,
        distanceSamples: validDistances,
        recordedTotalDistance: recordedTotalDistance,
        diagnostics: diagnostics,
      );
    } else {
      trackpoints = _buildIndoorTrackpoints(
        startTime: startTime,
        endTime: endTime,
        hrSamples: hrChannelSamples,
        cadenceSamples: cadenceChannelSamples,
        distanceSamples: validDistances,
        recordedTotalDistance: recordedTotalDistance,
        diagnostics: diagnostics,
      );
    }

    if (trackpoints.isEmpty) {
      throw const ActivityParseException(
        'Selected Health workout has no valid duration or telemetry samples to import.',
      );
    }

    // 6. Compute available channels, calories, title, deviceInfo, and canonical Lap.
    final availableChannels = <Channel>{};
    var hrSum = 0;
    var hrCount = 0;
    var hrMax = 0;
    var cadSum = 0;
    var cadCount = 0;
    var cadMax = 0;

    for (final pt in trackpoints) {
      if (pt.latitude != null && pt.longitude != null) {
        availableChannels.add(Channel.gps);
      }
      if (pt.elevationMeters != null) {
        availableChannels.add(Channel.elevation);
      }
      if (pt.cumulativeDistanceMeters != null) {
        availableChannels.add(Channel.distance);
      }
      if (pt.heartRateBpm != null) {
        availableChannels.add(Channel.heartRate);
        hrSum += pt.heartRateBpm!;
        hrCount++;
        if (pt.heartRateBpm! > hrMax) hrMax = pt.heartRateBpm!;
      }
      if (pt.cadenceRpm != null) {
        availableChannels.add(Channel.cadence);
        cadSum += pt.cadenceRpm!;
        cadCount++;
        if (pt.cadenceRpm! > cadMax) cadMax = pt.cadenceRpm!;
      }
    }

    final rawCalories = payload.totalCalories ?? summary.calories;
    final calories = (rawCalories != null && rawCalories > 0)
        ? rawCalories
        : null;

    final rawTitle = summary.title?.trim();
    final title = (rawTitle != null && rawTitle.isNotEmpty)
        ? rawTitle
        : '${summary.sportType.displayName} (Health)';

    final rawDevice = summary.sourceAppName?.trim();
    final deviceInfo =
        (rawDevice != null && rawDevice.isNotEmpty) ? rawDevice : null;

    final finalDistance = trackpoints.last.cumulativeDistanceMeters ??
        recordedTotalDistance;

    final lap = Lap(
      startTime: trackpoints.first.timestamp,
      endTime: trackpoints.last.timestamp,
      distanceMeters: finalDistance,
      avgHeartRateBpm: hrCount > 0 ? (hrSum / hrCount).round() : null,
      maxHeartRateBpm: hrCount > 0 ? hrMax : null,
      avgCadenceRpm: cadCount > 0 ? (cadSum / cadCount).round() : null,
      maxCadenceRpm: cadCount > 0 ? cadMax : null,
      calories: calories,
    );

    final activity = Activity(
      title: title,
      description: '',
      sportType: summary.sportType,
      trackpoints: List.unmodifiable(trackpoints),
      laps: List.unmodifiable([lap]),
      availableChannels: Set.unmodifiable(availableChannels),
      calories: calories,
      deviceInfo: deviceInfo,
    );

    return ParseResult(
      activity: activity,
      summary: SummaryCalculator.compute(activity),
      diagnostics: List.unmodifiable(diagnostics),
    );
  }

  static double? _resolveRecordedTotalDistance({
    required double? payloadTotal,
    required double? summaryTotal,
    required List<HealthDistanceSample> distanceSamples,
  }) {
    if (payloadTotal != null && payloadTotal.isFinite && payloadTotal > 0) {
      return payloadTotal;
    }
    if (summaryTotal != null && summaryTotal.isFinite && summaryTotal > 0) {
      return summaryTotal;
    }
    if (distanceSamples.isNotEmpty) {
      var sum = 0.0;
      for (final s in distanceSamples) {
        sum += s.distanceMeters;
      }
      if (sum > 0) return sum;
    }
    return null;
  }

  static List<Trackpoint> _buildGpsTrackpoints({
    required List<HealthRoutePoint> routePoints,
    required List<({DateTime timestamp, double value})> hrSamples,
    required List<({DateTime timestamp, double value})> cadenceSamples,
    required List<HealthDistanceSample> distanceSamples,
    required double? recordedTotalDistance,
    required List<Diagnostic> diagnostics,
  }) {
    final normalized = <HealthRoutePoint>[];
    var outOfOrder = false;
    DateTime? prevTs;
    for (final pt in routePoints) {
      if (!pt.latitude.isFinite || !pt.longitude.isFinite) continue;
      if (pt.latitude < -90 ||
          pt.latitude > 90 ||
          pt.longitude < -180 ||
          pt.longitude > 180) {
        continue;
      }
      final utc = pt.timestamp.toUtc();
      if (prevTs != null && utc.isBefore(prevTs)) {
        outOfOrder = true;
      }
      prevTs = utc;
      normalized.add(
        HealthRoutePoint(
          timestamp: utc,
          latitude: pt.latitude,
          longitude: pt.longitude,
          elevationMeters:
              (pt.elevationMeters != null && pt.elevationMeters!.isFinite)
                  ? pt.elevationMeters
                  : null,
        ),
      );
    }

    if (normalized.isEmpty) return const [];

    if (outOfOrder) {
      normalized.sort((a, b) => a.timestamp.compareTo(b.timestamp));
      diagnostics.add(
        const Diagnostic(
          code: DiagnosticCode.outOfOrderTrackpointsSorted,
          severity: DiagnosticSeverity.info,
          message: 'Sorted out-of-order Health route points chronologically.',
        ),
      );
    }

    // Deduplicate identical timestamps (keep last sample at same timestamp).
    final deduped = <HealthRoutePoint>[];
    var dupCount = 0;
    for (final pt in normalized) {
      if (deduped.isNotEmpty && deduped.last.timestamp == pt.timestamp) {
        deduped[deduped.length - 1] = pt;
        dupCount++;
      } else {
        deduped.add(pt);
      }
    }
    if (dupCount > 0) {
      diagnostics.add(
        Diagnostic(
          code: DiagnosticCode.duplicateTimestampsNormalized,
          severity: DiagnosticSeverity.info,
          message:
              'Normalized $dupCount duplicate timestamp(s) in Health route.',
          count: dupCount,
        ),
      );
    }

    // Compute raw Haversine cumulative distances.
    final gpsCumulative = List<double>.filled(deduped.length, 0.0);
    for (var i = 1; i < deduped.length; i++) {
      final prev = deduped[i - 1];
      final curr = deduped[i];
      gpsCumulative[i] = gpsCumulative[i - 1] +
          SummaryCalculator.haversineMeters(
            prev.latitude,
            prev.longitude,
            curr.latitude,
            curr.longitude,
          );
    }
    final totalGpsDistance = gpsCumulative.last;

    // Determine cumulative distances along the timeline.
    final cumulativeDistances = _computeCumulativeDistances(
      timestamps: [for (final p in deduped) p.timestamp],
      gpsCumulative: gpsCumulative,
      totalGpsDistance: totalGpsDistance,
      distanceSamples: distanceSamples,
      recordedTotalDistance: recordedTotalDistance,
    );

    final trackpoints = <Trackpoint>[];
    for (var i = 0; i < deduped.length; i++) {
      final pt = deduped[i];
      final hr = _sampleAt(hrSamples, pt.timestamp)?.round();
      final cad = _sampleAt(cadenceSamples, pt.timestamp)?.round();
      trackpoints.add(
        Trackpoint(
          timestamp: pt.timestamp,
          latitude: pt.latitude,
          longitude: pt.longitude,
          elevationMeters: pt.elevationMeters,
          cumulativeDistanceMeters: cumulativeDistances[i],
          heartRateBpm: hr,
          cadenceRpm: cad,
        ),
      );
    }
    return trackpoints;
  }

  static List<Trackpoint> _buildIndoorTrackpoints({
    required DateTime startTime,
    required DateTime endTime,
    required List<({DateTime timestamp, double value})> hrSamples,
    required List<({DateTime timestamp, double value})> cadenceSamples,
    required List<HealthDistanceSample> distanceSamples,
    required double? recordedTotalDistance,
    required List<Diagnostic> diagnostics,
  }) {
    final timestampSet = <DateTime>{};
    for (final s in hrSamples) {
      timestampSet.add(s.timestamp);
    }
    for (final s in cadenceSamples) {
      timestampSet.add(s.timestamp);
    }
    for (final s in distanceSamples) {
      timestampSet.add(s.endTime);
    }

    if (endTime.isAfter(startTime)) {
      timestampSet.add(startTime);
      timestampSet.add(endTime);
    } else if (timestampSet.isEmpty) {
      return const [];
    }

    final timestamps = timestampSet.toList()..sort();

    final List<double?> cumulativeDistances;
    if (distanceSamples.isNotEmpty || recordedTotalDistance != null) {
      cumulativeDistances = _computeCumulativeDistances(
        timestamps: timestamps,
        gpsCumulative: null,
        totalGpsDistance: 0.0,
        distanceSamples: distanceSamples,
        recordedTotalDistance: recordedTotalDistance,
      );
    } else {
      cumulativeDistances = List<double?>.filled(timestamps.length, null);
    }

    final trackpoints = <Trackpoint>[];
    for (var i = 0; i < timestamps.length; i++) {
      final ts = timestamps[i];
      final hr = _sampleAt(hrSamples, ts)?.round();
      final cad = _sampleAt(cadenceSamples, ts)?.round();
      trackpoints.add(
        Trackpoint(
          timestamp: ts,
          cumulativeDistanceMeters: cumulativeDistances[i],
          heartRateBpm: hr,
          cadenceRpm: cad,
        ),
      );
    }
    return trackpoints;
  }

  static List<double> _computeCumulativeDistances({
    required List<DateTime> timestamps,
    required List<double>? gpsCumulative,
    required double totalGpsDistance,
    required List<HealthDistanceSample> distanceSamples,
    required double? recordedTotalDistance,
  }) {
    final n = timestamps.length;
    if (n == 0) return const [];

    // 1. If interval distance samples are provided, integrate them along timestamps.
    if (distanceSamples.isNotEmpty) {
      final integrated = List<double>.filled(n, 0.0);
      for (var i = 0; i < n; i++) {
        final ts = timestamps[i];
        var sum = 0.0;
        for (final sample in distanceSamples) {
          if (!ts.isBefore(sample.endTime)) {
            sum += sample.distanceMeters;
          } else if (ts.isAfter(sample.startTime)) {
            final totalMs =
                sample.endTime.difference(sample.startTime).inMilliseconds;
            if (totalMs > 0) {
              final elapsedMs =
                  ts.difference(sample.startTime).inMilliseconds;
              sum += sample.distanceMeters * (elapsedMs / totalMs);
            }
          }
        }
        integrated[i] = sum;
      }

      if (recordedTotalDistance != null &&
          recordedTotalDistance > 0 &&
          integrated.last > 0) {
        final scale = recordedTotalDistance / integrated.last;
        return [for (final d in integrated) d * scale];
      }
      if (integrated.last > 0) {
        return integrated;
      }
    }

    // 2. If GPS cumulative distance is available:
    if (gpsCumulative != null) {
      if (recordedTotalDistance != null && recordedTotalDistance > 0) {
        if (totalGpsDistance > 0) {
          final scale = recordedTotalDistance / totalGpsDistance;
          return [for (final d in gpsCumulative) d * scale];
        }
        return _linearDistanceByTime(timestamps, recordedTotalDistance);
      }
      return gpsCumulative;
    }

    // 3. Fallback: distribute recorded total distance linearly across elapsed time.
    if (recordedTotalDistance != null && recordedTotalDistance > 0) {
      return _linearDistanceByTime(timestamps, recordedTotalDistance);
    }

    return List<double>.filled(n, 0.0);
  }

  static List<double> _linearDistanceByTime(
    List<DateTime> timestamps,
    double totalDistance,
  ) {
    final n = timestamps.length;
    if (n == 0) return const [];
    final totalMs =
        timestamps.last.difference(timestamps.first).inMilliseconds;
    if (totalMs <= 0) {
      return List<double>.filled(n, totalDistance);
    }
    return [
      for (final ts in timestamps)
        totalDistance *
            (ts.difference(timestamps.first).inMilliseconds / totalMs)
                .clamp(0.0, 1.0),
    ];
  }

  static List<({DateTime timestamp, double value})> _cleanHeartRateSamples(
    List<HealthHeartRateSample> rawSamples, {
    required DateTime windowStart,
    required DateTime windowEnd,
    required List<Diagnostic> diagnostics,
  }) {
    var droppedZeroHr = 0;
    final validHr = <({DateTime timestamp, double value})>[];
    for (final sample in rawSamples) {
      final ts = sample.timestamp.toUtc();
      if (ts.isBefore(windowStart) || ts.isAfter(windowEnd)) continue;
      if (sample.bpm <= 0) {
        droppedZeroHr++;
        continue;
      }
      validHr.add((timestamp: ts, value: sample.bpm.toDouble()));
    }
    if (droppedZeroHr > 0) {
      diagnostics.add(
        Diagnostic(
          code: DiagnosticCode.zeroHeartRateDropped,
          severity: DiagnosticSeverity.info,
          message:
              'Dropped $droppedZeroHr zero or invalid heart-rate sample(s) from Health data.',
          count: droppedZeroHr,
        ),
      );
    }
    return _sortAndDeduplicateSamples(validHr);
  }

  static List<({DateTime timestamp, double value})> _cleanCadenceSamples({
    required List<HealthCadenceSample> cadenceSamples,
    required List<HealthStepIntervalSample> stepIntervals,
    required DateTime windowStart,
    required DateTime windowEnd,
  }) {
    final validCadence = <({DateTime timestamp, double value})>[];
    for (final sample in cadenceSamples) {
      final ts = sample.timestamp.toUtc();
      if (sample.rpm <= 0) continue;
      if (ts.isBefore(windowStart) || ts.isAfter(windowEnd)) continue;
      validCadence.add((timestamp: ts, value: sample.rpm.toDouble()));
    }
    if (validCadence.isEmpty && stepIntervals.isNotEmpty) {
      for (final interval in stepIntervals) {
        if (interval.steps <= 0) continue;
        final iStart = interval.startTime.toUtc();
        final iEnd = interval.endTime.toUtc();
        final durationMs = iEnd.difference(iStart).inMilliseconds;
        if (durationMs <= 0) continue;
        final mid = iStart.add(Duration(milliseconds: durationMs ~/ 2));
        if (mid.isBefore(windowStart) || mid.isAfter(windowEnd)) continue;
        final spm = (interval.steps / (durationMs / 60000.0)).clamp(1.0, 300.0);
        validCadence.add((timestamp: mid, value: spm));
      }
    }
    return _sortAndDeduplicateSamples(validCadence);
  }

  static List<({DateTime timestamp, double value})> _sortAndDeduplicateSamples(
    List<({DateTime timestamp, double value})> raw,
  ) {
    if (raw.isEmpty) return const [];
    final sorted = List<({DateTime timestamp, double value})>.from(raw)
      ..sort((a, b) => a.timestamp.compareTo(b.timestamp));
    final deduped = <({DateTime timestamp, double value})>[];
    for (final item in sorted) {
      if (deduped.isNotEmpty && deduped.last.timestamp == item.timestamp) {
        deduped[deduped.length - 1] = item;
      } else {
        deduped.add(item);
      }
    }
    return deduped;
  }

  /// Aligns a target [timestamp] against sorted telemetry [samples] via linear
  /// interpolation when bracketed within [_alignmentWindow], or nearest sample
  /// within [_alignmentWindow] at the boundaries.
  static double? _sampleAt(
    List<({DateTime timestamp, double value})> samples,
    DateTime timestamp,
  ) {
    if (samples.isEmpty) return null;

    var low = 0;
    var high = samples.length - 1;
    while (low <= high) {
      final mid = (low + high) >> 1;
      final cmp = samples[mid].timestamp.compareTo(timestamp);
      if (cmp == 0) return samples[mid].value;
      if (cmp < 0) {
        low = mid + 1;
      } else {
        high = mid - 1;
      }
    }

    final before = high >= 0 ? samples[high] : null;
    final after = low < samples.length ? samples[low] : null;

    final maxGapMs = _alignmentWindow.inMilliseconds;
    final beforeGap = before != null
        ? timestamp.difference(before.timestamp).inMilliseconds.abs()
        : null;
    final afterGap =
        after?.timestamp.difference(timestamp).inMilliseconds.abs();

    if (before != null &&
        after != null &&
        beforeGap! <= maxGapMs &&
        afterGap! <= maxGapMs) {
      final spanMs =
          after.timestamp.difference(before.timestamp).inMilliseconds;
      if (spanMs <= 0) return before.value;
      final t = timestamp.difference(before.timestamp).inMilliseconds / spanMs;
      return before.value + (after.value - before.value) * t;
    }

    if (before != null && beforeGap! <= maxGapMs) {
      if (after != null && afterGap! < beforeGap) {
        return after.value;
      }
      return before.value;
    }

    if (after != null && afterGap! <= maxGapMs) {
      return after.value;
    }

    return null;
  }
}

/// Pure-Dart enricher that blends on-device Health Heart Rate, Cadence, and
/// Calories onto an imported [Activity]'s Base Timeline using [ChannelBlender]
/// without clobbering existing GPS, elevation, recorded distance, or Channels.
class HealthBiometricsEnricher {
  const HealthBiometricsEnricher._();

  static const Duration defaultEdgeTolerance = Duration(seconds: 30);

  static HealthEnrichmentResult enrich(
    Activity baseActivity,
    HealthBiometricsPayload payload, {
    List<Diagnostic> baseDiagnostics = const [],
    Duration edgeTolerance = defaultEdgeTolerance,
  }) {
    HealthEnrichmentResult unchanged() => HealthEnrichmentResult(
          parseResult: ParseResult(
            activity: baseActivity,
            summary: SummaryCalculator.compute(baseActivity),
            diagnostics: List.unmodifiable(baseDiagnostics),
          ),
          addedChannels: const {},
          addedCalories: false,
        );

    if (baseActivity.trackpoints.isEmpty) {
      return unchanged();
    }

    final needsHr = !baseActivity.availableChannels.contains(Channel.heartRate);
    final needsCadence =
        !baseActivity.availableChannels.contains(Channel.cadence);
    final needsCalories = baseActivity.calories == null;

    if (!needsHr && !needsCadence && !needsCalories) {
      return unchanged();
    }

    var baseStart = baseActivity.trackpoints.first.timestamp.toUtc();
    var baseEnd = baseActivity.trackpoints.last.timestamp.toUtc();
    if (baseEnd.isBefore(baseStart)) {
      final tmp = baseStart;
      baseStart = baseEnd;
      baseEnd = tmp;
    }

    final windowStart = baseStart.subtract(edgeTolerance);
    final windowEnd = baseEnd.add(edgeTolerance);
    final enrichmentDiagnostics = <Diagnostic>[];

    // 1. Clean & normalize Health HR samples (only if base lacks HR).
    final hrByTimestamp = <DateTime, int>{};
    if (needsHr) {
      for (final item in HealthWorkoutAssembler._cleanHeartRateSamples(
        payload.heartRateSamples,
        windowStart: windowStart,
        windowEnd: windowEnd,
        diagnostics: enrichmentDiagnostics,
      )) {
        hrByTimestamp[item.timestamp] = item.value.round();
      }
    }

    // 2. Clean & normalize Health cadence samples with step-interval fallback
    // (only if base lacks cadence).
    final cadenceByTimestamp = <DateTime, int>{};
    if (needsCadence) {
      for (final item in HealthWorkoutAssembler._cleanCadenceSamples(
        cadenceSamples: payload.cadenceSamples,
        stepIntervals: payload.stepIntervals,
        windowStart: windowStart,
        windowEnd: windowEnd,
      )) {
        cadenceByTimestamp[item.timestamp] = item.value.round();
      }
    }

    // 3. Resolve missing Calories (only if base lacks calories).
    final healthCalories =
        (needsCalories && payload.totalCalories != null && payload.totalCalories! > 0)
            ? payload.totalCalories
            : null;

    if (hrByTimestamp.isEmpty &&
        cadenceByTimestamp.isEmpty &&
        healthCalories == null) {
      return unchanged();
    }

    // 4. Build secondary Health Activity with exact raw sample timestamps so
    // ChannelBlender's ±5s alignment preserves partial coverage gaps cleanly.
    final timestamps = <DateTime>{
      ...hrByTimestamp.keys,
      ...cadenceByTimestamp.keys,
    }.toList()
      ..sort();

    final healthTrackpoints = <Trackpoint>[
      for (final ts in timestamps)
        Trackpoint(
          timestamp: ts,
          heartRateBpm: hrByTimestamp[ts],
          cadenceRpm: cadenceByTimestamp[ts],
        ),
    ];

    final healthChannels = <Channel>{
      if (hrByTimestamp.isNotEmpty) Channel.heartRate,
      if (cadenceByTimestamp.isNotEmpty) Channel.cadence,
    };

    final healthActivity = Activity(
      title: 'Health Biometrics',
      description: '',
      sportType: baseActivity.sportType,
      trackpoints: List.unmodifiable(healthTrackpoints),
      laps: const [],
      availableChannels: Set.unmodifiable(healthChannels),
      calories: healthCalories,
    );

    const baseId = 'base';
    const healthId = 'health';

    final channelSources = <Channel, String?>{
      for (final ch in Channel.values)
        ch: baseActivity.availableChannels.contains(ch)
            ? baseId
            : (ch == Channel.heartRate && hrByTimestamp.isNotEmpty)
                ? healthId
                : (ch == Channel.cadence && cadenceByTimestamp.isNotEmpty)
                    ? healthId
                    : null,
    };

    final blendConfig = BlendConfiguration(
      baseSourceId: baseId,
      channelSources: Map.unmodifiable(channelSources),
      lapsSourceId: baseId,
      caloriesSourceId: healthCalories != null ? healthId : baseId,
      sportTypeSourceId: baseId,
      deviceInfoSourceId: baseId,
    );

    final blended = ChannelBlender.blend(
      [
        BlendSource(
          id: baseId,
          fileName: baseActivity.title,
          activity: baseActivity,
          diagnostics: baseDiagnostics,
        ),
        BlendSource(
          id: healthId,
          fileName: 'Health Biometrics',
          activity: healthActivity,
          diagnostics: enrichmentDiagnostics,
        ),
      ],
      blendConfig,
    );

    final addedChannels = <Channel>{
      if (needsHr &&
          blended.activity.availableChannels.contains(Channel.heartRate))
        Channel.heartRate,
      if (needsCadence &&
          blended.activity.availableChannels.contains(Channel.cadence))
        Channel.cadence,
    };
    final addedCalories = needsCalories && blended.activity.calories != null;

    if (addedChannels.isEmpty && !addedCalories) {
      return unchanged();
    }

    var finalActivity = blended.activity;
    if (addedCalories &&
        finalActivity.laps.length == 1 &&
        finalActivity.laps.single.calories == null) {
      final onlyLap = finalActivity.laps.single;
      finalActivity = finalActivity.copyWith(
        laps: List.unmodifiable([
          Lap(
            startTime: onlyLap.startTime,
            endTime: onlyLap.endTime,
            distanceMeters: onlyLap.distanceMeters,
            avgHeartRateBpm: onlyLap.avgHeartRateBpm,
            maxHeartRateBpm: onlyLap.maxHeartRateBpm,
            avgCadenceRpm: onlyLap.avgCadenceRpm,
            maxCadenceRpm: onlyLap.maxCadenceRpm,
            calories: finalActivity.calories,
          ),
        ]),
      );
    }

    return HealthEnrichmentResult(
      parseResult: ParseResult(
        activity: finalActivity,
        summary: SummaryCalculator.compute(finalActivity),
        diagnostics: List.unmodifiable(blended.diagnostics),
      ),
      addedChannels: Set.unmodifiable(addedChannels),
      addedCalories: addedCalories,
    );
  }
}
