import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';
import 'package:url_launcher/url_launcher.dart';

import '../core/core_engine.dart';
import 'platform_io_port.dart';

/// Production [PlatformIoPort] backed by file_picker, path_provider, and share_plus.
class DevicePlatformIoPort implements PlatformIoPort {
  const DevicePlatformIoPort({this.supportDirectoryProvider});

  final Future<Directory> Function()? supportDirectoryProvider;

  static const MethodChannel _incomingMethodChannel = MethodChannel(
    'com.gabiuz.gpx_lab/incoming_files',
  );
  static const EventChannel _incomingEventChannel = EventChannel(
    'com.gabiuz.gpx_lab/incoming_files_events',
  );
  static const MethodChannel _healthMethodChannel = MethodChannel(
    'com.gabiuz.gpx_lab/health',
  );

  static const List<String> _supportedSourceExtensions = [
    'gpx',
    'tcx',
    'fit',
    'kml',
  ];

  // On Android, file_picker resolves FileType.custom extensions through
  // MimeTypeMap.getMimeTypeFromExtension and drops any extension returning null.
  // Android knows `.kml` (application/vnd.google-earth.kml+xml) but not `.gpx`,
  // `.tcx`, or `.fit`, which causes SAF to grey out every GPX/TCX/FIT file.
  // Using FileType.any on Android keeps all supported formats selectable while
  // GpxLabApp validates extensions before parsing.
  static bool get _useUnfilteredPicker =>
      defaultTargetPlatform == TargetPlatform.android;

  @override
  Future<PickedSourceFile?> pickSourceFile() async {
    final file = _useUnfilteredPicker
        ? await FilePicker.pickFile(type: FileType.any)
        : await FilePicker.pickFile(
            type: FileType.custom,
            allowedExtensions: _supportedSourceExtensions,
          );
    if (file == null) return null;
    final bytes = await file.readAsBytes();
    return PickedSourceFile(
      fileName: file.name,
      bytes: bytes,
    );
  }

  @override
  Future<List<PickedSourceFile>> pickMultipleSourceFiles() async {
    final files = _useUnfilteredPicker
        ? await FilePicker.pickFiles(type: FileType.any)
        : await FilePicker.pickFiles(
            type: FileType.custom,
            allowedExtensions: _supportedSourceExtensions,
          );
    if (files.isEmpty) return const [];
    final picked = <PickedSourceFile>[];
    for (final file in files) {
      final bytes = await file.readAsBytes();
      picked.add(
        PickedSourceFile(
          fileName: file.name,
          bytes: bytes,
        ),
      );
    }
    return picked;
  }

  @override
  Future<bool> saveExportFile({
    required String suggestedFileName,
    required Uint8List bytes,
  }) async {
    final savedUri = await FilePicker.saveFile(
      dialogTitle: 'Save Export File',
      fileName: suggestedFileName,
      bytes: bytes,
      mimeType: _mimeTypeForFileName(suggestedFileName),
    );
    return savedUri != null;
  }

  @override
  Future<void> shareExportFile({
    required String fileName,
    required Uint8List bytes,
  }) async {
    final tempDir = await getTemporaryDirectory();
    final tempFile = File('${tempDir.path}${Platform.pathSeparator}$fileName');
    await tempFile.writeAsBytes(bytes, flush: true);
    await SharePlus.instance.share(
      ShareParams(
        files: [
          XFile(tempFile.path, mimeType: _mimeTypeForFileName(fileName)),
        ],
        subject: fileName,
      ),
    );
  }

  @override
  Future<bool> isMapTilesAvailable() async {
    try {
      final result = await InternetAddress.lookup('tile.openstreetmap.org')
          .timeout(const Duration(seconds: 2));
      return result.isNotEmpty && result.first.rawAddress.isNotEmpty;
    } catch (_) {
      return false;
    }
  }

  @override
  Future<void> copyToClipboard(String text) {
    return Clipboard.setData(ClipboardData(text: text));
  }

