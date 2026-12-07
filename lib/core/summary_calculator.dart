import 'dart:math' as math;

import 'models.dart';
import 'xml_track_codec_helpers.dart';

/// Computes canonical [ActivitySummary] metrics from an [Activity].
class SummaryCalculator {
  const SummaryCalculator._();

  static const double _earthRadiusMeters = 6371000.0;

  static ActivitySummary compute(Activity activity) {
    final points = activity.trackpoints;
    if (points.isEmpty) {
      final now = DateTime.now().toUtc();
      return ActivitySummary(
        trackpointCount: 0,
        startTime: now,
        endTime: now,
        duration: Duration.zero,
        gpsDistanceMeters: 0,
        elevationGainMeters: 0,
      );
    }

    final startTime = points.first.timestamp;
    final endTime = points.last.timestamp;
    final duration = endTime.isAfter(startTime)
        ? endTime.difference(startTime)
        : Duration.zero;

    var gpsDistance = 0.0;
    var elevationGain = 0.0;
    var hrSum = 0;
    var hrCount = 0;
    var hrMax = 0;

    Trackpoint? prevGps;
    double? prevEle;

    for (final pt in points) {
      if (pt.latitude != null && pt.longitude != null) {
        if (prevGps != null) {
          gpsDistance += haversineMeters(
            prevGps.latitude!,
            prevGps.longitude!,
            pt.latitude!,
            pt.longitude!,
          );
        }
        prevGps = pt;
      }

      if (pt.elevationMeters != null) {
        if (prevEle != null && pt.elevationMeters! > prevEle) {
          elevationGain += pt.elevationMeters! - prevEle;
        }
        prevEle = pt.elevationMeters!;
      }

      final hr = pt.heartRateBpm;
      if (hr != null && hr > 0) {
        hrSum += hr;
        hrCount++;
        if (hr > hrMax) hrMax = hr;
      }
    }

    final recordedDistance = _resolveRecordedDistance(
      points,
      activity.laps,
    );
    final effectiveDistance = recordedDistance ?? gpsDistance;

    final avgPace = (effectiveDistance > 0 && duration.inMilliseconds > 0)
        ? (duration.inMilliseconds / 1000.0) / (effectiveDistance / 1000.0)
        : null;

    return ActivitySummary(
      trackpointCount: points.length,
      startTime: startTime,
      endTime: endTime,
      duration: duration,
      gpsDistanceMeters: effectiveDistance,
      elevationGainMeters: elevationGain,
      avgHeartRateBpm: hrCount > 0 ? (hrSum / hrCount).round() : null,
      maxHeartRateBpm: hrCount > 0 ? hrMax : null,
      avgPaceSecondsPerKm: avgPace,
      calories: activity.calories,
      deviceInfo: activity.deviceInfo,
      lapCount: activity.laps.isEmpty ? 1 : activity.laps.length,
    );
  }

  static double haversineMeters(
    double lat1,
    double lon1,
    double lat2,
    double lon2,
  ) {
    final dLat = _toRadians(lat2 - lat1);
    final dLon = _toRadians(lon2 - lon1);
    final rLat1 = _toRadians(lat1);
    final rLat2 = _toRadians(lat2);

    final a = math.sin(dLat / 2) * math.sin(dLat / 2) +
        math.cos(rLat1) *
            math.cos(rLat2) *
            math.sin(dLon / 2) *
            math.sin(dLon / 2);
    final c = 2 * math.atan2(math.sqrt(a), math.sqrt(1 - a));
    return _earthRadiusMeters * c;
  }

  static double _toRadians(double degrees) => degrees * (math.pi / 180.0);

  static const double metersPerMile = 1609.344;
  static const double metersPerKm = 1000.0;
  static const double maxDistanceOverrideMeters = 500000.0;
  static const double _milestoneProximityTolerance = 0.02;
  static const double _splitTrailingEpsilonMeters = 1e-3;

  /// Computes 2D Haversine GPS distance, recorded cumulative distance,
  /// Strava Tax, and floor-truncation milestone diagnostics.
  static DistanceDiagnostics analyzeDistance(
    Activity activity, {
    required bool isImperial,
    double? distanceOverrideMeters,
  }) {
    final points = activity.trackpoints;
    var gpsDistance = 0.0;
    Trackpoint? prevGps;

    for (final pt in points) {
      if (pt.latitude != null && pt.longitude != null) {
        if (prevGps != null) {
          gpsDistance += haversineMeters(
            prevGps.latitude!,
            prevGps.longitude!,
            pt.latitude!,
            pt.longitude!,
          );
        }
        prevGps = pt;
      }
    }

    final recordedDistance = _resolveRecordedDistance(points, activity.laps);

    final effectiveDistance =
        distanceOverrideMeters ?? recordedDistance ?? gpsDistance;
    final stravaTax = (gpsDistance > 0 && (recordedDistance != null || distanceOverrideMeters != null))
        ? effectiveDistance - gpsDistance
        : null;

    final unitMeters = isImperial ? metersPerMile : metersPerKm;
    final valueInUnit = effectiveDistance / unitMeters;
    final predictedFloored = ((valueInUnit * 100.0) + 1e-9).floor() / 100.0;

    // Check if floor truncation drops a half-unit or whole-unit milestone
    // (e.g., 9.998 km -> 9.99 km instead of 10.00 km, or 4.995 -> 4.99 instead of 5.00).
    var dropsMilestone = false;
    double? nudgeDisplay;
    double? nudgeMeters;

    if (valueInUnit > 0) {
      final nextMilestone = ((valueInUnit * 2.0) - 1e-9).ceil() / 2.0;
      if (nextMilestone > predictedFloored &&
          (nextMilestone - valueInUnit) <= _milestoneProximityTolerance) {
        dropsMilestone = true;
        nudgeDisplay = double.parse(nextMilestone.toStringAsFixed(2));
        nudgeMeters = nudgeDisplay * unitMeters;
      }
    }

    return DistanceDiagnostics(
      gpsDistanceMeters: gpsDistance,
      recordedDistanceMeters: recordedDistance,
      effectiveDistanceMeters: effectiveDistance,
      stravaTaxMeters: stravaTax,
      predictedStravaDisplayValue: predictedFloored,
      isImperial: isImperial,
      dropsMilestone: dropsMilestone,
      nudgeTargetMeters: nudgeMeters,
      nudgeTargetDisplayValue: nudgeDisplay,
    );
  }

