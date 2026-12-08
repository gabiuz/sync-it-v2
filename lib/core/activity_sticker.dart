import 'dart:math' as math;

import 'app_preferences.dart';
import 'models.dart';
import 'summary_calculator.dart';

/// Supported Activity Sticker layout templates in catalog order.
enum ActivityStickerTemplate {
  verticalStackRoute,
  paceSplitBars,
  horizontalThreeStatStrip,
  telemetrySixGrid,
  routeThreeStatBar,
  sixStatOverRoute,
  bigHeroMetric,
  splitRouteStats,
  minimalCornerBar,
  cleanSixStatStack,
}

/// Aspect-ratio-preserved GPS route point normalized to `0.0..1.0` canvas space.
class StickerNormalizedPoint {
  const StickerNormalizedPoint(this.x, this.y);

  final double x;
  final double y;

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    return other is StickerNormalizedPoint && other.x == x && other.y == y;
  }

  @override
  int get hashCode => Object.hash(x, y);
}

/// Display bar data for a single Pace Split row in an Activity Sticker.
class StickerSplitBar {
  const StickerSplitBar({
    required this.splitNumber,
    required this.paceSecondsPerUnit,
    required this.barFraction,
    required this.isFastest,
  });

  final int splitNumber;
  final double paceSecondsPerUnit;
  final double barFraction;
  final bool isFastest;

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    return other is StickerSplitBar &&
        other.splitNumber == splitNumber &&
        other.paceSecondsPerUnit == paceSecondsPerUnit &&
        other.barFraction == barFraction &&
        other.isFastest == isFastest;
  }

  @override
  int get hashCode =>
      Object.hash(splitNumber, paceSecondsPerUnit, barFraction, isFastest);
}

/// Eligibility status and disabled reason for a single [ActivityStickerTemplate].
class StickerTemplateStatus {
  const StickerTemplateStatus({
    required this.template,
    required this.isEligible,
    this.disabledReason,
  });

  final ActivityStickerTemplate template;
  final bool isEligible;
  final String? disabledReason;

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    return other is StickerTemplateStatus &&
        other.template == template &&
        other.isEligible == isEligible &&
        other.disabledReason == disabledReason;
  }

  @override
  int get hashCode => Object.hash(template, isEligible, disabledReason);
}

/// Immutable pure-Dart view model for rendering all Activity Sticker templates.
class ActivityStickerData {
  const ActivityStickerData({
    required this.title,
    required this.sportType,
    required this.unitSystem,
    required this.startTime,
    required this.distanceMeters,
    required this.duration,
    required this.avgPaceSecondsPerKm,
    required this.avgSpeedMetersPerSecond,
    required this.usesSpeedMetric,
    required this.elevationGainMeters,
    required this.calories,
    required this.effectiveAvgHeartRateBpm,
    required this.hasRealHeartRate,
    required this.normalizedRoute,
    required this.routeAspectRatio,
    required this.splitBars,
    required this.templateStatuses,
  });

  static const int minManualHeartRateBpm = 30;
  static const int maxManualHeartRateBpm = 250;
  static const double minRouteAspectRatio = 0.35;
  static const double maxRouteAspectRatio = 2.8;
  static const double minBarFraction = 0.22;
  static const int twoColumnSplitThreshold = 12;

  final String title;
  final SportType sportType;
  final UnitSystem unitSystem;
  final DateTime startTime;
  final double distanceMeters;
  final Duration duration;
  final double? avgPaceSecondsPerKm;
  final double? avgSpeedMetersPerSecond;
  final bool usesSpeedMetric;
  final double? elevationGainMeters;
  final int? calories;
  final int? effectiveAvgHeartRateBpm;
  final bool hasRealHeartRate;
  final List<StickerNormalizedPoint> normalizedRoute;
  final double routeAspectRatio;
  final List<StickerSplitBar> splitBars;
  final Map<ActivityStickerTemplate, StickerTemplateStatus> templateStatuses;

  /// Whether the Pace Split Bars sticker switches to a two-column layout.
  bool get useTwoColumnSplits => splitBars.length > twoColumnSplitThreshold;

  /// First eligible template in catalog order.
  ActivityStickerTemplate get defaultSelectedTemplate {
    for (final template in ActivityStickerTemplate.values) {
      if (templateStatuses[template]?.isEligible ?? false) {
        return template;
      }
    }
    return ActivityStickerTemplate.verticalStackRoute;
  }

  /// Parses an optional sticker-only heart rate string, returning `null` for
  /// empty, non-integer, or out-of-range (`30..250` bpm) inputs.
  static int? parseManualHeartRateBpm(String raw) {
    final trimmed = raw.trim();
    if (trimmed.isEmpty) return null;
    final parsed = int.tryParse(trimmed);
    if (parsed == null ||
        parsed < minManualHeartRateBpm ||
        parsed > maxManualHeartRateBpm) {
      return null;
    }
    return parsed;
  }
}