  @override
  Future<bool> launchExternalUrl(Uri url) {
    return launchUrl(url, mode: LaunchMode.externalApplication);
  }

  @override
  Future<IncomingSourceBatch?> consumeInitialIncomingSources() async {
    try {
      final raw = await _incomingMethodChannel.invokeMethod<dynamic>(
        'getInitialIncomingSources',
      );
      final batch = _decodeIncomingBatch(raw);
      return batch.isEmpty ? null : batch;
    } on MissingPluginException {
      return null;
    } on PlatformException {
      return null;
    }
  }

  @override
  Stream<IncomingSourceBatch> get incomingSourceBatches {
    return _incomingEventChannel
        .receiveBroadcastStream()
        .map(_decodeIncomingBatch)
        .where((batch) => !batch.isEmpty)
        .handleError(
          (_) {},
          test: (error) =>
              error is MissingPluginException || error is PlatformException,
        );
  }

  static IncomingSourceBatch _decodeIncomingBatch(dynamic raw) {
    if (raw is! Map) return const IncomingSourceBatch();
    final files = <PickedSourceFile>[];
    final rawFiles = raw['files'];
    if (rawFiles is List) {
      for (final entry in rawFiles) {
        if (entry is! Map) continue;
        final fileName = entry['fileName'];
        final bytes = entry['bytes'];
        if (fileName is String && bytes is Uint8List) {
          files.add(PickedSourceFile(fileName: fileName, bytes: bytes));
        }
      }
    }
    final errors = <String>[];
    final rawErrors = raw['errors'];
    if (rawErrors is List) {
      for (final err in rawErrors) {
        if (err is String && err.isNotEmpty) {
          errors.add(err);
        }
      }
    }
    return IncomingSourceBatch(files: files, errors: errors);
  }

  Future<Directory> _supportDirectory() {
    final provider = supportDirectoryProvider;
    return provider != null ? provider() : getApplicationSupportDirectory();
  }

  Future<Directory> _recentSessionsRootDir() async {
    final supportDir = await _supportDirectory();
    return Directory(
      '${supportDir.path}${Platform.pathSeparator}recent_sessions',
    );
  }

  Future<String?> _readJsonFileOrNull(File file) async {
    try {
      if (!await file.exists()) return null;
      return await file.readAsString();
    } catch (_) {
      return null;
    }
  }

  Future<void> _writeAtomicJson(
    Directory directory,
    String fileName,
    String json,
  ) async {
    if (!await directory.exists()) {
      await directory.create(recursive: true);
    }
    final tempFile = File(
      '${directory.path}${Platform.pathSeparator}$fileName.tmp',
    );
    final targetFile = File(
      '${directory.path}${Platform.pathSeparator}$fileName',
    );
    await tempFile.writeAsString(json, flush: true);
    await tempFile.rename(targetFile.path);
  }

  static String _safePathSegment(String raw) {
    final sanitized = raw.replaceAll(RegExp(r'[^A-Za-z0-9._-]+'), '_');
    if (sanitized.isEmpty || sanitized == '.' || sanitized == '..') {
      return 'item';
    }
    return sanitized;
  }

  @override
  Future<String?> readRecentSessionsIndex() async {
    try {
      final root = await _recentSessionsRootDir();
      return await _readJsonFileOrNull(
        File('${root.path}${Platform.pathSeparator}index.json'),
      );
    } catch (_) {
      return null;
    }
  }

  @override
  Future<void> writeRecentSessionsIndex(String json) async {
    final root = await _recentSessionsRootDir();
    await _writeAtomicJson(root, 'index.json', json);
  }

  @override
  Future<String?> readAppPreferences() async {
    try {
      final supportDir = await _supportDirectory();
      return await _readJsonFileOrNull(
        File('${supportDir.path}${Platform.pathSeparator}app_preferences.json'),
      );
    } catch (_) {
      return null;
    }
  }

  @override
  Future<void> writeAppPreferences(String json) async {
    final supportDir = await _supportDirectory();
    await _writeAtomicJson(supportDir, 'app_preferences.json', json);
  }