  /// Returns a new [Activity] with cumulative distances proportionally scaled to
  /// [targetDistanceMeters] and all [Lap] distances recomputed, without mutating
  /// the input [activity]. If [targetDistanceMeters] is `null`, returns [activity].
  static Activity applyDistanceOverride(
    Activity activity,
    double? targetDistanceMeters,
  ) {
    if (targetDistanceMeters == null || !targetDistanceMeters.isFinite) {
      return activity;
    }
    final points = activity.trackpoints;
    if (points.isEmpty) return activity;

    final safeTarget =
        targetDistanceMeters.clamp(0.0, maxDistanceOverrideMeters).toDouble();
    final baseDistances = _resolveEffectiveCumulativeDistances(points);

    final scaledPoints = _scalePointsByBaseDistances(
      points,
      baseDistances: baseDistances,
      startDistanceMeters: 0.0,
      targetEndMeters: safeTarget,
    );

    final scaledLaps = <Lap>[];
    if (activity.laps.isNotEmpty) {
      var prevLapEndDist = 0.0;
      for (var i = 0; i < activity.laps.length; i++) {
        final lap = activity.laps[i];
        Trackpoint? lastInLap;
        for (final pt in scaledPoints) {
          final afterStart = i == 0
              ? !pt.timestamp.isBefore(lap.startTime)
              : pt.timestamp.isAfter(lap.startTime);
          if (afterStart && !pt.timestamp.isAfter(lap.endTime)) {
            lastInLap = pt;
          }
        }
        final endDist = lastInLap?.cumulativeDistanceMeters ?? prevLapEndDist;
        final lapDist = math.max(0.0, endDist - prevLapEndDist);
        prevLapEndDist = endDist;
        scaledLaps.add(
          Lap(
            startTime: lap.startTime,
            endTime: lap.endTime,
            distanceMeters: lapDist,
            avgHeartRateBpm: lap.avgHeartRateBpm,
            maxHeartRateBpm: lap.maxHeartRateBpm,
            avgCadenceRpm: lap.avgCadenceRpm,
            maxCadenceRpm: lap.maxCadenceRpm,
            calories: lap.calories,
          ),
        );
      }
    }

    return activity.copyWith(
      trackpoints: scaledPoints,
      laps: scaledLaps,
      availableChannels: {
        ...activity.availableChannels,
        Channel.distance,
      },
    );
  }

  /// Proportionally distributes [spanMeters] across [points] starting from
  /// [startDistanceMeters], using 2D Haversine segments (falling back to
  /// elapsed time or sample index when GPS distance is zero). When [spanMeters]
  /// is `null`, the 2D Haversine span is used directly.
  static List<Trackpoint> distributeDistanceRange(
    List<Trackpoint> points, {
    double? spanMeters,
    double startDistanceMeters = 0.0,
    Trackpoint? precedingPoint,
  }) {
    if (points.isEmpty) return points;
    final baseDistances = List<double>.filled(points.length, 0.0);
    var cumulative = 0.0;
    Trackpoint? prevGps = (precedingPoint != null &&
            precedingPoint.latitude != null &&
            precedingPoint.longitude != null)
        ? precedingPoint
        : null;

    for (var i = 0; i < points.length; i++) {
      final pt = points[i];
      if (pt.latitude != null && pt.longitude != null) {
        if (prevGps != null) {
          cumulative += haversineMeters(
            prevGps.latitude!,
            prevGps.longitude!,
            pt.latitude!,
            pt.longitude!,
          );
        }
        prevGps = pt;
      }
      baseDistances[i] = cumulative;
    }

    final safeSpan = math.max(0.0, spanMeters ?? baseDistances.last);
    return _scalePointsByBaseDistances(
      points,
      baseDistances: baseDistances,
      startDistanceMeters: startDistanceMeters,
      targetEndMeters: startDistanceMeters + safeSpan,
      precedingPoint: precedingPoint,
    );
  }

  static double? _resolveRecordedDistance(
    List<Trackpoint> points,
    List<Lap> laps,
  ) {
    double? recordedDistance;
    for (final pt in points) {
      if (pt.cumulativeDistanceMeters != null) {
        recordedDistance = pt.cumulativeDistanceMeters;
      }
    }
    if (recordedDistance != null) return recordedDistance;

    if (laps.isNotEmpty) {
      var lapSum = 0.0;
      var hasLapDist = false;
      for (final lap in laps) {
        if (lap.distanceMeters != null) {
          lapSum += lap.distanceMeters!;
          hasLapDist = true;
        }
      }
      if (hasLapDist) return lapSum;
    }
    return null;
  }

  static List<Trackpoint> _scalePointsByBaseDistances(
    List<Trackpoint> points, {
    required List<double> baseDistances,
    required double startDistanceMeters,
    required double targetEndMeters,
    Trackpoint? precedingPoint,
  }) {
    final baseTotal = baseDistances.last;
    final span = math.max(0.0, targetEndMeters - startDistanceMeters);
    final originTime = precedingPoint?.timestamp ?? points.first.timestamp;
    final totalDurationMs =
        points.last.timestamp.difference(originTime).inMilliseconds;

    final scaledPoints = <Trackpoint>[];
    for (var i = 0; i < points.length; i++) {
      final pt = points[i];
      final double scaledDist;
      if (i == points.length - 1) {
        scaledDist = startDistanceMeters + span;
      } else if (baseTotal > 0) {
        scaledDist = startDistanceMeters + baseDistances[i] * (span / baseTotal);
      } else if (totalDurationMs > 0) {
        final elapsedMs =
            math.max(0, pt.timestamp.difference(originTime).inMilliseconds);
        scaledDist = startDistanceMeters + span * (elapsedMs / totalDurationMs);
      } else if (precedingPoint != null) {
        scaledDist = startDistanceMeters + span * ((i + 1) / points.length);
      } else if (points.length > 1) {
        scaledDist = startDistanceMeters + span * (i / (points.length - 1));
      } else {
        scaledDist = startDistanceMeters + span;
      }

      scaledPoints.add(
        Trackpoint(
          timestamp: pt.timestamp,
          latitude: pt.latitude,
          longitude: pt.longitude,
          elevationMeters: pt.elevationMeters,
          cumulativeDistanceMeters: scaledDist,
          heartRateBpm: pt.heartRateBpm,
          cadenceRpm: pt.cadenceRpm,
          powerWatts: pt.powerWatts,
          temperatureCelsius: pt.temperatureCelsius,
        ),
      );
    }
    return scaledPoints;
  }

