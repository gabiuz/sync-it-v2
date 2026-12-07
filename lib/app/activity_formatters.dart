import '../core/app_preferences.dart';
import '../core/summary_calculator.dart';

export '../core/app_preferences.dart' show UnitSystem;

const double _metersPerMile = 1609.344;
const double _feetPerMeter = 3.28084;

/// Shared display formatters for Activity metrics in the UI layer.
String formatDuration(Duration d) {
  final hours = d.inHours;
  final minutes = d.inMinutes.remainder(60).toString().padLeft(2, '0');
  final seconds = d.inSeconds.remainder(60).toString().padLeft(2, '0');
  return hours > 0 ? '$hours:$minutes:$seconds' : '$minutes:$seconds';
}

/// Formats distance in meters as `X.XX km` or `X.XX mi`.
String formatDistance(
  double meters, {
  UnitSystem units = UnitSystem.metric,
}) {
  if (units == UnitSystem.imperial) {
    return '${(meters / _metersPerMile).toStringAsFixed(2)} mi';
  }
  return '${(meters / 1000.0).toStringAsFixed(2)} km';
}

/// Formats distance in meters with 3 decimal places (`X.XXX km` or `X.XXX mi`)
/// so fractional Strava Tax differences remain visible.
String formatPreciseDistance(
  double meters, {
  UnitSystem units = UnitSystem.metric,
}) {
  if (units == UnitSystem.imperial) {
    return '${(meters / _metersPerMile).toStringAsFixed(3)} mi';
  }
  return '${(meters / 1000.0).toStringAsFixed(3)} km';
}

/// Returns the unit suffix (`km` or `mi`) for [units].
String distanceUnitLabel(UnitSystem units) =>
    units == UnitSystem.imperial ? 'mi' : 'km';

/// Converts [meters] into a numeric string in [units] for form inputs.
String formatDistanceInput(
  double meters, {
  UnitSystem units = UnitSystem.metric,
}) {
  final value =
      units == UnitSystem.imperial ? meters / _metersPerMile : meters / 1000.0;
  return value.toStringAsFixed(2);
}

/// Parses a user-entered distance in [units] into meters, or `null` if empty
/// or not a positive finite number.
double? parseDistanceOverrideMeters(
  String raw, {
  required UnitSystem units,
}) {
  final trimmed = raw.trim();
  if (trimmed.isEmpty) return null;
  final parsed = double.tryParse(trimmed);
  if (parsed == null || !parsed.isFinite || parsed <= 0) return null;
  final meters =
      units == UnitSystem.imperial ? parsed * _metersPerMile : parsed * 1000.0;
  if (!meters.isFinite || meters > SummaryCalculator.maxDistanceOverrideMeters) {
    return null;
  }
  return meters;
}

/// Formats elevation in meters as `X m` or `X ft`.
String formatElevation(
  double meters, {
  UnitSystem units = UnitSystem.metric,
}) {
  if (units == UnitSystem.imperial) {
    return '${(meters * _feetPerMeter).round()} ft';
  }
  return '${meters.toStringAsFixed(0)} m';
}

/// Returns the elevation unit suffix (`m` or `ft`) for [units].
String elevationUnitLabel(UnitSystem units) =>
    units == UnitSystem.imperial ? 'ft' : 'm';

/// Converts elevation in [meters] into a numeric string in [units] for form
/// inputs.
String formatElevationInput(
  double meters, {
  UnitSystem units = UnitSystem.metric,
}) {
  final value = units == UnitSystem.imperial ? meters * _feetPerMeter : meters;
  final fixed = value.toStringAsFixed(1);
  if (fixed == '-0.0' || fixed == '0.0') return '0';
  return fixed.endsWith('.0') ? fixed.substring(0, fixed.length - 2) : fixed;
}

/// Parses a user-entered target elevation gain in [units] into meters, or
/// `null` if empty, non-finite, or negative (`>= 0` is valid).
double? parseElevationGainMeters(
  String raw, {
  required UnitSystem units,
}) {
  final trimmed = raw.trim();
  if (trimmed.isEmpty) return null;
  final parsed = double.tryParse(trimmed);
  if (parsed == null || !parsed.isFinite || parsed < 0) return null;
  final meters = units == UnitSystem.imperial ? parsed / _feetPerMeter : parsed;
  return meters == 0 ? 0.0 : meters;
}

/// Parses a user-entered baseline altitude offset in [units] into meters, or
/// `null` if empty or non-finite.
double? parseElevationOffsetMeters(
  String raw, {
  required UnitSystem units,
}) {
  final trimmed = raw.trim();
  if (trimmed.isEmpty) return null;
  final parsed = double.tryParse(trimmed);
  if (parsed == null || !parsed.isFinite) return null;
  final meters = units == UnitSystem.imperial ? parsed / _feetPerMeter : parsed;
  return meters == 0 ? 0.0 : meters;
}