  @override
  Future<void> writeRecentSessionSourceFile({
    required String sessionId,
    required String storedFileName,
    required Uint8List bytes,
  }) async {
    final root = await _recentSessionsRootDir();
    final sessionDir = Directory(
      '${root.path}${Platform.pathSeparator}${_safePathSegment(sessionId)}',
    );
    if (!await sessionDir.exists()) {
      await sessionDir.create(recursive: true);
    }
    final target = File(
      '${sessionDir.path}${Platform.pathSeparator}${_safePathSegment(storedFileName)}',
    );
    await target.writeAsBytes(bytes, flush: true);
  }

  @override
  Future<Uint8List?> readRecentSessionSourceFile({
    required String sessionId,
    required String storedFileName,
  }) async {
    try {
      final root = await _recentSessionsRootDir();
      final target = File(
        '${root.path}${Platform.pathSeparator}'
        '${_safePathSegment(sessionId)}${Platform.pathSeparator}'
        '${_safePathSegment(storedFileName)}',
      );
      if (!await target.exists()) return null;
      return await target.readAsBytes();
    } catch (_) {
      return null;
    }
  }

  @override
  Future<void> deleteRecentSessionFiles(String sessionId) async {
    try {
      final root = await _recentSessionsRootDir();
      final sessionDir = Directory(
        '${root.path}${Platform.pathSeparator}${_safePathSegment(sessionId)}',
      );
      if (await sessionDir.exists()) {
        await sessionDir.delete(recursive: true);
      }
    } catch (_) {
      // Ignore cleanup errors for missing/locked files.
    }
  }

  @override
  Future<void> clearAllRecentSessionFiles() async {
    try {
      final root = await _recentSessionsRootDir();
      if (await root.exists()) {
        await root.delete(recursive: true);
      }
    } catch (_) {
      // Ignore cleanup errors.
    }
  }

  @override
  Future<HealthPlatformAvailability> checkHealthAvailability() async {
    try {
      final raw = await _healthMethodChannel.invokeMethod<String>(
        'checkAvailability',
      );
      switch (raw) {
        case 'available':
          return HealthPlatformAvailability.available;
        case 'updateRequired':
          return HealthPlatformAvailability.updateRequired;
        default:
          return HealthPlatformAvailability.unavailable;
      }
    } on MissingPluginException {
      return HealthPlatformAvailability.unavailable;
    } on PlatformException {
      return HealthPlatformAvailability.unavailable;
    }
  }

  @override
  Future<HealthPermissionStatus> requestHealthPermissions() =>
      _invokePermissionRequest('requestPermissions');

  @override
  Future<HealthPermissionStatus> requestHealthBiometricsPermissions() =>
      _invokePermissionRequest('requestBiometricsPermissions');

  Future<HealthPermissionStatus> _invokePermissionRequest(String method) async {
    try {
      final raw = await _healthMethodChannel.invokeMethod<String>(method);
      switch (raw) {
        case 'granted':
          return HealthPermissionStatus.granted;
        case 'denied':
          return HealthPermissionStatus.denied;
        default:
          return HealthPermissionStatus.unavailable;
      }
    } on MissingPluginException {
      return HealthPermissionStatus.unavailable;
    } on PlatformException {
      return HealthPermissionStatus.denied;
    }
  }