  /// Returns a new [Activity] with elevation scaled to [targetGainMeters]
  /// and/or shifted by [offsetMeters] without mutating the input [activity].
  static Activity applyElevationOverride(
    Activity activity, {
    double? targetGainMeters,
    double? offsetMeters,
  }) {
    final safeTargetGain = (targetGainMeters != null &&
            targetGainMeters.isFinite &&
            targetGainMeters >= 0)
        ? targetGainMeters
        : null;
    final safeOffset =
        (offsetMeters != null && offsetMeters.isFinite) ? offsetMeters : null;

    if (safeTargetGain == null && (safeOffset == null || safeOffset == 0.0)) {
      return activity;
    }

    final points = activity.trackpoints;
    if (points.isEmpty) return activity;

    double? firstEle;
    double? prevEle;
    var sourceGain = 0.0;
    for (final pt in points) {
      final ele = pt.elevationMeters;
      if (ele != null) {
        firstEle ??= ele;
        if (prevEle != null && ele > prevEle) {
          sourceGain += ele - prevEle;
        }
        prevEle = ele;
      }
    }

    List<double>? syntheticProgress;
    if (safeTargetGain != null && sourceGain == 0.0 && safeTargetGain > 0.0) {
      syntheticProgress = _computeNormalizedProgress(activity);
    }

    final updatedPoints = <Trackpoint>[];
    var hasElevation = false;
    for (var i = 0; i < points.length; i++) {
      final pt = points[i];
      var newEle = pt.elevationMeters;

      if (safeTargetGain != null) {
        if (sourceGain > 0.0) {
          if (newEle != null) {
            newEle =
                firstEle! + (newEle - firstEle) * (safeTargetGain / sourceGain);
          }
        } else if (safeTargetGain == 0.0) {
          newEle = firstEle ?? 0.0;
        } else {
          newEle = safeTargetGain * syntheticProgress![i];
        }
      }

      if (safeOffset != null) {
        if (newEle != null) {
          newEle += safeOffset;
        } else if (firstEle == null && safeTargetGain == null) {
          newEle = safeOffset;
        }
      }

      if (newEle != null) {
        hasElevation = true;
      }

      updatedPoints.add(
        Trackpoint(
          timestamp: pt.timestamp,
          latitude: pt.latitude,
          longitude: pt.longitude,
          elevationMeters: newEle,
          cumulativeDistanceMeters: pt.cumulativeDistanceMeters,
          heartRateBpm: pt.heartRateBpm,
          cadenceRpm: pt.cadenceRpm,
          powerWatts: pt.powerWatts,
          temperatureCelsius: pt.temperatureCelsius,
        ),
      );
    }

    final channels = {...activity.availableChannels};
    if (hasElevation) {
      channels.add(Channel.elevation);
    }

    return activity.copyWith(
      trackpoints: updatedPoints,
      availableChannels: channels,
    );
  }

  /// Computes uniform distance-bounded [PaceSplit] rows for [activity] after
  /// optional [distanceOverrideMeters] and optional [paceOverride], without
  /// mutating [activity].
  static List<PaceSplit> computePaceSplits(
    Activity activity, {
    double? distanceOverrideMeters,
    PaceOverride? paceOverride,
    double splitLengthMeters = PaceOverride.metricSplitLengthMeters,
  }) {
    final baseActivity = distanceOverrideMeters != null
        ? applyDistanceOverride(activity, distanceOverrideMeters)
        : activity;
    final points = baseActivity.trackpoints;
    if (points.length < 2 ||
        !splitLengthMeters.isFinite ||
        splitLengthMeters <= 0) {
      return const [];
    }

    final distances = _resolveMonotonicEffectiveDistances(baseActivity);
    final totalDist = distances.last;
    final splits = _partitionSplits(totalDist, splitLengthMeters);
    if (splits.isEmpty) return const [];

    final apportioned = _apportionSegmentsToSplits(
      points,
      distances,
      splits,
      splitLengthMeters,
    );
    final totalSourceDurationMs = apportioned.splitSourceDurationMs
        .fold<double>(0.0, (sum, dt) => sum + dt);

    final activeOverride =
        (paceOverride != null && paceOverride.isActive) ? paceOverride : null;

    List<double>? mismatchedEffectiveSplitDurationMs;
    if (activeOverride != null &&
        activeOverride.mode == PaceOverrideMode.perSplit &&
        (activeOverride.splitLengthMeters - splitLengthMeters).abs() >
            _splitTrailingEpsilonMeters) {
      final retimed = applyPaceOverride(baseActivity, activeOverride);
      mismatchedEffectiveSplitDurationMs = _apportionSegmentsToSplits(
        retimed.trackpoints,
        distances,
        splits,
        splitLengthMeters,
      ).splitSourceDurationMs;
    }

    return [
      for (final split in splits)
        () {
          final sourceDurationMs =
              apportioned.splitSourceDurationMs[split.index];
          final double? sourcePace =
              (split.distanceMeters > 0 && sourceDurationMs > 0)
                  ? sourceDurationMs / split.distanceMeters
                  : null;

          var effectivePace = sourcePace;
          var isOverridden = false;

          if (activeOverride != null) {
            if (activeOverride.mode == PaceOverrideMode.overall) {
              final targetOverallPace = activeOverride.overallPaceSecondsPerKm!;
              if (totalSourceDurationMs > 0) {
                if (sourcePace != null) {
                  final targetTotalMs = totalDist * targetOverallPace;
                  effectivePace =
                      sourcePace * (targetTotalMs / totalSourceDurationMs);
                }
              } else {
                effectivePace = targetOverallPace;
              }
            } else if (mismatchedEffectiveSplitDurationMs != null) {
              final effectiveDurationMs =
                  mismatchedEffectiveSplitDurationMs[split.index];
              effectivePace =
                  (split.distanceMeters > 0 && effectiveDurationMs > 0)
                      ? effectiveDurationMs / split.distanceMeters
                      : null;
            } else {
              final targetSplitPace =
                  activeOverride.splitPacesSecondsPerKm[split.index];
              if (targetSplitPace != null &&
                  targetSplitPace.isFinite &&
                  targetSplitPace > 0) {
                effectivePace = targetSplitPace;
                isOverridden = true;
              }
            }
          }

          return PaceSplit(
            index: split.index,
            startDistanceMeters: split.startMeters,
            endDistanceMeters: split.endMeters,
            distanceMeters: split.distanceMeters,
            sourcePaceSecondsPerKm: sourcePace,
            effectivePaceSecondsPerKm: effectivePace,
            isOverridden: isOverridden,
            isPartial: split.isPartial,
          );
        }(),
    ];
  }