/// Builds [ActivityStickerData] from an edited [Activity], its
/// [ActivitySummary], downsampled [ActivityDisplayGeometry], [UnitSystem], and
/// optional sticker-only [manualAvgHeartRateBpm] without mutating canonical
/// [Activity] or [Trackpoint] data.
class ActivityStickerBuilder {
  const ActivityStickerBuilder._();

  static const double _geoSpanEpsilon = 1e-9;
  static const double _minPartialSplitFactor = 0.1;

  static ActivityStickerData build({
    required Activity activity,
    required ActivitySummary summary,
    required ActivityDisplayGeometry geometry,
    required UnitSystem unitSystem,
    int? manualAvgHeartRateBpm,
  }) {
    final distanceMeters =
        summary.gpsDistanceMeters.isFinite && summary.gpsDistanceMeters > 0
            ? summary.gpsDistanceMeters
            : 0.0;
    final duration =
        summary.duration > Duration.zero ? summary.duration : Duration.zero;
    final durationSeconds = duration.inMilliseconds / 1000.0;

    final avgSpeedMetersPerSecond = (distanceMeters > 0 && durationSeconds > 0)
        ? distanceMeters / durationSeconds
        : null;

    final double? avgPaceSecondsPerKm;
    if (summary.avgPaceSecondsPerKm != null &&
        summary.avgPaceSecondsPerKm!.isFinite &&
        summary.avgPaceSecondsPerKm! > 0) {
      avgPaceSecondsPerKm = summary.avgPaceSecondsPerKm;
    } else if (distanceMeters > 0 && durationSeconds > 0) {
      avgPaceSecondsPerKm = durationSeconds / (distanceMeters / 1000.0);
    } else {
      avgPaceSecondsPerKm = null;
    }

    final realHr = summary.avgHeartRateBpm;
    final hasRealHeartRate = realHr != null && realHr > 0;
    final validatedManualHr = (manualAvgHeartRateBpm != null &&
            manualAvgHeartRateBpm >= ActivityStickerData.minManualHeartRateBpm &&
            manualAvgHeartRateBpm <= ActivityStickerData.maxManualHeartRateBpm)
        ? manualAvgHeartRateBpm
        : null;

    final elevationGainMeters =
        activity.availableChannels.contains(Channel.elevation)
            ? summary.elevationGainMeters
            : null;

    final normalized = _normalizeRoute(geometry.routePoints);
    final splitBars = _buildSplitBars(activity, unitSystem);
    final templateStatuses = _buildTemplateStatuses(
      hasRoute: normalized.points.isNotEmpty,
      hasDistanceSplits: distanceMeters > 0 && splitBars.isNotEmpty,
    );

    return ActivityStickerData(
      title: activity.title,
      sportType: activity.sportType,
      unitSystem: unitSystem,
      startTime: summary.startTime,
      distanceMeters: distanceMeters,
      duration: duration,
      avgPaceSecondsPerKm: avgPaceSecondsPerKm,
      avgSpeedMetersPerSecond: avgSpeedMetersPerSecond,
      usesSpeedMetric: activity.sportType == SportType.cycling,
      elevationGainMeters: elevationGainMeters,
      calories: summary.calories ?? activity.calories,
      effectiveAvgHeartRateBpm:
          hasRealHeartRate ? realHr : validatedManualHr,
      hasRealHeartRate: hasRealHeartRate,
      normalizedRoute: normalized.points,
      routeAspectRatio: normalized.aspectRatio,
      splitBars: splitBars,
      templateStatuses: templateStatuses,
    );
  }

  static ({List<StickerNormalizedPoint> points, double aspectRatio})
      _normalizeRoute(List<GeoPoint> routePoints) {
    final valid = [
      for (final pt in routePoints)
        if (pt.latitude.isFinite && pt.longitude.isFinite) pt,
    ];
    if (valid.length < 2) {
      return (points: const <StickerNormalizedPoint>[], aspectRatio: 1.0);
    }

    var minLat = valid.first.latitude;
    var maxLat = valid.first.latitude;
    var minLon = valid.first.longitude;
    var maxLon = valid.first.longitude;
    var sumLat = 0.0;

    for (final pt in valid) {
      if (pt.latitude < minLat) minLat = pt.latitude;
      if (pt.latitude > maxLat) maxLat = pt.latitude;
      if (pt.longitude < minLon) minLon = pt.longitude;
      if (pt.longitude > maxLon) maxLon = pt.longitude;
      sumLat += pt.latitude;
    }

    final meanLatRad = (sumLat / valid.length) * (math.pi / 180.0);
    final cosLat = math.cos(meanLatRad).abs().clamp(0.1, 1.0);
    final spanX = (maxLon - minLon) * cosLat;
    final spanY = maxLat - minLat;

    if (spanX <= _geoSpanEpsilon && spanY <= _geoSpanEpsilon) {
      return (points: const <StickerNormalizedPoint>[], aspectRatio: 1.0);
    }

    final scale = math.max(spanX, spanY);
    final double aspectRatio;
    if (spanX <= _geoSpanEpsilon) {
      aspectRatio = ActivityStickerData.minRouteAspectRatio;
    } else if (spanY <= _geoSpanEpsilon) {
      aspectRatio = ActivityStickerData.maxRouteAspectRatio;
    } else {
      aspectRatio = (spanX / spanY)
          .clamp(
            ActivityStickerData.minRouteAspectRatio,
            ActivityStickerData.maxRouteAspectRatio,
          )
          .toDouble();
    }

    final points = List<StickerNormalizedPoint>.unmodifiable([
      for (final pt in valid)
        StickerNormalizedPoint(
          spanX > _geoSpanEpsilon
              ? (0.5 + (((pt.longitude - minLon) * cosLat) - spanX / 2.0) / scale)
                  .clamp(0.0, 1.0)
                  .toDouble()
              : 0.5,
          spanY > _geoSpanEpsilon
              ? (0.5 + ((maxLat - pt.latitude) - spanY / 2.0) / scale)
                  .clamp(0.0, 1.0)
                  .toDouble()
              : 0.5,
        ),
    ]);

    return (points: points, aspectRatio: aspectRatio);
  }

