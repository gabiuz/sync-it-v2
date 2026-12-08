import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gpx_lab/core/core_engine.dart';
import 'package:gpx_lab/port/platform_io_port.dart';

/// Default no-op implementation of the on-device Health methods on
/// [PlatformIoPort] for widget tests that do not exercise Health import.
mixin NoOpHealthPortMixin implements PlatformIoPort {
  @override
  Future<HealthPlatformAvailability> checkHealthAvailability() async =>
      HealthPlatformAvailability.unavailable;

  @override
  Future<HealthPermissionStatus> requestHealthPermissions() async =>
      HealthPermissionStatus.unavailable;

  @override
  Future<HealthPermissionStatus> requestHealthBiometricsPermissions() async =>
      HealthPermissionStatus.unavailable;

  @override
  Future<List<HealthWorkoutSummary>> listRecentHealthWorkouts({
    Duration lookback = const Duration(days: 30),
  }) async =>
      const [];

  @override
  Future<HealthWorkoutPayload> readHealthWorkoutPayload(
    HealthWorkoutSummary workout,
  ) async =>
      HealthWorkoutPayload(summary: workout);

  @override
  Future<HealthBiometricsPayload> readHealthBiometrics({
    required DateTime startTime,
    required DateTime endTime,
    Duration edgeTolerance = const Duration(seconds: 30),
  }) async =>
      HealthBiometricsPayload(startTime: startTime, endTime: endTime);
}

/// Default in-memory implementation of the App Preferences persistence methods
/// on [PlatformIoPort] for widget tests.
mixin InMemoryAppPreferencesPortMixin implements PlatformIoPort {
  String? appPreferencesJson = CoreEngine.encodeAppPreferences(
    const AppPreferences(onboardingCompleted: true),
  );

  @override
  Future<String?> readAppPreferences() async => appPreferencesJson;

  @override
  Future<void> writeAppPreferences(String json) async {
    appPreferencesJson = json;
  }
}

/// Shared recorder backing both [NoOpStickerImagePortMixin] and
/// [InMemoryRecentSessionsPortMixin] without duplicating recording logic.
class _StickerImagePortRecorder {
  final List<({String fileName, Uint8List pngBytes})> savedImages =
      <({String fileName, Uint8List pngBytes})>[];
  final List<({String fileName, Uint8List pngBytes})> copiedImages =
      <({String fileName, Uint8List pngBytes})>[];
  final List<({String fileName, Uint8List pngBytes})> sharedImages =
      <({String fileName, Uint8List pngBytes})>[];

  ImageSaveResult nextImageSaveResult = const ImageSaveResult(
    status: ImageSaveStatus.saved,
  );
  ImageClipboardResult nextClipboardResult = const ImageClipboardResult(
    copied: true,
  );

  Future<ImageSaveResult> saveImageToGallery({
    required String fileName,
    required Uint8List pngBytes,
  }) async {
    savedImages.add((fileName: fileName, pngBytes: pngBytes));
    return nextImageSaveResult;
  }

  Future<ImageClipboardResult> copyImageToClipboard({
    required Uint8List pngBytes,
    required String fileName,
  }) async {
    copiedImages.add((fileName: fileName, pngBytes: pngBytes));
    return nextClipboardResult;
  }

  Future<void> shareImageFile({
    required String fileName,
    required Uint8List pngBytes,
  }) async {
    sharedImages.add((fileName: fileName, pngBytes: pngBytes));
  }
}