  /// Retimes [activity] trackpoint timestamps and remaps [Lap] boundaries to
  /// satisfy [paceOverride] while holding distances fixed and without mutating
  /// the input [activity].
  static Activity applyPaceOverride(
    Activity activity,
    PaceOverride? paceOverride,
  ) {
    if (paceOverride == null || !paceOverride.isActive) return activity;
    final points = activity.trackpoints;
    if (points.length < 2) return activity;

    final distances = _resolveMonotonicEffectiveDistances(activity);
    final totalDist = distances.last;
    if (!totalDist.isFinite || totalDist <= 0) return activity;

    final segmentSourceDtMs = List<double>.generate(
      points.length - 1,
      (i) => math.max(
        0,
        points[i + 1].timestamp.difference(points[i].timestamp).inMilliseconds,
      ).toDouble(),
    );
    final totalSourceMs =
        segmentSourceDtMs.fold<double>(0.0, (sum, dt) => sum + dt);

    late final List<double> retimedSegmentDtMs;
    if (paceOverride.mode == PaceOverrideMode.overall) {
      final targetTotalMs = totalDist * paceOverride.overallPaceSecondsPerKm!;
      retimedSegmentDtMs = List<double>.generate(points.length - 1, (i) {
        if (totalSourceMs > 0) {
          return segmentSourceDtMs[i] * (targetTotalMs / totalSourceMs);
        }
        final dd = math.max(0.0, distances[i + 1] - distances[i]);
        return targetTotalMs * (dd / totalDist);
      });
    } else {
      final splitLen = paceOverride.splitLengthMeters;
      final splits = _partitionSplits(totalDist, splitLen);
      if (splits.isEmpty) return activity;
      final apportioned = _apportionSegmentsToSplits(
        points,
        distances,
        splits,
        splitLen,
      );
      retimedSegmentDtMs = List<double>.generate(points.length - 1, (i) {
        var segmentDt = 0.0;
        for (final portion in apportioned.segmentPortions[i]) {
          final targetPace =
              paceOverride.splitPacesSecondsPerKm[portion.splitIndex];
          if (targetPace != null && targetPace.isFinite && targetPace > 0) {
            final split = splits[portion.splitIndex - 1];
            final targetSplitMs = split.distanceMeters * targetPace;
            final splitSourceMs =
                apportioned.splitSourceDurationMs[portion.splitIndex];
            if (splitSourceMs > 0) {
              segmentDt += portion.sourceDtMs * (targetSplitMs / splitSourceMs);
            } else if (split.distanceMeters > 0) {
              segmentDt +=
                  targetSplitMs * (portion.distanceMeters / split.distanceMeters);
            }
          } else {
            segmentDt += portion.sourceDtMs;
          }
        }
        return segmentDt;
      });
    }

    const maxElapsedMs = XmlTrackCodecHelpers.maxLapDurationSeconds * 1000;
    final anchorStart = points.first.timestamp;
    var elapsedMs = 0.0;
    var prevTimestamp = anchorStart;
    final retimedPoints = <Trackpoint>[
      _copyTrackpointWithTimestamp(points.first, anchorStart),
    ];
    for (var i = 1; i < points.length; i++) {
      elapsedMs += retimedSegmentDtMs[i - 1];
      if (!elapsedMs.isFinite || elapsedMs < 0 || elapsedMs > maxElapsedMs) {
        return activity;
      }
      var ts = anchorStart.add(Duration(milliseconds: elapsedMs.round()));
      if (ts.isBefore(prevTimestamp)) {
        ts = prevTimestamp;
      }
      prevTimestamp = ts;
      retimedPoints.add(_copyTrackpointWithTimestamp(points[i], ts));
    }

    final remappedLaps = _remapLapsThroughTimeline(
      activity.laps,
      sourcePoints: points,
      retimedPoints: retimedPoints,
    );

    return activity.copyWith(
      trackpoints: retimedPoints,
      laps: remappedLaps,
    );
  }

  static List<_SplitPartition> _partitionSplits(
    double totalDist,
    double splitLen,
  ) {
    if (!totalDist.isFinite ||
        totalDist <= 0 ||
        !splitLen.isFinite ||
        splitLen < PaceOverride.minSplitLengthMeters) {
      return const [];
    }
    final rawSplits = totalDist / splitLen;
    if (!rawSplits.isFinite) return const [];
    final int splitCount;
    if (rawSplits >= PaceOverride.maxPaceSplits) {
      splitCount = PaceOverride.maxPaceSplits;
    } else {
      final fullSplits = rawSplits.floor();
      final remainder = totalDist - fullSplits * splitLen;
      final hasTrailing =
          remainder > _splitTrailingEpsilonMeters ||
          (fullSplits == 0 && totalDist > 0);
      splitCount = (hasTrailing ? fullSplits + 1 : fullSplits)
          .clamp(0, PaceOverride.maxPaceSplits);
    }
    if (splitCount <= 0) return const [];

    return [
      for (var k = 1; k <= splitCount; k++)
        () {
          final start = (k - 1) * splitLen;
          final end = k == splitCount ? totalDist : k * splitLen;
          final dist = math.max(0.0, end - start);
          final isPartial = dist < splitLen - _splitTrailingEpsilonMeters;
          return (
            index: k,
            startMeters: start,
            endMeters: end,
            distanceMeters: dist,
            isPartial: isPartial,
          );
        }(),
    ];
  }

