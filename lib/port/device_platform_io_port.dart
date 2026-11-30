import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';
import 'package:url_launcher/url_launcher.dart';

import 'platform_io_port.dart';

/// Production [PlatformIoPort] backed by file_picker, path_provider, and share_plus.
class DevicePlatformIoPort implements PlatformIoPort {
  const DevicePlatformIoPort();

  static const MethodChannel _incomingMethodChannel = MethodChannel(
    'com.gabiuz.gpx_lab/incoming_files',
  );
  static const EventChannel _incomingEventChannel = EventChannel(
    'com.gabiuz.gpx_lab/incoming_files_events',
  );

  @override
  Future<PickedSourceFile?> pickSourceFile() async {
    final file = await FilePicker.pickFile(
      type: FileType.custom,
      allowedExtensions: const ['gpx', 'tcx', 'fit', 'kml'],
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
    final files = await FilePicker.pickFiles(
      type: FileType.custom,
      allowedExtensions: const ['gpx', 'tcx', 'fit', 'kml'],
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

  Future<Directory> _recentSessionsRootDir() async {
    final supportDir = await getApplicationSupportDirectory();
    return Directory(
      '${supportDir.path}${Platform.pathSeparator}recent_sessions',
    );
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
      final indexFile = File('${root.path}${Platform.pathSeparator}index.json');
      if (!await indexFile.exists()) return null;
      return await indexFile.readAsString();
    } catch (_) {
      return null;
    }
  }

  @override
  Future<void> writeRecentSessionsIndex(String json) async {
    final root = await _recentSessionsRootDir();
    if (!await root.exists()) {
      await root.create(recursive: true);
    }
    final tempFile = File('${root.path}${Platform.pathSeparator}index.json.tmp');
    final indexFile = File('${root.path}${Platform.pathSeparator}index.json');
    await tempFile.writeAsString(json, flush: true);
    await tempFile.rename(indexFile.path);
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