  static List<StickerSplitBar> _buildSplitBars(
    Activity activity,
    UnitSystem unitSystem,
  ) {
    final splitLengthMeters = unitSystem == UnitSystem.imperial
        ? PaceOverride.imperialSplitLengthMeters
        : PaceOverride.metricSplitLengthMeters;

    final rawSplits = SummaryCalculator.computePaceSplits(
      activity,
      splitLengthMeters: splitLengthMeters,
    );

    final validSplits = [
      for (final split in rawSplits)
        if (split.effectivePaceSecondsPerKm != null &&
            split.effectivePaceSecondsPerKm!.isFinite &&
            split.effectivePaceSecondsPerKm! > 0)
          split,
    ];
    if (validSplits.isEmpty) {
      return const [];
    }

    final minPartialMeters = _minPartialSplitFactor * splitLengthMeters;
    final lastSplit = validSplits.last;
    if (validSplits.length > 1 &&
        lastSplit.isPartial &&
        lastSplit.distanceMeters < minPartialMeters) {
      validSplits.removeLast();
    }

    final unitFactor = unitSystem == UnitSystem.imperial
        ? PaceOverride.imperialSplitLengthMeters /
            PaceOverride.metricSplitLengthMeters
        : 1.0;

    final unitPaces = [
      for (final split in validSplits)
        split.effectivePaceSecondsPerKm! * unitFactor,
    ];
    final speeds = [
      for (final pace in unitPaces) 1.0 / pace,
    ];

    var minSpeed = speeds.first;
    var maxSpeed = speeds.first;
    for (final speed in speeds) {
      if (speed < minSpeed) minSpeed = speed;
      if (speed > maxSpeed) maxSpeed = speed;
    }
    final speedRange = maxSpeed - minSpeed;

    return List<StickerSplitBar>.unmodifiable([
      for (var i = 0; i < validSplits.length; i++)
        () {
          final speed = speeds[i];
          final barFraction = speedRange <= 0
              ? 1.0
              : (ActivityStickerData.minBarFraction +
                      (1.0 - ActivityStickerData.minBarFraction) *
                          ((speed - minSpeed) / speedRange))
                  .clamp(ActivityStickerData.minBarFraction, 1.0)
                  .toDouble();
          return StickerSplitBar(
            splitNumber: validSplits[i].index,
            paceSecondsPerUnit: unitPaces[i],
            barFraction: barFraction,
            isFastest: speed == maxSpeed,
          );
        }(),
    ]);
  }

  static Map<ActivityStickerTemplate, StickerTemplateStatus>
      _buildTemplateStatuses({
    required bool hasRoute,
    required bool hasDistanceSplits,
  }) {
    const routeOnlyTemplates = {
      ActivityStickerTemplate.routeThreeStatBar,
      ActivityStickerTemplate.sixStatOverRoute,
      ActivityStickerTemplate.splitRouteStats,
    };

    final statuses = <ActivityStickerTemplate, StickerTemplateStatus>{};
    for (final template in ActivityStickerTemplate.values) {
      if (routeOnlyTemplates.contains(template) && !hasRoute) {
        statuses[template] = StickerTemplateStatus(
          template: template,
          isEligible: false,
          disabledReason: 'Requires GPS',
        );
      } else if (template == ActivityStickerTemplate.paceSplitBars &&
          !hasDistanceSplits) {
        statuses[template] = StickerTemplateStatus(
          template: template,
          isEligible: false,
          disabledReason: 'Requires distance',
        );
      } else {
        statuses[template] = StickerTemplateStatus(
          template: template,
          isEligible: true,
        );
      }
    }
    return Map<ActivityStickerTemplate, StickerTemplateStatus>.unmodifiable(
      statuses,
    );
  }
}