  static _ApportionedTimeline _apportionSegmentsToSplits(
    List<Trackpoint> points,
    List<double> distances,
    List<_SplitPartition> splits,
    double splitLen,
  ) {
    final splitCount = splits.length;
    final splitSourceDurationMs = List<double>.filled(splitCount + 1, 0.0);
    final segmentPortions = <List<_SegmentPortion>>[];

    for (var i = 0; i < points.length - 1; i++) {
      final d0 = distances[i];
      final d1 = distances[i + 1];
      final dd = d1 - d0;
      final dtMs = math.max(
        0,
        points[i + 1].timestamp.difference(points[i].timestamp).inMilliseconds,
      ).toDouble();
      final portions = <_SegmentPortion>[];

      if (dd <= 0) {
        final splitIndex = ((d0 / splitLen).floor() + 1).clamp(1, splitCount);
        portions.add((
          splitIndex: splitIndex,
          sourceDtMs: dtMs,
          distanceMeters: 0.0,
        ));
        splitSourceDurationMs[splitIndex] += dtMs;
      } else {
        var kStart = ((d0 / splitLen).floor() + 1).clamp(1, splitCount);
        while (kStart > 1 && splits[kStart - 2].endMeters > d0) {
          kStart--;
        }
        for (var k = kStart; k <= splitCount; k++) {
          final split = splits[k - 1];
          if (split.startMeters >= d1) break;
          final overlapDist =
              math.min(d1, split.endMeters) - math.max(d0, split.startMeters);
          if (overlapDist > 0) {
            final portionDtMs = dtMs * (overlapDist / dd);
            portions.add((
              splitIndex: k,
              sourceDtMs: portionDtMs,
              distanceMeters: overlapDist,
            ));
            splitSourceDurationMs[k] += portionDtMs;
          }
        }
      }

      segmentPortions.add(portions);
    }

    return (
      segmentPortions: segmentPortions,
      splitSourceDurationMs: splitSourceDurationMs,
    );
  }

  static List<Lap> _remapLapsThroughTimeline(
    List<Lap> laps, {
    required List<Trackpoint> sourcePoints,
    required List<Trackpoint> retimedPoints,
  }) {
    if (laps.isEmpty) return laps;
    final sourceStart = sourcePoints.first.timestamp;
    final sourceEnd = sourcePoints.last.timestamp;
    final minTs = retimedPoints.first.timestamp;
    final maxTs = retimedPoints.last.timestamp;

    if (laps.length == 1 &&
        sourceStart == sourceEnd &&
        !laps.single.startTime.isAfter(sourceStart) &&
        !laps.single.endTime.isBefore(sourceEnd)) {
      return [_copyLapWithTimes(laps.single, minTs, maxTs)];
    }

    return [
      for (final lap in laps)
        () {
          var start = _remapTimestampThroughTimeline(
            lap.startTime,
            sourcePoints: sourcePoints,
            retimedPoints: retimedPoints,
          );
          var end = _remapTimestampThroughTimeline(
            lap.endTime,
            sourcePoints: sourcePoints,
            retimedPoints: retimedPoints,
          );
          if (start.isBefore(minTs)) start = minTs;
          if (start.isAfter(maxTs)) start = maxTs;
          if (end.isBefore(start)) end = start;
          if (end.isAfter(maxTs)) end = maxTs;
          return _copyLapWithTimes(lap, start, end);
        }(),
    ];
  }

  static Lap _copyLapWithTimes(Lap lap, DateTime startTime, DateTime endTime) {
    return Lap(
      startTime: startTime,
      endTime: endTime,
      distanceMeters: lap.distanceMeters,
      avgHeartRateBpm: lap.avgHeartRateBpm,
      maxHeartRateBpm: lap.maxHeartRateBpm,
      avgCadenceRpm: lap.avgCadenceRpm,
      maxCadenceRpm: lap.maxCadenceRpm,
      calories: lap.calories,
    );
  }

  static DateTime _remapTimestampThroughTimeline(
    DateTime target, {
    required List<Trackpoint> sourcePoints,
    required List<Trackpoint> retimedPoints,
  }) {
    if (!target.isAfter(sourcePoints.first.timestamp)) {
      return retimedPoints.first.timestamp;
    }
    if (!target.isBefore(sourcePoints.last.timestamp)) {
      return retimedPoints.last.timestamp;
    }

    var lo = 0;
    var hi = sourcePoints.length - 1;
    while (lo + 1 < hi) {
      final mid = lo + ((hi - lo) >> 1);
      final midTs = sourcePoints[mid].timestamp;
      if (midTs == target) {
        return retimedPoints[mid].timestamp;
      }
      if (midTs.isBefore(target)) {
        lo = mid;
      } else {
        hi = mid;
      }
    }

    final startSource = sourcePoints[lo].timestamp;
    final endSource = sourcePoints[hi].timestamp;
    if (target == startSource) return retimedPoints[lo].timestamp;
    if (target == endSource) return retimedPoints[hi].timestamp;

    final sourceSpanMs = endSource.difference(startSource).inMilliseconds;
    if (sourceSpanMs <= 0) return retimedPoints[lo].timestamp;

    final retimedSpanMs = retimedPoints[hi]
        .timestamp
        .difference(retimedPoints[lo].timestamp)
        .inMilliseconds;
    final ratio = target.difference(startSource).inMilliseconds / sourceSpanMs;
    return retimedPoints[lo].timestamp.add(
      Duration(milliseconds: (retimedSpanMs * ratio).round()),
    );
  }

  static Trackpoint _copyTrackpointWithTimestamp(
    Trackpoint pt,
    DateTime timestamp,
  ) {
    return Trackpoint(
      timestamp: timestamp,
      latitude: pt.latitude,
      longitude: pt.longitude,
      elevationMeters: pt.elevationMeters,
      cumulativeDistanceMeters: pt.cumulativeDistanceMeters,
      heartRateBpm: pt.heartRateBpm,
      cadenceRpm: pt.cadenceRpm,
      powerWatts: pt.powerWatts,
      temperatureCelsius: pt.temperatureCelsius,
    );
  }