/// Default no-op recording implementation of the Activity Sticker PNG methods on
/// [PlatformIoPort] for widget tests.
mixin NoOpStickerImagePortMixin implements PlatformIoPort {
  final _StickerImagePortRecorder _noOpStickerRecorder =
      _StickerImagePortRecorder();

  List<({String fileName, Uint8List pngBytes})> get savedImages =>
      _noOpStickerRecorder.savedImages;

  List<({String fileName, Uint8List pngBytes})> get copiedImages =>
      _noOpStickerRecorder.copiedImages;

  List<({String fileName, Uint8List pngBytes})> get sharedImages =>
      _noOpStickerRecorder.sharedImages;

  ImageSaveResult get nextImageSaveResult =>
      _noOpStickerRecorder.nextImageSaveResult;
  set nextImageSaveResult(ImageSaveResult value) {
    _noOpStickerRecorder.nextImageSaveResult = value;
  }

  ImageClipboardResult get nextClipboardResult =>
      _noOpStickerRecorder.nextClipboardResult;
  set nextClipboardResult(ImageClipboardResult value) {
    _noOpStickerRecorder.nextClipboardResult = value;
  }

  @override
  Future<ImageSaveResult> saveImageToGallery({
    required String fileName,
    required Uint8List pngBytes,
  }) =>
      _noOpStickerRecorder.saveImageToGallery(
        fileName: fileName,
        pngBytes: pngBytes,
      );

  @override
  Future<ImageClipboardResult> copyImageToClipboard({
    required Uint8List pngBytes,
    required String fileName,
  }) =>
      _noOpStickerRecorder.copyImageToClipboard(
        pngBytes: pngBytes,
        fileName: fileName,
      );

  @override
  Future<void> shareImageFile({
    required String fileName,
    required Uint8List pngBytes,
  }) =>
      _noOpStickerRecorder.shareImageFile(
        fileName: fileName,
        pngBytes: pngBytes,
      );
}