  @override
  Future<List<HealthWorkoutSummary>> listRecentHealthWorkouts({
    Duration lookback = const Duration(days: 30),
  }) async {
    final rawList = await _healthMethodChannel.invokeMethod<List<dynamic>>(
      'listRecentWorkouts',
      <String, Object?>{'lookbackDays': lookback.inDays},
    );
    if (rawList == null) return const [];

    final workouts = <HealthWorkoutSummary>[];
    for (final item in rawList) {
      if (item is! Map) continue;
      final id = item['id'];
      final startMs = item['startTimeMs'];
      final endMs = item['endTimeMs'];
      if (id is! String || startMs is! int || endMs is! int) continue;

      final channels = <Channel>{};
      final rawChannels = item['availableChannels'];
      if (rawChannels is List) {
        for (final ch in rawChannels) {
          if (ch is String) {
            for (final value in Channel.values) {
              if (value.name == ch) {
                channels.add(value);
                break;
              }
            }
          }
        }
      }

      final rawDistance = item['distanceMeters'];
      final rawCalories = item['calories'];
      workouts.add(
        HealthWorkoutSummary(
          id: id,
          title: item['title'] is String ? item['title'] as String : null,
          sportType: HealthSportMapper.fromRaw(item['sportType']?.toString()),
          startTime: DateTime.fromMillisecondsSinceEpoch(startMs, isUtc: true),
          endTime: DateTime.fromMillisecondsSinceEpoch(endMs, isUtc: true),
          distanceMeters: rawDistance is num ? rawDistance.toDouble() : null,
          calories: rawCalories is num ? rawCalories.round() : null,
          sourceAppName: item['sourceAppName'] is String
              ? item['sourceAppName'] as String
              : null,
          availableChannels: Set.unmodifiable(channels),
        ),
      );
    }

    workouts.sort((a, b) => b.startTime.compareTo(a.startTime));
    return workouts;
  }

  @override
  Future<HealthWorkoutPayload> readHealthWorkoutPayload(
    HealthWorkoutSummary workout,
  ) async {
    final raw = await _healthMethodChannel.invokeMethod<Map<dynamic, dynamic>>(
      'readWorkoutPayload',
      <String, Object?>{
        'id': workout.id,
        'startTimeMs': workout.startTime.toUtc().millisecondsSinceEpoch,
        'endTimeMs': workout.endTime.toUtc().millisecondsSinceEpoch,
      },
    );
    if (raw == null) {
      return HealthWorkoutPayload(summary: workout);
    }

    final routePoints = <HealthRoutePoint>[];
    final rawRoute = raw['routePoints'];
    if (rawRoute is List) {
      for (final pt in rawRoute) {
        if (pt is! Map) continue;
        final ts = pt['timestampMs'];
        final lat = pt['latitude'];
        final lon = pt['longitude'];
        if (ts is! int || lat is! num || lon is! num) continue;
        final ele = pt['elevationMeters'];
        routePoints.add(
          HealthRoutePoint(
            timestamp: DateTime.fromMillisecondsSinceEpoch(ts, isUtc: true),
            latitude: lat.toDouble(),
            longitude: lon.toDouble(),
            elevationMeters: ele is num ? ele.toDouble() : null,
          ),
        );
      }
    }

    final hrSamples = _parseHeartRateSamples(raw['heartRateSamples']);
    final cadenceSamples = _parseCadenceSamples(raw['cadenceSamples']);
    final stepIntervals = _parseStepIntervals(raw['stepIntervals']);

    final distanceSamples = <HealthDistanceSample>[];
    final rawDistances = raw['distanceSamples'];
    if (rawDistances is List) {
      for (final s in rawDistances) {
        if (s is! Map) continue;
        final sStart = s['startTimeMs'];
        final sEnd = s['endTimeMs'];
        final dist = s['distanceMeters'];
        if (sStart is! int || sEnd is! int || dist is! num) continue;
        distanceSamples.add(
          HealthDistanceSample(
            startTime: DateTime.fromMillisecondsSinceEpoch(sStart, isUtc: true),
            endTime: DateTime.fromMillisecondsSinceEpoch(sEnd, isUtc: true),
            distanceMeters: dist.toDouble(),
          ),
        );
      }
    }

    final totalDist = raw['totalDistanceMeters'];
    final totalCal = raw['totalCalories'];

    return HealthWorkoutPayload(
      summary: workout,
      routePoints: routePoints,
      heartRateSamples: hrSamples,
      cadenceSamples: cadenceSamples,
      stepIntervals: stepIntervals,
      distanceSamples: distanceSamples,
      totalDistanceMeters:
          totalDist is num ? totalDist.toDouble() : workout.distanceMeters,
      totalCalories: totalCal is num ? totalCal.round() : workout.calories,
    );
  }