  static List<double> _resolveEffectiveCumulativeDistances(
    List<Trackpoint> points,
  ) {
    final baseDistances = List<double>.filled(points.length, 0.0);
    var cumulative = 0.0;
    Trackpoint? prevGps;

    for (var i = 0; i < points.length; i++) {
      final pt = points[i];
      if (pt.latitude != null && pt.longitude != null) {
        if (prevGps != null) {
          cumulative += haversineMeters(
            prevGps.latitude!,
            prevGps.longitude!,
            pt.latitude!,
            pt.longitude!,
          );
        }
        prevGps = pt;
      }
      if (pt.cumulativeDistanceMeters != null) {
        cumulative = math.max(cumulative, pt.cumulativeDistanceMeters!);
      }
      baseDistances[i] = pt.cumulativeDistanceMeters ?? cumulative;
    }
    return baseDistances;
  }

  static List<double> _resolveMonotonicEffectiveDistances(Activity activity) {
    final points = activity.trackpoints;
    if (points.isEmpty) return const [];

    final distances = _resolveEffectiveCumulativeDistances(points);
    final hasPointDistance =
        points.any((p) => p.cumulativeDistanceMeters != null);

    if (!hasPointDistance) {
      final lapRecordedDistance =
          _resolveRecordedDistance(points, activity.laps);
      if (lapRecordedDistance != null) {
        final safeTarget = math.max(0.0, lapRecordedDistance);
        if (points.length == 1) {
          return [0.0];
        }
        final gpsTotal = distances.last;
        if (gpsTotal > 0) {
          for (var i = 0; i < distances.length; i++) {
            distances[i] = (i == distances.length - 1)
                ? safeTarget
                : distances[i] * (safeTarget / gpsTotal);
          }
        } else {
          final origin = points.first.timestamp;
          final totalDurationMs =
              points.last.timestamp.difference(origin).inMilliseconds;
          for (var i = 0; i < points.length; i++) {
            if (i == points.length - 1) {
              distances[i] = safeTarget;
            } else if (totalDurationMs > 0) {
              final elapsedMs = math.max(
                0,
                points[i].timestamp.difference(origin).inMilliseconds,
              );
              distances[i] = safeTarget * (elapsedMs / totalDurationMs);
            } else {
              distances[i] = safeTarget * (i / (points.length - 1));
            }
          }
        }
      }
    }

    var prev = 0.0;
    for (var i = 0; i < distances.length; i++) {
      final d = distances[i];
      prev = d.isFinite ? math.max(prev, d) : prev;
      distances[i] = prev;
    }
    return distances;
  }

  static List<double> _computeNormalizedProgress(Activity activity) {
    final points = activity.trackpoints;
    if (points.length <= 1) {
      return List<double>.filled(points.length, 0.0);
    }
    final distances = _resolveMonotonicEffectiveDistances(activity);
    final startDist = distances.first;
    final totalDist = distances.last - startDist;
    if (totalDist > 0) {
      return [
        for (final d in distances)
          math.max(0.0, math.min(1.0, (d - startDist) / totalDist)),
      ];
    }

    final origin = points.first.timestamp;
    final totalDurationMs = points.last.timestamp.difference(origin).inMilliseconds;
    if (totalDurationMs > 0) {
      return [
        for (final pt in points)
          math.max(
            0.0,
            math.min(
              1.0,
              pt.timestamp.difference(origin).inMilliseconds / totalDurationMs,
            ),
          ),
      ];
    }

    return [
      for (var i = 0; i < points.length; i++) i / (points.length - 1),
    ];
  }

  /// Applies metadata edits, Distance Override, Pace Override, Elevation
  /// Override, and Channel stripping to [activity] without mutating the input.
  static Activity applyEdits(Activity activity, ActivityEdit edit) {
    var baseActivity = edit.distanceOverrideMeters != null
        ? applyDistanceOverride(activity, edit.distanceOverrideMeters)
        : activity;

    if (edit.hasActivePaceOverride) {
      baseActivity = applyPaceOverride(baseActivity, edit.paceOverride);
    }

    if (edit.hasActiveElevationOverride) {
      baseActivity = applyElevationOverride(
        baseActivity,
        targetGainMeters: edit.elevationGainOverrideMeters,
        offsetMeters: edit.elevationOffsetMeters,
      );
    }

    final stripped = edit.strippedChannels;
    final stripGps = stripped.contains(StrippableChannel.gps);
    final stripEle = stripped.contains(StrippableChannel.elevation);
    final stripHr = stripped.contains(StrippableChannel.heartRate);
    final stripCad = stripped.contains(StrippableChannel.cadence);
    final stripPower = stripped.contains(StrippableChannel.power);
    final stripTemp = stripped.contains(StrippableChannel.temperature);
    final stripCalories =
        edit.clearCalories || stripped.contains(StrippableChannel.calories);
    final stripLaps = stripped.contains(StrippableChannel.laps);
    final stripDeviceInfo =
        edit.clearDeviceInfo || stripped.contains(StrippableChannel.deviceInfo);

    var points = baseActivity.trackpoints;
    if (stripGps && points.isNotEmpty) {
      points = _ensureCumulativeDistancesBeforeGpsStrip(points);
    }

    final strippedPoints = <Trackpoint>[];
    final channels = <Channel>{};
    for (final pt in points) {
      final lat = stripGps ? null : pt.latitude;
      final lon = stripGps ? null : pt.longitude;
      final ele = stripEle ? null : pt.elevationMeters;
      final dist = pt.cumulativeDistanceMeters;
      final hr = stripHr ? null : pt.heartRateBpm;
      final cad = stripCad ? null : pt.cadenceRpm;
      final pwr = stripPower ? null : pt.powerWatts;
      final temp = stripTemp ? null : pt.temperatureCelsius;

      if (lat != null && lon != null) channels.add(Channel.gps);
      if (ele != null) channels.add(Channel.elevation);
      if (dist != null) channels.add(Channel.distance);
      if (hr != null) channels.add(Channel.heartRate);
      if (cad != null) channels.add(Channel.cadence);
      if (pwr != null) channels.add(Channel.power);
      if (temp != null) channels.add(Channel.temperature);

      strippedPoints.add(
        Trackpoint(
          timestamp: pt.timestamp,
          latitude: lat,
          longitude: lon,
          elevationMeters: ele,
          cumulativeDistanceMeters: dist,
          heartRateBpm: hr,
          cadenceRpm: cad,
          powerWatts: pwr,
          temperatureCelsius: temp,
        ),
      );
    }

    final effectiveCalories =
        stripCalories ? null : (edit.caloriesOverride ?? baseActivity.calories);
    final effectiveDeviceInfo = stripDeviceInfo
        ? null
        : (edit.deviceInfoOverride != null
            ? (edit.deviceInfoOverride!.trim().isEmpty
                ? null
                : edit.deviceInfoOverride!.trim())
            : baseActivity.deviceInfo);

    final List<Lap> effectiveLaps;
    if (stripLaps && strippedPoints.isNotEmpty) {
      effectiveLaps = [
        _buildCollapsedLap(
          strippedPoints,
          calories: effectiveCalories,
          stripHr: stripHr,
          stripCad: stripCad,
        ),
      ];
    } else {
      final redistributedLapCalories =
          (!stripCalories && edit.caloriesOverride != null)
              ? _distributeLapCalories(baseActivity.laps, effectiveCalories!)
              : null;
      effectiveLaps = [
        for (var i = 0; i < baseActivity.laps.length; i++)
          Lap(
            startTime: baseActivity.laps[i].startTime,
            endTime: baseActivity.laps[i].endTime,
            distanceMeters: baseActivity.laps[i].distanceMeters,
            avgHeartRateBpm:
                stripHr ? null : baseActivity.laps[i].avgHeartRateBpm,
            maxHeartRateBpm:
                stripHr ? null : baseActivity.laps[i].maxHeartRateBpm,
            avgCadenceRpm:
                stripCad ? null : baseActivity.laps[i].avgCadenceRpm,
            maxCadenceRpm:
                stripCad ? null : baseActivity.laps[i].maxCadenceRpm,
            calories: stripCalories
                ? null
                : (redistributedLapCalories != null
                    ? redistributedLapCalories[i]
                    : baseActivity.laps[i].calories),
          ),
      ];
    }

    return Activity(
      title: edit.title ?? baseActivity.title,
      description: edit.description ?? baseActivity.description,
      sportType: edit.sportType ?? baseActivity.sportType,
      trackpoints: strippedPoints,
      laps: effectiveLaps,
      availableChannels: channels,
      calories: effectiveCalories,
      deviceInfo: effectiveDeviceInfo,
    );
  }