/// Returns the pace unit suffix (`/km` or `/mi`) for [units].
String paceUnitLabel(UnitSystem units) =>
    units == UnitSystem.imperial ? '/mi' : '/km';

/// Returns the canonical Pace Split length in meters (`1000.0` or `1609.344`)
/// for [units].
double unitSplitLengthMeters(UnitSystem units) =>
    units == UnitSystem.imperial ? _metersPerMile : 1000.0;

/// Converts [secondsPerKm] into whole minutes and seconds (`0..59`) in [units].
({int minutes, int seconds}) splitPaceMinutesSeconds(
  double secondsPerKm, {
  required UnitSystem units,
}) {
  if (!secondsPerKm.isFinite || secondsPerKm <= 0) {
    return (minutes: 0, seconds: 0);
  }
  final scaled = units == UnitSystem.imperial
      ? secondsPerKm * (_metersPerMile / 1000.0)
      : secondsPerKm;
  final totalSeconds = scaled.round();
  return (minutes: totalSeconds ~/ 60, seconds: totalSeconds % 60);
}

/// Parses user-entered pace [minutesRaw] and [secondsRaw] in [units] into
/// canonical seconds per kilometer, clamping seconds to `0..59` and returning
/// `null` when both fields are empty, non-numeric, negative, or `0:00`.
double? parsePaceMinutesSeconds({
  required String minutesRaw,
  required String secondsRaw,
  required UnitSystem units,
}) {
  final minutesTrimmed = minutesRaw.trim();
  final secondsTrimmed = secondsRaw.trim();
  if (minutesTrimmed.isEmpty && secondsTrimmed.isEmpty) return null;

  final minutes = minutesTrimmed.isEmpty ? 0 : int.tryParse(minutesTrimmed);
  final seconds = secondsTrimmed.isEmpty ? 0 : int.tryParse(secondsTrimmed);
  if (minutes == null || seconds == null || minutes < 0 || seconds < 0) {
    return null;
  }

  final clampedSeconds = seconds.clamp(0, 59);
  final totalSeconds = minutes * 60 + clampedSeconds;
  if (totalSeconds <= 0) return null;

  return units == UnitSystem.imperial
      ? totalSeconds / (_metersPerMile / 1000.0)
      : totalSeconds.toDouble();
}

/// Formats pace in seconds per kilometer as `M:SS /km` or `M:SS /mi`.
String formatPace(
  double secondsPerKm, {
  UnitSystem units = UnitSystem.metric,
}) {
  final scaled = units == UnitSystem.imperial
      ? secondsPerKm * (_metersPerMile / 1000.0)
      : secondsPerKm;
  final totalSeconds = scaled.round();
  final mins = totalSeconds ~/ 60;
  final secs = (totalSeconds % 60).toString().padLeft(2, '0');
  return '$mins:$secs ${paceUnitLabel(units)}';
}

/// Builds a clean, filesystem-safe default Export File name from [startTime]
/// and [title], e.g. `2026-11-19_evening_jog.fit`.
String buildSmartExportFileName({
  required DateTime startTime,
  required String title,
  required String extension,
}) {
  final utc = startTime.toUtc();
  final yyyy = utc.year.toString().padLeft(4, '0');
  final mm = utc.month.toString().padLeft(2, '0');
  final dd = utc.day.toString().padLeft(2, '0');
  final slug = title
      .toLowerCase()
      .replaceAll(RegExp(r'[^a-z0-9]+'), '_')
      .replaceAll(RegExp(r'^_+|_+$'), '');
  final base = slug.isEmpty ? 'activity' : slug;
  return '$yyyy-$mm-${dd}_$base.$extension';
}

/// Sanitizes a user-edited Export File name and ensures it ends with
/// `.[extension]`, falling back to [fallback] if the stem is empty.
String sanitizeExportFileName(
  String raw, {
  required String extension,
  required String fallback,
}) {
  final trimmed = raw.trim();
  if (trimmed.isEmpty) return fallback;

  final withoutExt = trimmed.replaceFirst(
    RegExp(r'\.(fit|gpx|tcx|kml)$', caseSensitive: false),
    '',
  );
  final safeStem = withoutExt
      .replaceAll(RegExp(r'[<>:"/\\|?*\x00-\x1F]+'), '_')
      .replaceAll(RegExp(r'^_+|_+$'), '')
      .trim();
  if (safeStem.isEmpty) return fallback;
  return '$safeStem.$extension';
}