  @override
  Future<HealthBiometricsPayload> readHealthBiometrics({
    required DateTime startTime,
    required DateTime endTime,
    Duration edgeTolerance = const Duration(seconds: 30),
  }) async {
    final queryStart = startTime.toUtc().subtract(edgeTolerance);
    final queryEnd = endTime.toUtc().add(edgeTolerance);
    final raw = await _healthMethodChannel.invokeMethod<Map<dynamic, dynamic>>(
      'readBiometrics',
      <String, Object?>{
        'startTimeMs': queryStart.millisecondsSinceEpoch,
        'endTimeMs': queryEnd.millisecondsSinceEpoch,
      },
    );
    if (raw == null) {
      return HealthBiometricsPayload(
        startTime: startTime.toUtc(),
        endTime: endTime.toUtc(),
      );
    }

    final hrSamples = _parseHeartRateSamples(raw['heartRateSamples']);
    final cadenceSamples = _parseCadenceSamples(raw['cadenceSamples']);
    final stepIntervals = _parseStepIntervals(raw['stepIntervals']);

    final totalCal = raw['totalCalories'];
    return HealthBiometricsPayload(
      startTime: startTime.toUtc(),
      endTime: endTime.toUtc(),
      heartRateSamples: hrSamples,
      cadenceSamples: cadenceSamples,
      stepIntervals: stepIntervals,
      totalCalories: totalCal is num ? totalCal.round() : null,
    );
  }

  static List<HealthHeartRateSample> _parseHeartRateSamples(dynamic rawHr) {
    final hrSamples = <HealthHeartRateSample>[];
    if (rawHr is List) {
      for (final s in rawHr) {
        if (s is! Map) continue;
        final ts = s['timestampMs'];
        final bpm = s['bpm'];
        if (ts is! int || bpm is! num) continue;
        hrSamples.add(
          HealthHeartRateSample(
            timestamp: DateTime.fromMillisecondsSinceEpoch(ts, isUtc: true),
            bpm: bpm.round(),
          ),
        );
      }
    }
    return hrSamples;
  }

  static List<HealthCadenceSample> _parseCadenceSamples(dynamic rawCadence) {
    final cadenceSamples = <HealthCadenceSample>[];
    if (rawCadence is List) {
      for (final s in rawCadence) {
        if (s is! Map) continue;
        final ts = s['timestampMs'];
        final rpm = s['rpm'];
        if (ts is! int || rpm is! num) continue;
        cadenceSamples.add(
          HealthCadenceSample(
            timestamp: DateTime.fromMillisecondsSinceEpoch(ts, isUtc: true),
            rpm: rpm.round(),
          ),
        );
      }
    }
    return cadenceSamples;
  }

  static List<HealthStepIntervalSample> _parseStepIntervals(dynamic rawSteps) {
    final stepIntervals = <HealthStepIntervalSample>[];
    if (rawSteps is List) {
      for (final s in rawSteps) {
        if (s is! Map) continue;
        final sStart = s['startTimeMs'];
        final sEnd = s['endTimeMs'];
        final steps = s['steps'];
        if (sStart is! int || sEnd is! int || steps is! num) continue;
        stepIntervals.add(
          HealthStepIntervalSample(
            startTime: DateTime.fromMillisecondsSinceEpoch(sStart, isUtc: true),
            endTime: DateTime.fromMillisecondsSinceEpoch(sEnd, isUtc: true),
            steps: steps.round(),
          ),
        );
      }
    }
    return stepIntervals;
  }

  static String _mimeTypeForFileName(String fileName) {
    final lower = fileName.toLowerCase();
    if (lower.endsWith('.fit')) {
      return 'application/octet-stream';
    }
    if (lower.endsWith('.tcx')) {
      return 'application/vnd.garmin.tcx+xml';
    }
    if (lower.endsWith('.kml')) {
      return 'application/vnd.google-earth.kml+xml';
    }
    return 'application/gpx+xml';
  }
}
