import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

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
  const DevicePlatformIoPort({
    this.supportDirectoryProvider,
    this.temporaryDirectoryProvider,
    this.healthChannelTimeout = const Duration(seconds: 30),
    this.healthAvailabilityTimeout = const Duration(seconds: 10),
    this.healthPermissionTimeout = const Duration(seconds: 60),
    this.incomingInitialTimeout = const Duration(seconds: 15),
    this.imageChannelTimeout = const Duration(seconds: 15),
    @visibleForTesting this.shareHandler,
  });

  static const int maxSourceFileBytes = 50 * 1024 * 1024; // 50 MB
  static const int maxBatchSourceBytes = 100 * 1024 * 1024; // 100 MB
  static const int maxMultiPickFiles = 20;

  static final Map<String, Future<void>> _atomicWriteLocks =
      <String, Future<void>>{};
  static int _nextTempFileId = 0;

  final Future<Directory> Function()? supportDirectoryProvider;
  final Future<Directory> Function()? temporaryDirectoryProvider;
  final Duration healthChannelTimeout;
  final Duration healthAvailabilityTimeout;
  final Duration healthPermissionTimeout;
  final Duration incomingInitialTimeout;
  final Duration imageChannelTimeout;
  @visibleForTesting
  final Future<void> Function(ShareParams params)? shareHandler;

  static const MethodChannel _incomingMethodChannel = MethodChannel(
    'com.gabiuz.gpx_lab/incoming_files',
  );
  static const EventChannel _incomingEventChannel = EventChannel(
    'com.gabiuz.gpx_lab/incoming_files_events',
  );
  static const MethodChannel _healthMethodChannel = MethodChannel(
    'com.gabiuz.gpx_lab/health',
  );
  static const MethodChannel stickerImageChannel = MethodChannel(
    'com.gabiuz.gpx_lab/sticker_image',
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

  static void _validatePickedFileExtension(String fileName) {
    final lower = fileName.toLowerCase();
    final dotIndex = lower.lastIndexOf('.');
    if (dotIndex != -1 && dotIndex < lower.length - 1) {
      final ext = lower.substring(dotIndex + 1);
      if (!_supportedSourceExtensions.contains(ext)) {
        throw ActivityParseException(
          'Unsupported file type "$fileName". '
          'GPX Lab only supports .gpx, .tcx, .fit, and .kml files.',
        );
      }
    }
  }

  static Future<Uint8List> _readBoundedBytes(PlatformFile file) async {
    _validatePickedFileExtension(file.name);
    final declaredLength = await file.length();
    if (declaredLength != null && declaredLength > maxSourceFileBytes) {
      throw ActivityParseException(
        'File "${file.name}" exceeds the 50 MB size limit.',
      );
    }
    final builder = BytesBuilder(copy: false);
    await for (final chunk in file.readAsByteStream()) {
      if (builder.length + chunk.length > maxSourceFileBytes) {
        throw ActivityParseException(
          'File "${file.name}" exceeds the 50 MB size limit.',
        );
      }
      builder.add(chunk);
    }
    return builder.takeBytes();
  }

  @override
  Future<PickedSourceFile?> pickSourceFile() async {
    final file = _useUnfilteredPicker
        ? await FilePicker.pickFile(type: FileType.any)
        : await FilePicker.pickFile(
            type: FileType.custom,
            allowedExtensions: _supportedSourceExtensions,
          );
    if (file == null) return null;
    final bytes = await _readBoundedBytes(file);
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
    if (files.length > maxMultiPickFiles) {
      throw const ActivityParseException(
        'Too many files selected. Select up to 20 Source Files at once.',
      );
    }
    final picked = <PickedSourceFile>[];
    var totalBytes = 0;
    for (final file in files) {
      final declaredLength = await file.length();
      if (declaredLength != null &&
          totalBytes + declaredLength > maxBatchSourceBytes) {
        throw StateError(
          'Selected files exceed the 100 MB total batch size limit.',
        );
      }
      final bytes = await _readBoundedBytes(file);
      totalBytes += bytes.length;
      if (totalBytes > maxBatchSourceBytes) {
        throw StateError(
          'Selected files exceed the 100 MB total batch size limit.',
        );
      }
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

  static String _sanitizeFileNameBase(
    String fileName, {
    required String fallback,
  }) {
    var segment = fileName.split(RegExp(r'[/\\]')).last;
    segment = segment.replaceAll(RegExp(r'[\x00-\x1F\x7F]'), '');
    while (segment.contains('..')) {
      segment = segment.replaceAll('..', '');
    }
    segment = segment.replaceAll(RegExp(r'[^A-Za-z0-9._ -]'), '_');
    segment = segment.replaceAll(RegExp(r'^[. ]+|[. ]+$'), '');
    if (segment.isEmpty) {
      return fallback;
    }
    return segment;
  }

  static String sanitizeExportFileName(String fileName) =>
      _sanitizeFileNameBase(fileName, fallback: 'export.gpx');

  static String sanitizeImageFileName(String fileName) {
    final sanitized = _sanitizeFileNameBase(
      fileName,
      fallback: 'gpx_lab_sticker.png',
    );
    if (sanitized.toLowerCase().endsWith('.png')) {
      final stem = sanitized
          .substring(0, sanitized.length - 4)
          .replaceAll(RegExp(r'^[. ]+|[. ]+$'), '');
      if (stem.isEmpty) {
        return 'gpx_lab_sticker.png';
      }
      return '$stem.png';
    }
    return '$sanitized.png';
  }

  Future<Directory> _temporaryDirectory() {
    final provider = temporaryDirectoryProvider;
    return provider != null ? provider() : getTemporaryDirectory();
  }

  Future<void> _shareTempFile({
    required String safeFileName,
    required Uint8List bytes,
  }) async {
    final tempDir = await _temporaryDirectory();
    if (!await tempDir.exists()) {
      await tempDir.create(recursive: true);
    }
    final tempFile = File(
      '${tempDir.path}${Platform.pathSeparator}$safeFileName',
    );
    await tempFile.writeAsBytes(bytes, flush: true);
    final params = ShareParams(
      files: [
        XFile(tempFile.path, mimeType: _mimeTypeForFileName(safeFileName)),
      ],
      subject: safeFileName,
    );
    final handler = shareHandler;
    if (handler != null) {
      await handler(params);
      return;
    }
    await SharePlus.instance.share(params);
  }

  @override
  Future<void> shareExportFile({
    required String fileName,
    required Uint8List bytes,
  }) async {
    final safeFileName = sanitizeExportFileName(fileName);
    await _shareTempFile(safeFileName: safeFileName, bytes: bytes);
  }

  @override
  Future<void> shareImageFile({
    required String fileName,
    required Uint8List pngBytes,
  }) async {
    final safeFileName = sanitizeImageFileName(fileName);
    await _shareTempFile(safeFileName: safeFileName, bytes: pngBytes);
  }

  @override
  Future<ImageSaveResult> saveImageToGallery({
    required String fileName,
    required Uint8List pngBytes,
  }) async {
    final safeFileName = sanitizeImageFileName(fileName);
    try {
      final raw = await stickerImageChannel
          .invokeMethod<String>(
            'saveImageToGallery',
            <String, Object?>{
              'fileName': safeFileName,
              'pngBytes': pngBytes,
            },
          )
          .timeout(imageChannelTimeout);
      switch (raw) {
        case 'saved':
          return const ImageSaveResult(status: ImageSaveStatus.saved);
        case 'permission_denied':
          return const ImageSaveResult(
            status: ImageSaveStatus.permissionDenied,
          );
        default:
          return const ImageSaveResult(status: ImageSaveStatus.failed);
      }
    } on MissingPluginException {
      return const ImageSaveResult(status: ImageSaveStatus.unavailable);
    } on PlatformException catch (e) {
      return ImageSaveResult(
        status: ImageSaveStatus.failed,
        message: e.message,
      );
    } on TimeoutException {
      debugPrint('Timed out saving sticker image to gallery.');
      return const ImageSaveResult(
        status: ImageSaveStatus.failed,
        message: 'Saving sticker image timed out.',
      );
    }
  }

  @override
  Future<ImageClipboardResult> copyImageToClipboard({
    required Uint8List pngBytes,
    required String fileName,
  }) async {
    final safeFileName = sanitizeImageFileName(fileName);
    try {
      final copied = await stickerImageChannel
          .invokeMethod<bool>(
            'copyImageToClipboard',
            <String, Object?>{
              'fileName': safeFileName,
              'pngBytes': pngBytes,
            },
          )
          .timeout(imageChannelTimeout);
      return ImageClipboardResult(copied: copied == true);
    } on MissingPluginException {
      return const ImageClipboardResult(copied: false);
    } on PlatformException catch (e) {
      return ImageClipboardResult(copied: false, message: e.message);
    } on TimeoutException {
      debugPrint('Timed out copying sticker image to clipboard.');
      return const ImageClipboardResult(
        copied: false,
        message: 'Copying sticker image timed out.',
      );
    }
  }

  @override
  Future<bool> isMapTilesAvailable() async {
    Socket? socket;
    try {
      socket = await Socket.connect(
        'tile.openstreetmap.org',
        443,
        timeout: const Duration(seconds: 2),
      );
      return true;
    } catch (_) {
      return false;
    } finally {
      socket?.destroy();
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
      final raw = await _incomingMethodChannel
          .invokeMethod<dynamic>('getInitialIncomingSources')
          .timeout(incomingInitialTimeout);
      final batch = _decodeIncomingBatch(raw);
      return batch.isEmpty ? null : batch;
    } on MissingPluginException {
      return null;
    } on PlatformException {
      return null;
    } on TimeoutException {
      debugPrint('Timed out waiting for initial incoming source files.');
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
    final errors = <String>[];
    final rawErrors = raw['errors'];
    if (rawErrors is List) {
      for (final err in rawErrors) {
        if (err is String && err.isNotEmpty) {
          errors.add(err);
        }
      }
    }
    var totalBytes = 0;
    var skippedFiles = 0;
    final rawFiles = raw['files'];
    if (rawFiles is List) {
      for (final entry in rawFiles) {
        if (entry is! Map) continue;
        final fileName = entry['fileName'];
        final bytes = entry['bytes'];
        if (fileName is String && bytes is Uint8List) {
          if (files.length >= maxMultiPickFiles ||
              bytes.length > maxSourceFileBytes ||
              totalBytes + bytes.length > maxBatchSourceBytes) {
            skippedFiles++;
            continue;
          }
          totalBytes += bytes.length;
          files.add(PickedSourceFile(fileName: fileName, bytes: bytes));
        }
      }
    }
    if (skippedFiles > 0) {
      errors.add(
        'Skipped $skippedFiles incoming file(s) exceeding batch limits '
        '(max $maxMultiPickFiles files, 50 MB per file, 100 MB total).',
      );
    }
    return IncomingSourceBatch(files: files, errors: errors);
  }

  Future<Directory> _supportDirectory() {
    final provider = supportDirectoryProvider;
    return provider != null ? provider() : getApplicationSupportDirectory();
  }

  Future<Directory> _recentSessionsRootDir({String? accountId}) async {
    final supportDir = await _supportDirectory();
    final basePath =
        '${supportDir.path}${Platform.pathSeparator}recent_sessions';
    final trimmedAccountId = accountId?.trim();
    if (trimmedAccountId == null || trimmedAccountId.isEmpty) {
      return Directory(basePath);
    }
    return Directory(
      '$basePath${Platform.pathSeparator}accounts'
      '${Platform.pathSeparator}${_safePathSegment(trimmedAccountId)}',
    );
  }

  Future<String?> _readJsonFileOrNull(File file) async {
    try {
      if (!await file.exists()) return null;
      return await file.readAsString();
    } catch (e) {
      debugPrint('Platform I/O read failed: ${e.runtimeType}');
      return null;
    }
  }

  Future<void> _writeAtomicJson(
    Directory directory,
    String fileName,
    String json,
  ) async {
    final targetFile = File(
      '${directory.path}${Platform.pathSeparator}$fileName',
    );
    final targetPath = Uri.file(targetFile.absolute.path)
        .normalizePath()
        .toFilePath();
    final previous = _atomicWriteLocks[targetPath] ?? Future<void>.value();
    final completer = Completer<void>();
    final current = completer.future;
    _atomicWriteLocks[targetPath] = current;

    try {
      await previous.catchError((Object _) {});
      if (!await directory.exists()) {
        await directory.create(recursive: true);
      }
      final tempFile = File(
        '${directory.path}${Platform.pathSeparator}$fileName.'
        '${DateTime.now().microsecondsSinceEpoch}.${_nextTempFileId++}.tmp',
      );
      try {
        await tempFile.writeAsString(json, flush: true);
        await tempFile.rename(targetFile.path);
      } catch (_) {
        try {
          if (await tempFile.exists()) {
            await tempFile.delete();
          }
        } catch (cleanupError) {
          debugPrint(
            'Platform I/O temp cleanup failed: ${cleanupError.runtimeType}',
          );
        }
        rethrow;
      }
    } finally {
      if (identical(_atomicWriteLocks[targetPath], current)) {
        _atomicWriteLocks.remove(targetPath);
      }
      completer.complete();
    }
  }

  static String _safePathSegment(String raw) {
    final sanitized = raw.replaceAll(RegExp(r'[^A-Za-z0-9._-]+'), '_');
    if (sanitized.isEmpty || sanitized == '.' || sanitized == '..') {
      return 'item';
    }
    return sanitized;
  }

  @override
  Future<String?> readRecentSessionsIndex({String? accountId}) async {
    final root = await _recentSessionsRootDir(accountId: accountId);
    final file = File('${root.path}${Platform.pathSeparator}index.json');
    if (!await file.exists()) return null;
    return file.readAsString();
  }

  @override
  Future<void> writeRecentSessionsIndex(
    String json, {
    String? accountId,
  }) async {
    final root = await _recentSessionsRootDir(accountId: accountId);
    await _writeAtomicJson(root, 'index.json', json);
  }

  @override
  Future<String?> readAppPreferences() async {
    try {
      final supportDir = await _supportDirectory();
      final file = File(
        '${supportDir.path}${Platform.pathSeparator}app_preferences.json',
      );
      if (!await file.exists()) return null;
      return await _readJsonFileOrNull(file);
    } catch (e) {
      debugPrint('Platform I/O read failed: ${e.runtimeType}');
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
    String? accountId,
  }) async {
    final root = await _recentSessionsRootDir(accountId: accountId);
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
    String? accountId,
  }) async {
    try {
      final root = await _recentSessionsRootDir(accountId: accountId);
      final target = File(
        '${root.path}${Platform.pathSeparator}'
        '${_safePathSegment(sessionId)}${Platform.pathSeparator}'
        '${_safePathSegment(storedFileName)}',
      );
      if (!await target.exists()) return null;
      return await target.readAsBytes();
    } catch (e) {
      debugPrint('Platform I/O read failed: ${e.runtimeType}');
      return null;
    }
  }

  static bool _isNotFoundError(FileSystemException e) =>
      e.osError?.errorCode == 2;

  @override
  Future<void> deleteRecentSessionFiles(
    String sessionId, {
    String? accountId,
  }) async {
    final root = await _recentSessionsRootDir(accountId: accountId);
    final sessionDir = Directory(
      '${root.path}${Platform.pathSeparator}${_safePathSegment(sessionId)}',
    );
    if (!await sessionDir.exists()) return;
    try {
      await sessionDir.delete(recursive: true);
    } on FileSystemException catch (e) {
      if (_isNotFoundError(e)) return;
      rethrow;
    }
  }

  @override
  Future<void> clearAllRecentSessionFiles({String? accountId}) async {
    final root = await _recentSessionsRootDir(accountId: accountId);
    if (!await root.exists()) return;
    try {
      final trimmedAccountId = accountId?.trim();
      if (trimmedAccountId != null && trimmedAccountId.isNotEmpty) {
        await root.delete(recursive: true);
        return;
      }
      // Preserve per-account subdirectories when clearing the ungated root.
      await for (final entity in root.list()) {
        final name = entity.uri.pathSegments
            .where((segment) => segment.isNotEmpty)
            .lastOrNull;
        if (name == 'accounts') continue;
        try {
          await entity.delete(recursive: true);
        } on FileSystemException catch (e) {
          if (_isNotFoundError(e)) continue;
          rethrow;
        }
      }
    } on FileSystemException catch (e) {
      if (_isNotFoundError(e)) return;
      rethrow;
    }
  }

  @override
  Future<HealthPlatformAvailability> checkHealthAvailability() async {
    try {
      final raw = await _healthMethodChannel
          .invokeMethod<String>('checkAvailability')
          .timeout(healthAvailabilityTimeout);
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
    } on TimeoutException {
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
      final raw = await _healthMethodChannel
          .invokeMethod<String>(method)
          .timeout(healthPermissionTimeout);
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
    } on TimeoutException {
      debugPrint('Health permission request timed out.');
      return HealthPermissionStatus.denied;
    }
  }

  @override
  Future<List<HealthWorkoutSummary>> listRecentHealthWorkouts({
    Duration lookback = const Duration(days: 30),
  }) async {
    final rawList = await _healthMethodChannel
        .invokeMethod<List<dynamic>>(
          'listRecentWorkouts',
          <String, Object?>{'lookbackDays': lookback.inDays},
        )
        .timeout(healthChannelTimeout);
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
    final raw = await _healthMethodChannel
        .invokeMethod<Map<dynamic, dynamic>>(
          'readWorkoutPayload',
          <String, Object?>{
            'id': workout.id,
            'startTimeMs': workout.startTime.toUtc().millisecondsSinceEpoch,
            'endTimeMs': workout.endTime.toUtc().millisecondsSinceEpoch,
          },
        )
        .timeout(healthChannelTimeout * 3);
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
    final raw = await _healthMethodChannel
        .invokeMethod<Map<dynamic, dynamic>>(
          'readBiometrics',
          <String, Object?>{
            'startTimeMs': queryStart.millisecondsSinceEpoch,
            'endTimeMs': queryEnd.millisecondsSinceEpoch,
          },
        )
        .timeout(healthChannelTimeout);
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
    if (lower.endsWith('.png')) {
      return 'image/png';
    }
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