  static List<Trackpoint> _ensureCumulativeDistancesBeforeGpsStrip(
    List<Trackpoint> points,
  ) {
    if (points.every((p) => p.cumulativeDistanceMeters != null)) {
      return points;
    }
    final result = <Trackpoint>[];
    var cumulative = 0.0;
    Trackpoint? prevGps;
    for (final pt in points) {
      if (pt.latitude != null && pt.longitude != null) {
        if (prevGps != null) {
          cumulative += haversineMeters(
            prevGps.latitude!,
            prevGps.longitude!,
            pt.latitude!,
            pt.longitude!,
          );
        }
        prevGps = pt;
      }
      final dist = pt.cumulativeDistanceMeters ?? cumulative;
      result.add(
        Trackpoint(
          timestamp: pt.timestamp,
          latitude: pt.latitude,
          longitude: pt.longitude,
          elevationMeters: pt.elevationMeters,
          cumulativeDistanceMeters: dist,
          heartRateBpm: pt.heartRateBpm,
          cadenceRpm: pt.cadenceRpm,
          powerWatts: pt.powerWatts,
          temperatureCelsius: pt.temperatureCelsius,
        ),
      );
    }
    return result;
  }

  static List<int> _distributeLapCalories(List<Lap> laps, int totalCalories) {
    if (laps.isEmpty) return const [];
    if (laps.length == 1) return [totalCalories];
    final totalMs = laps.fold<int>(
      0,
      (sum, lap) => sum + lap.duration.inMilliseconds,
    );
    final result = List<int>.filled(laps.length, 0);
    if (totalMs <= 0) {
      result[0] = totalCalories;
      return result;
    }
    var assigned = 0;
    for (var i = 0; i < laps.length - 1; i++) {
      final share =
          (totalCalories * (laps[i].duration.inMilliseconds / totalMs))
              .floor();
      result[i] = share;
      assigned += share;
    }
    result[laps.length - 1] = totalCalories - assigned;
    return result;
  }

  static Lap _buildCollapsedLap(
    List<Trackpoint> points, {
    required int? calories,
    required bool stripHr,
    required bool stripCad,
  }) {
    var hrSum = 0;
    var hrCount = 0;
    var hrMax = 0;
    var cadSum = 0;
    var cadCount = 0;
    var cadMax = 0;

    for (final pt in points) {
      if (!stripHr && pt.heartRateBpm != null && pt.heartRateBpm! > 0) {
        hrSum += pt.heartRateBpm!;
        hrCount++;
        if (pt.heartRateBpm! > hrMax) hrMax = pt.heartRateBpm!;
      }
      if (!stripCad && pt.cadenceRpm != null && pt.cadenceRpm! > 0) {
        cadSum += pt.cadenceRpm!;
        cadCount++;
        if (pt.cadenceRpm! > cadMax) cadMax = pt.cadenceRpm!;
      }
    }

    double? distanceMeters;
    final firstDist = points.first.cumulativeDistanceMeters;
    final lastDist = points.last.cumulativeDistanceMeters;
    if (lastDist != null) {
      distanceMeters = math.max(0.0, lastDist - (firstDist ?? 0.0));
    }

    return Lap(
      startTime: points.first.timestamp,
      endTime: points.last.timestamp,
      distanceMeters: distanceMeters,
      avgHeartRateBpm: hrCount > 0 ? (hrSum / hrCount).round() : null,
      maxHeartRateBpm: hrCount > 0 ? hrMax : null,
      avgCadenceRpm: cadCount > 0 ? (cadSum / cadCount).round() : null,
      maxCadenceRpm: cadCount > 0 ? cadMax : null,
      calories: calories,
    );
  }

