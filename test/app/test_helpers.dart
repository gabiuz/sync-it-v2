import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gpx_lab/port/platform_io_port.dart';

/// Default in-memory implementation of the Recent Sessions persistence methods
/// on [PlatformIoPort] for widget tests.
mixin InMemoryRecentSessionsPortMixin implements PlatformIoPort {
  String? recentSessionsIndexJson;
  final Map<String, Map<String, Uint8List>> cachedSessionFiles =
      <String, Map<String, Uint8List>>{};

  @override
  Future<String?> readRecentSessionsIndex() async => recentSessionsIndexJson;

  @override
  Future<void> writeRecentSessionsIndex(String json) async {
    recentSessionsIndexJson = json;
  }

  @override
  Future<void> writeRecentSessionSourceFile({
    required String sessionId,
    required String storedFileName,
    required Uint8List bytes,
  }) async {
    cachedSessionFiles.putIfAbsent(sessionId, () => <String, Uint8List>{})[
        storedFileName] = bytes;
  }

  @override
  Future<Uint8List?> readRecentSessionSourceFile({
    required String sessionId,
    required String storedFileName,
  }) async {
    return cachedSessionFiles[sessionId]?[storedFileName];
  }

  @override
  Future<void> deleteRecentSessionFiles(String sessionId) async {
    cachedSessionFiles.remove(sessionId);
  }

  @override
  Future<void> clearAllRecentSessionFiles() async {
    recentSessionsIndexJson = null;
    cachedSessionFiles.clear();
  }
}

/// Opens the bottom-right Speed-Dial FAB on the home screen and taps [actionKey].
Future<void> tapSpeedDialAction(WidgetTester tester, Key actionKey) async {
  await tester.tap(find.byKey(const Key('speed-dial-fab')));
  await tester.pumpAndSettle();
  await tester.tap(find.byKey(actionKey));
}