/// Default in-memory implementation of the Recent Sessions persistence methods
/// on [PlatformIoPort] for widget tests.
mixin InMemoryRecentSessionsPortMixin on Object
    implements PlatformIoPort, NoOpHealthPortMixin, NoOpStickerImagePortMixin {
  final _StickerImagePortRecorder _recentSessionsStickerRecorder =
      _StickerImagePortRecorder();
  String? appPreferencesJson = CoreEngine.encodeAppPreferences(
    const AppPreferences(onboardingCompleted: true),
  );
  final Map<String, String> recentSessionsIndexByAccount = <String, String>{};
  final Map<String, Map<String, Map<String, Uint8List>>>
      cachedSessionFilesByAccount =
      <String, Map<String, Map<String, Uint8List>>>{};

  static String _accountKey(String? accountId) => accountId?.trim() ?? '';

  String? get recentSessionsIndexJson => recentSessionsIndexByAccount[''];
  set recentSessionsIndexJson(String? value) {
    setRecentSessionsIndexForAccount(null, value);
  }

  Map<String, Map<String, Uint8List>> get cachedSessionFiles =>
      cachedSessionFilesForAccount(null);

  String? recentSessionsIndexForAccount(String? accountId) =>
      recentSessionsIndexByAccount[_accountKey(accountId)];

  void setRecentSessionsIndexForAccount(String? accountId, String? json) {
    final key = _accountKey(accountId);
    if (json == null) {
      recentSessionsIndexByAccount.remove(key);
    } else {
      recentSessionsIndexByAccount[key] = json;
    }
  }

  Map<String, Map<String, Uint8List>> cachedSessionFilesForAccount(
    String? accountId,
  ) =>
      cachedSessionFilesByAccount.putIfAbsent(
        _accountKey(accountId),
        () => <String, Map<String, Uint8List>>{},
      );

  @override
  Future<String?> readAppPreferences() async => appPreferencesJson;

  @override
  Future<void> writeAppPreferences(String json) async {
    appPreferencesJson = json;
  }

  @override
  Future<String?> readRecentSessionsIndex({String? accountId}) async =>
      recentSessionsIndexForAccount(accountId);

  @override
  Future<void> writeRecentSessionsIndex(
    String json, {
    String? accountId,
  }) async {
    setRecentSessionsIndexForAccount(accountId, json);
  }

  @override
  Future<void> writeRecentSessionSourceFile({
    required String sessionId,
    required String storedFileName,
    required Uint8List bytes,
    String? accountId,
  }) async {
    cachedSessionFilesForAccount(accountId)
        .putIfAbsent(sessionId, () => <String, Uint8List>{})[storedFileName] =
        bytes;
  }

  @override
  Future<Uint8List?> readRecentSessionSourceFile({
    required String sessionId,
    required String storedFileName,
    String? accountId,
  }) async {
    return cachedSessionFilesForAccount(accountId)[sessionId]?[storedFileName];
  }

  @override
  Future<void> deleteRecentSessionFiles(
    String sessionId, {
    String? accountId,
  }) async {
    cachedSessionFilesForAccount(accountId).remove(sessionId);
  }

  @override
  Future<void> clearAllRecentSessionFiles({String? accountId}) async {
    final key = _accountKey(accountId);
    recentSessionsIndexByAccount.remove(key);
    cachedSessionFilesByAccount.remove(key);
  }

  @override
  Future<HealthPlatformAvailability> checkHealthAvailability() async =>
      HealthPlatformAvailability.unavailable;

  @override
  Future<HealthPermissionStatus> requestHealthPermissions() async =>
      HealthPermissionStatus.unavailable;

  @override
  Future<HealthPermissionStatus> requestHealthBiometricsPermissions() async =>
      HealthPermissionStatus.unavailable;

  @override
  Future<List<HealthWorkoutSummary>> listRecentHealthWorkouts({
    Duration lookback = const Duration(days: 30),
  }) async =>
      const [];

  @override
  Future<HealthWorkoutPayload> readHealthWorkoutPayload(
    HealthWorkoutSummary workout,
  ) async =>
      HealthWorkoutPayload(summary: workout);

  @override
  Future<HealthBiometricsPayload> readHealthBiometrics({
    required DateTime startTime,
    required DateTime endTime,
    Duration edgeTolerance = const Duration(seconds: 30),
  }) async =>
      HealthBiometricsPayload(startTime: startTime, endTime: endTime);

  @override
  List<({String fileName, Uint8List pngBytes})> get savedImages =>
      _recentSessionsStickerRecorder.savedImages;

  @override
  List<({String fileName, Uint8List pngBytes})> get copiedImages =>
      _recentSessionsStickerRecorder.copiedImages;

  @override
  List<({String fileName, Uint8List pngBytes})> get sharedImages =>
      _recentSessionsStickerRecorder.sharedImages;

  @override
  ImageSaveResult get nextImageSaveResult =>
      _recentSessionsStickerRecorder.nextImageSaveResult;
  @override
  set nextImageSaveResult(ImageSaveResult value) {
    _recentSessionsStickerRecorder.nextImageSaveResult = value;
  }

  @override
  ImageClipboardResult get nextClipboardResult =>
      _recentSessionsStickerRecorder.nextClipboardResult;
  @override
  set nextClipboardResult(ImageClipboardResult value) {
    _recentSessionsStickerRecorder.nextClipboardResult = value;
  }

  @override
  Future<ImageSaveResult> saveImageToGallery({
    required String fileName,
    required Uint8List pngBytes,
  }) =>
      _recentSessionsStickerRecorder.saveImageToGallery(
        fileName: fileName,
        pngBytes: pngBytes,
      );

  @override
  Future<ImageClipboardResult> copyImageToClipboard({
    required Uint8List pngBytes,
    required String fileName,
  }) =>
      _recentSessionsStickerRecorder.copyImageToClipboard(
        pngBytes: pngBytes,
        fileName: fileName,
      );

  @override
  Future<void> shareImageFile({
    required String fileName,
    required Uint8List pngBytes,
  }) =>
      _recentSessionsStickerRecorder.shareImageFile(
        fileName: fileName,
        pngBytes: pngBytes,
      );
}

/// Opens the bottom-right Speed-Dial FAB on the home screen and taps [actionKey].
Future<void> tapSpeedDialAction(WidgetTester tester, Key actionKey) async {
  await tester.pumpAndSettle();
  await tester.tap(find.byKey(const Key('speed-dial-fab')));
  await tester.pumpAndSettle();
  await tester.tap(find.byKey(actionKey));
}
