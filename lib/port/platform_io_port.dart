import 'dart:typed_data';

import '../core/health_workout.dart';

/// A Source File selected by the user from the platform file picker.
class PickedSourceFile {
  const PickedSourceFile({
    required this.fileName,
    required this.bytes,
  });

  final String fileName;
  final Uint8List bytes;
}

/// A batch of Source Files or read errors delivered by an OS Open-With /
/// Share-To intent.
class IncomingSourceBatch {
  const IncomingSourceBatch({
    this.files = const [],
    this.errors = const [],
  });

  final List<PickedSourceFile> files;
  final List<String> errors;

  bool get isEmpty => files.isEmpty && errors.isEmpty;
}

/// Outcome of attempting to save a rendered Activity Sticker PNG to the
/// device's photo gallery.
enum ImageSaveStatus { saved, permissionDenied, unavailable, failed }

/// Result of [PlatformIoPort.saveImageToGallery].
class ImageSaveResult {
  const ImageSaveResult({required this.status, this.message});

  final ImageSaveStatus status;
  final String? message;

  bool get isSuccess => status == ImageSaveStatus.saved;
}

/// Result of [PlatformIoPort.copyImageToClipboard].
class ImageClipboardResult {
  const ImageClipboardResult({required this.copied, this.message});

  final bool copied;
  final String? message;
}

/// Single outer Platform-I/O port for the Flutter App Shell.
abstract interface class PlatformIoPort {
  Future<PickedSourceFile?> pickSourceFile();

  Future<List<PickedSourceFile>> pickMultipleSourceFiles();

  Future<bool> saveExportFile({
    required String suggestedFileName,
    required Uint8List bytes,
  });

  Future<void> shareExportFile({
    required String fileName,
    required Uint8List bytes,
  });

  /// Returns whether online OpenStreetMap tiles are reachable.
  Future<bool> isMapTilesAvailable();

  /// Copies [text] to the system clipboard.
  Future<void> copyToClipboard(String text);

  /// Launches [url] in an external browser or app.
  Future<bool> launchExternalUrl(Uri url);

  /// Consumes any initial Source Files delivered when the app was cold-launched
  /// via an OS Open-With or Share-To intent, or null if launched normally.
  Future<IncomingSourceBatch?> consumeInitialIncomingSources();

  /// Stream of Source File batches delivered while the app is already running.
  Stream<IncomingSourceBatch> get incomingSourceBatches;

  /// Reads the persisted Recent Sessions JSON index from app-private storage,
  /// scoped to [accountId] when provided, or returns `null` if no history has
  /// been saved yet.
  Future<String?> readRecentSessionsIndex({String? accountId});

  /// Writes the Recent Sessions JSON index to app-private storage, scoped to
  /// [accountId] when provided.
  Future<void> writeRecentSessionsIndex(String json, {String? accountId});

  /// Saves a cached Source File for [sessionId] in app-private storage, scoped
  /// to [accountId] when provided.
  Future<void> writeRecentSessionSourceFile({
    required String sessionId,
    required String storedFileName,
    required Uint8List bytes,
    String? accountId,
  });

  /// Reads a cached Source File for [sessionId], scoped to [accountId] when
  /// provided, or `null` if missing.
  Future<Uint8List?> readRecentSessionSourceFile({
    required String sessionId,
    required String storedFileName,
    String? accountId,
  });

  /// Deletes cached Source Files for [sessionId] from app-private storage,
  /// scoped to [accountId] when provided.
  Future<void> deleteRecentSessionFiles(String sessionId, {String? accountId});

  /// Deletes all cached Recent Session files and index from app-private
  /// storage, scoped to [accountId] when provided.
  Future<void> clearAllRecentSessionFiles({String? accountId});

  /// Reads the persisted App Preferences JSON payload from app-private storage,
  /// or returns `null` if no preferences have been saved yet.
  Future<String?> readAppPreferences();

  /// Writes the App Preferences JSON payload to app-private storage.
  Future<void> writeAppPreferences(String json);

  /// Checks whether on-device Health storage (Android Health Connect or
  /// iOS Apple HealthKit) is available on this device.
  Future<HealthPlatformAvailability> checkHealthAvailability();

  /// Requests read-only permissions for workouts, routes, heart rate,
  /// cadence/steps, distance, and calories from on-device Health storage.
  Future<HealthPermissionStatus> requestHealthPermissions();

  /// Requests read-only biometric permissions (heart rate, cadence/steps, and
  /// calories) from on-device Health storage without requiring workout session
  /// or GPS route permissions.
  Future<HealthPermissionStatus> requestHealthBiometricsPermissions();

  /// Lists recent on-device workouts recorded within the last [lookback].
  Future<List<HealthWorkoutSummary>> listRecentHealthWorkouts({
    Duration lookback = const Duration(days: 30),
  });

  /// Reads time-bounded route, heart rate, cadence/steps, distance, and
  /// calorie telemetry for [workout] from on-device Health storage.
  Future<HealthWorkoutPayload> readHealthWorkoutPayload(
    HealthWorkoutSummary workout,
  );

  /// Reads time-bounded heart rate, cadence/steps, and calorie telemetry from
  /// on-device Health storage matching [startTime]..[endTime] (expanded by
  /// [edgeTolerance]).
  Future<HealthBiometricsPayload> readHealthBiometrics({
    required DateTime startTime,
    required DateTime endTime,
    Duration edgeTolerance = const Duration(seconds: 30),
  });

  /// Saves an Activity Sticker PNG image to the device's photo gallery.
  Future<ImageSaveResult> saveImageToGallery({
    required String fileName,
    required Uint8List pngBytes,
  });

  /// Copies an Activity Sticker PNG image to the system clipboard.
  Future<ImageClipboardResult> copyImageToClipboard({
    required Uint8List pngBytes,
    required String fileName,
  });

  /// Opens the platform share sheet with an Activity Sticker PNG file.
  Future<void> shareImageFile({
    required String fileName,
    required Uint8List pngBytes,
  });
}
