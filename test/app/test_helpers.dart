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

/// Default in-memory implementation of the Recent Sessions persistence methods
/// on [PlatformIoPort] for widget tests.
mixin InMemoryRecentSessionsPortMixin on Object
    implements PlatformIoPort, NoOpHealthPortMixin {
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
}

/// Opens the bottom-right Speed-Dial FAB on the home screen and taps [actionKey].
Future<void> tapSpeedDialAction(WidgetTester tester, Key actionKey) async {
  await tester.pumpAndSettle();
  await tester.tap(find.byKey(const Key('speed-dial-fab')));
  await tester.pumpAndSettle();
  await tester.tap(find.byKey(actionKey));
}