  /// Evaluates format-specific lossy-export and blocking warnings for
  /// [activity] with [edit] applied under [format].
  static List<ExportWarning> analyzeExportWarnings(
    Activity activity,
    ActivityEdit edit,
    ExportFormat format,
  ) {
    final warnings = <ExportWarning>[];
    final stripped = edit.strippedChannels;
    final effectiveTitle = (edit.title ?? activity.title).trim();
    final effectiveDesc = (edit.description ?? activity.description).trim();
    final effectiveSport = edit.sportType ?? activity.sportType;

    final hasGps =
        activity.availableChannels.contains(Channel.gps) &&
        !stripped.contains(StrippableChannel.gps);
    final hasDistance =
        edit.distanceOverrideMeters != null ||
        activity.availableChannels.contains(Channel.distance);
    final hasLaps =
        activity.laps.length > 1 && !stripped.contains(StrippableChannel.laps);
    final hasCalories = !edit.clearCalories &&
        !stripped.contains(StrippableChannel.calories) &&
        (edit.caloriesOverride ?? activity.calories) != null;
    final hasTemperature =
        activity.availableChannels.contains(Channel.temperature) &&
        !stripped.contains(StrippableChannel.temperature);

    switch (format) {
      case ExportFormat.fit:
        if (effectiveTitle.isNotEmpty || effectiveDesc.isNotEmpty) {
          warnings.add(
            const ExportWarning(
              code: ExportWarningCode.stravaIgnoresManualUploadTitle,
              message:
                  'Strava ignores activity titles and descriptions in FIT files on manual web upload. Use the Strava Upload Helper below to copy & paste them.',
            ),
          );
        }
        break;

      case ExportFormat.tcx:
        if (effectiveTitle.isNotEmpty || effectiveDesc.isNotEmpty) {
          warnings.add(
            const ExportWarning(
              code: ExportWarningCode.stravaIgnoresManualUploadTitle,
              message:
                  'Strava ignores activity titles and descriptions in TCX files on manual web upload. Use the Strava Upload Helper below to copy & paste them.',
            ),
          );
        }
        if (effectiveSport != SportType.running &&
            effectiveSport != SportType.cycling) {
          warnings.add(
            ExportWarning(
              code: ExportWarningCode.tcxNarrowsSportCategory,
              message:
                  'TCX 2.0 narrows sport categories to Running, Biking, or Other—"${effectiveSport.displayName}" may be imported as Other.',
            ),
          );
        }
        if (hasTemperature) {
          warnings.add(
            const ExportWarning(
              code: ExportWarningCode.tcxDropsTemperature,
              message:
                  'TCX 2.0 does not support Temperature; temperature data will be dropped unless you export as FIT or GPX.',
            ),
          );
        }
        break;

      case ExportFormat.gpx:
        if (!hasGps) {
          warnings.add(
            const ExportWarning(
              code: ExportWarningCode.gpxRequiresGps,
              message:
                  'GPX 1.1 requires GPS coordinates on every trackpoint. Choose FIT or TCX for a mapless Export File, or re-enable GPS Position.',
              isBlocking: true,
            ),
          );
        }
        if (hasDistance) {
          warnings.add(
            ExportWarning(
              code: ExportWarningCode.gpxDropsCumulativeDistance,
              message: edit.distanceOverrideMeters != null
                  ? (edit.hasActivePaceOverride
                        ? 'GPX 1.1 cannot carry cumulative distance. Your Distance Override will be dropped on GPX export, which will also skew your Pace Override on platforms that recalculate distance from GPS. Choose FIT or TCX to preserve both.'
                        : 'GPX 1.1 cannot carry cumulative distance. Your Distance Override will be dropped on GPX export—choose FIT or TCX to preserve it.')
                  : 'GPX 1.1 drops cumulative distance; target platforms recalculate distance from raw GPS points (Strava Tax).',
            ),
          );
        }
        if (hasLaps || hasCalories) {
          warnings.add(
            const ExportWarning(
              code: ExportWarningCode.gpxDropsLapsAndCalories,
              message:
                  'GPX 1.1 does not carry structured Laps or Calories; choose FIT or TCX to preserve them.',
            ),
          );
        }
        break;

      case ExportFormat.kml:
        if (!hasGps) {
          warnings.add(
            const ExportWarning(
              code: ExportWarningCode.kmlRequiresGps,
              message:
                  'KML requires GPS coordinates on every trackpoint. Choose FIT or TCX for a mapless Export File, or re-enable GPS Position.',
              isBlocking: true,
            ),
          );
        }
        warnings.add(
          const ExportWarning(
            code: ExportWarningCode.kmlNotAcceptedByStrava,
            message:
                'Strava\'s manual web uploader does not accept KML files (only FIT, TCX, and GPX). Choose FIT, TCX, or GPX to upload to Strava.',
          ),
        );
        if (hasDistance) {
          warnings.add(
            ExportWarning(
              code: ExportWarningCode.kmlDropsCumulativeDistance,
              message: edit.distanceOverrideMeters != null
                  ? (edit.hasActivePaceOverride
                        ? 'KML cannot carry cumulative distance. Your Distance Override will be dropped on KML export, which will also skew your Pace Override on platforms that recalculate distance from GPS. Choose FIT or TCX to preserve both.'
                        : 'KML cannot carry cumulative distance. Your Distance Override will be dropped on KML export—choose FIT or TCX to preserve it.')
                  : 'KML drops cumulative distance; target platforms recalculate distance from raw GPS points.',
            ),
          );
        }
        if (hasLaps || hasCalories) {
          warnings.add(
            const ExportWarning(
              code: ExportWarningCode.kmlDropsLapsAndCalories,
              message:
                  'KML does not carry structured Laps or Calories; choose FIT or TCX to preserve them.',
            ),
          );
        }
        break;
    }

    return warnings;
  }
}

typedef _SplitPartition = ({
  int index,
  double startMeters,
  double endMeters,
  double distanceMeters,
  bool isPartial,
});

typedef _SegmentPortion = ({
  int splitIndex,
  double sourceDtMs,
  double distanceMeters,
});

typedef _ApportionedTimeline = ({
  List<List<_SegmentPortion>> segmentPortions,
  List<double> splitSourceDurationMs,
});
