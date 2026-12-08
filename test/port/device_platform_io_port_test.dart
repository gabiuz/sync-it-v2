import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gpx_lab/app/gpx_lab_app.dart';
import 'package:gpx_lab/core/core_engine.dart';
import 'package:gpx_lab/port/device_platform_io_port.dart';
import 'package:gpx_lab/port/platform_io_port.dart';
import 'package:share_plus/share_plus.dart';

import '../app/test_helpers.dart';

base class _FakePlatformFile extends PlatformFile {
  _FakePlatformFile({
    required this.name,
    required this.bytes,
    this.declaredLengthOverride,
    this.reportNullLength = false,
    this.streamChunks,
  }) : uri = Uri.file('/tmp/$name');

  @override
  final String name;

  final Uint8List bytes;
  final int? declaredLengthOverride;
  final bool reportNullLength;
  final List<Uint8List>? streamChunks;
  int streamReadCalls = 0;

  @override
  final Uri uri;

  @override
  Never get xFile => throw UnimplementedError();

  @override
  int? lengthSync() =>
      reportNullLength ? null : (declaredLengthOverride ?? bytes.length);

  @override
  Future<int?> length() async =>
      reportNullLength ? null : (declaredLengthOverride ?? bytes.length);

  @override
  Future<Uint8List> readAsBytes() async => bytes;

  @override
  Stream<Uint8List> readAsByteStream() {
    streamReadCalls++;
    final chunks = streamChunks;
    if (chunks != null) {
      return Stream<Uint8List>.fromIterable(chunks);
    }
    return Stream.value(bytes);
  }
}

class _RecordingFilePickerPlatform extends FilePickerPlatform {
  FileType? lastType;
  List<String>? lastAllowedExtensions;
  bool? lastMultiple;

  PlatformFile? singleResult;
  List<PlatformFile> multiResult = const [];

  @override
  Future<PlatformFile?> pickFile({
    String? dialogTitle,
    String? initialDirectory,
    FileType type = FileType.any,
    List<String>? allowedExtensions,
    Function(FilePickerStatus)? onFileLoading,
    int compressionQuality = 0,
    AndroidOptions androidOptions = const AndroidOptions(),
    DarwinOptions darwinOptions = const DarwinOptions(),
    WindowsOptions windowsOptions = const WindowsOptions(),
    LinuxOptions linuxOptions = const LinuxOptions(),
    WebOptions webOptions = const WebOptions(),
  }) async {
    lastType = type;
    lastAllowedExtensions = allowedExtensions;
    lastMultiple = false;
    return singleResult;
  }

  @override
  Future<List<PlatformFile>> pickFiles({
    String? dialogTitle,
    String? initialDirectory,
    FileType type = FileType.any,
    List<String>? allowedExtensions,
    Function(FilePickerStatus)? onFileLoading,
    int compressionQuality = 0,
    AndroidOptions androidOptions = const AndroidOptions(),
    DarwinOptions darwinOptions = const DarwinOptions(),
    WindowsOptions windowsOptions = const WindowsOptions(),
    LinuxOptions linuxOptions = const LinuxOptions(),
    WebOptions webOptions = const WebOptions(),
  }) async {
    lastType = type;
    lastAllowedExtensions = allowedExtensions;
    lastMultiple = true;
    return multiResult;
  }
}

void main() {
  group('DevicePlatformIoPort file picker platform filtering', () {
    late FilePickerPlatform originalPlatform;
    late _RecordingFilePickerPlatform recordingPlatform;

    setUp(() {
      originalPlatform = FilePickerPlatform.instance;
      recordingPlatform = _RecordingFilePickerPlatform();
      FilePickerPlatform.instance = recordingPlatform;
    });

    tearDown(() {
      debugDefaultTargetPlatformOverride = null;
      FilePickerPlatform.instance = originalPlatform;
    });

    test(
      'pickSourceFile uses FileType.any on Android so .gpx/.tcx/.fit are selectable',
      () async {
        debugDefaultTargetPlatformOverride = TargetPlatform.android;
        final payload = Uint8List.fromList(utf8.encode('<gpx/>'));
        recordingPlatform.singleResult = _FakePlatformFile(
          name: 'morning_run.gpx',
          bytes: payload,
        );

        const port = DevicePlatformIoPort();
        final picked = await port.pickSourceFile();

        expect(picked, isNotNull);
        expect(picked!.fileName, 'morning_run.gpx');
        expect(picked.bytes, payload);
        expect(recordingPlatform.lastMultiple, isFalse);
        expect(recordingPlatform.lastType, FileType.any);
        expect(recordingPlatform.lastAllowedExtensions, isNull);
      },
    );

    test(
      'pickSourceFile keeps FileType.custom with gpx/tcx/fit/kml on iOS',
      () async {
        debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
        recordingPlatform.singleResult = _FakePlatformFile(
          name: 'route.kml',
          bytes: Uint8List.fromList(utf8.encode('<kml/>')),
        );

        const port = DevicePlatformIoPort();
        await port.pickSourceFile();

        expect(recordingPlatform.lastMultiple, isFalse);
        expect(recordingPlatform.lastType, FileType.custom);
        expect(
          recordingPlatform.lastAllowedExtensions,
          const ['gpx', 'tcx', 'fit', 'kml'],
        );
      },
    );

    test(
      'pickMultipleSourceFiles uses FileType.any on Android so .gpx/.tcx/.fit are selectable',
      () async {
        debugDefaultTargetPlatformOverride = TargetPlatform.android;
        final fitBytes = Uint8List.fromList([1, 2, 3]);
        final tcxBytes = Uint8List.fromList(
          utf8.encode('<TrainingCenterDatabase/>'),
        );
        recordingPlatform.multiResult = [
          _FakePlatformFile(name: 'watch.fit', bytes: fitBytes),
          _FakePlatformFile(name: 'strap.tcx', bytes: tcxBytes),
        ];

        const port = DevicePlatformIoPort();
        final picked = await port.pickMultipleSourceFiles();

        expect(picked, hasLength(2));
        expect(picked[0].fileName, 'watch.fit');
        expect(picked[0].bytes, fitBytes);
        expect(picked[1].fileName, 'strap.tcx');
        expect(picked[1].bytes, tcxBytes);
        expect(recordingPlatform.lastMultiple, isTrue);
        expect(recordingPlatform.lastType, FileType.any);
        expect(recordingPlatform.lastAllowedExtensions, isNull);
      },
    );

    test(
      'pickMultipleSourceFiles keeps FileType.custom with gpx/tcx/fit/kml on macOS',
      () async {
        debugDefaultTargetPlatformOverride = TargetPlatform.macOS;
        recordingPlatform.multiResult = [
          _FakePlatformFile(
            name: 'part1.gpx',
            bytes: Uint8List.fromList(utf8.encode('<gpx/>')),
          ),
        ];

        const port = DevicePlatformIoPort();
        await port.pickMultipleSourceFiles();

        expect(recordingPlatform.lastMultiple, isTrue);
        expect(recordingPlatform.lastType, FileType.custom);
        expect(
          recordingPlatform.lastAllowedExtensions,
          const ['gpx', 'tcx', 'fit', 'kml'],
        );
      },
    );

    test(
      'returns null and empty list cleanly when picker is canceled on Android',
      () async {
        debugDefaultTargetPlatformOverride = TargetPlatform.android;
        recordingPlatform.singleResult = null;
        recordingPlatform.multiResult = const [];

        const port = DevicePlatformIoPort();

        expect(await port.pickSourceFile(), isNull);
        expect(await port.pickMultipleSourceFiles(), isEmpty);
      },
    );

    test(
      'pickSourceFile rejects unsupported extension before reading stream bytes on Android',
      () async {
        debugDefaultTargetPlatformOverride = TargetPlatform.android;
        final videoFile = _FakePlatformFile(
          name: 'clip.mp4',
          bytes: Uint8List.fromList([0, 1, 2, 3]),
        );
        recordingPlatform.singleResult = videoFile;

        const port = DevicePlatformIoPort();
        await expectLater(
          port.pickSourceFile(),
          throwsA(
            isA<ActivityParseException>().having(
              (e) => e.message,
              'message',
              contains('Unsupported file type "clip.mp4"'),
            ),
          ),
        );
        expect(videoFile.streamReadCalls, 0);
      },
    );

    test(
      'pickSourceFile rejects file exceeding 50 MB declared size before reading stream',
      () async {
        debugDefaultTargetPlatformOverride = TargetPlatform.android;
        final oversized = _FakePlatformFile(
          name: 'huge.gpx',
          bytes: Uint8List(0),
          declaredLengthOverride: DevicePlatformIoPort.maxSourceFileBytes + 1,
        );
        recordingPlatform.singleResult = oversized;

        const port = DevicePlatformIoPort();
        await expectLater(
          port.pickSourceFile(),
          throwsA(
            isA<ActivityParseException>().having(
              (e) => e.message,
              'message',
              contains('exceeds the 50 MB size limit'),
            ),
          ),
        );
        expect(oversized.streamReadCalls, 0);
      },
    );

    test(
      'pickSourceFile aborts unknown-length stream that exceeds 50 MB',
      () async {
        debugDefaultTargetPlatformOverride = TargetPlatform.android;
        final chunk10Mb = Uint8List(10 * 1024 * 1024);
        final streamingOversized = _FakePlatformFile(
          name: 'streamed_huge.gpx',
          bytes: Uint8List(0),
          reportNullLength: true,
          streamChunks: List<Uint8List>.filled(6, chunk10Mb),
        );
        recordingPlatform.singleResult = streamingOversized;

        const port = DevicePlatformIoPort();
        await expectLater(
          port.pickSourceFile(),
          throwsA(
            isA<ActivityParseException>().having(
              (e) => e.message,
              'message',
              contains('exceeds the 50 MB size limit'),
            ),
          ),
        );
      },
    );

    test(
      'pickMultipleSourceFiles rejects batches exceeding maxMultiPickFiles',
      () async {
        debugDefaultTargetPlatformOverride = TargetPlatform.android;
        recordingPlatform.multiResult = List.generate(
          DevicePlatformIoPort.maxMultiPickFiles + 1,
          (i) => _FakePlatformFile(
            name: 'part_$i.gpx',
            bytes: Uint8List.fromList(utf8.encode('<gpx/>')),
          ),
        );

        const port = DevicePlatformIoPort();
        await expectLater(
          port.pickMultipleSourceFiles(),
          throwsA(
            isA<ActivityParseException>().having(
              (e) => e.message,
              'message',
              contains('Too many files selected'),
            ),
          ),
        );
      },
    );

    test(
      'pickMultipleSourceFiles rejects batches exceeding maxBatchSourceBytes',
      () async {
        debugDefaultTargetPlatformOverride = TargetPlatform.android;
        const size40Mb = 40 * 1024 * 1024;
        recordingPlatform.multiResult = [
          _FakePlatformFile(
            name: 'part_1.gpx',
            bytes: Uint8List(size40Mb),
          ),
          _FakePlatformFile(
            name: 'part_2.gpx',
            bytes: Uint8List(size40Mb),
          ),
          _FakePlatformFile(
            name: 'part_3.gpx',
            bytes: Uint8List(size40Mb),
          ),
        ];

        const port = DevicePlatformIoPort();
        await expectLater(
          port.pickMultipleSourceFiles(),
          throwsA(
            isA<StateError>().having(
              (e) => e.message,
              'message',
              contains('100 MB'),
            ),
          ),
        );
        expect(DevicePlatformIoPort.maxBatchSourceBytes, 100 * 1024 * 1024);
      },
    );
  });

  group('DevicePlatformIoPort.sanitizeExportFileName', () {
    test('strips directory traversal and path separators to a single safe segment', () {
      final sanitized = DevicePlatformIoPort.sanitizeExportFileName(
        '../../evil/dir\\track.gpx',
      );
      expect(sanitized, 'track.gpx');
      expect(sanitized.contains('/'), isFalse);
      expect(sanitized.contains('\\'), isFalse);
      expect(sanitized.contains('..'), isFalse);
    });

    test('falls back to export.gpx for traversal-only or empty names', () {
      expect(DevicePlatformIoPort.sanitizeExportFileName('../..'), 'export.gpx');
      expect(DevicePlatformIoPort.sanitizeExportFileName('...'), 'export.gpx');
      expect(DevicePlatformIoPort.sanitizeExportFileName(''), 'export.gpx');
    });
  });

  group('DevicePlatformIoPort Health channel timeouts', () {
    const healthChannel = MethodChannel('com.gabiuz.gpx_lab/health');

    setUp(() {
      TestWidgetsFlutterBinding.ensureInitialized();
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(healthChannel, (_) {
        // Simulate a stalled native bridge that never replies.
        return Completer<Object?>().future;
      });
    });

    tearDown(() {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(healthChannel, null);
    });

    test('checkHealthAvailability returns unavailable on timeout', () async {
      const port = DevicePlatformIoPort(
        healthAvailabilityTimeout: Duration(milliseconds: 25),
      );
      expect(
        await port.checkHealthAvailability(),
        HealthPlatformAvailability.unavailable,
      );
    });

    test('readHealthBiometrics throws TimeoutException on stalled channel', () async {
      const port = DevicePlatformIoPort(
        healthChannelTimeout: Duration(milliseconds: 25),
      );
      await expectLater(
        port.readHealthBiometrics(
          startTime: DateTime.utc(2026, 11, 20, 6, 0),
          endTime: DateTime.utc(2026, 11, 20, 6, 30),
        ),
        throwsA(isA<TimeoutException>()),
      );
    });

    test('requestHealthPermissions returns denied on timeout', () async {
      const port = DevicePlatformIoPort(
        healthPermissionTimeout: Duration(milliseconds: 25),
      );
      final sw = Stopwatch()..start();
      final status = await port.requestHealthPermissions();
      sw.stop();
      expect(status, HealthPermissionStatus.denied);
      expect(sw.elapsed, lessThan(const Duration(seconds: 1)));
    });

    test(
      'requestHealthBiometricsPermissions returns denied on timeout',
      () async {
        const port = DevicePlatformIoPort(
          healthPermissionTimeout: Duration(milliseconds: 25),
        );
        final sw = Stopwatch()..start();
        final status = await port.requestHealthBiometricsPermissions();
        sw.stop();
        expect(status, HealthPermissionStatus.denied);
        expect(sw.elapsed, lessThan(const Duration(seconds: 1)));
      },
    );
  });

  group('DevicePlatformIoPort MethodChannel payload decoding', () {
    const incomingChannel = MethodChannel('com.gabiuz.gpx_lab/incoming_files');
    const healthChannel = MethodChannel('com.gabiuz.gpx_lab/health');

    setUp(() {
      TestWidgetsFlutterBinding.ensureInitialized();
    });

    tearDown(() {
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(incomingChannel, null);
      messenger.setMockMethodCallHandler(healthChannel, null);
    });

    test('consumeInitialIncomingSources decodes valid files/errors and ignores malformed items', () async {
      final bytes = Uint8List.fromList(utf8.encode('<gpx/>'));
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(incomingChannel, (call) async {
        expect(call.method, 'getInitialIncomingSources');
        return <String, Object?>{
          'files': [
            <String, Object?>{'fileName': 'run.gpx', 'bytes': bytes},
            'not-a-map',
            <String, Object?>{'fileName': 123, 'bytes': bytes},
          ],
          'errors': ['Bad file', '', 42],
        };
      });

      const port = DevicePlatformIoPort();
      final batch = await port.consumeInitialIncomingSources();
      expect(batch, isNotNull);
      expect(batch!.files, hasLength(1));
      expect(batch.files.single.fileName, 'run.gpx');
      expect(batch.files.single.bytes, bytes);
      expect(batch.errors, ['Bad file']);
    });

    test(
      'consumeInitialIncomingSources drops incoming files exceeding maxMultiPickFiles',
      () async {
        final bytes = Uint8List.fromList(utf8.encode('<gpx/>'));
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(incomingChannel, (call) async {
          return <String, Object?>{
            'files': List.generate(
              DevicePlatformIoPort.maxMultiPickFiles + 3,
              (i) => <String, Object?>{'fileName': 'run_$i.gpx', 'bytes': bytes},
            ),
            'errors': const <String>[],
          };
        });

        const port = DevicePlatformIoPort();
        final batch = await port.consumeInitialIncomingSources();
        expect(batch, isNotNull);
        expect(batch!.files, hasLength(DevicePlatformIoPort.maxMultiPickFiles));
        expect(batch.errors, isNotEmpty);
        expect(batch.errors.single, contains('3'));
      },
    );

    test(
      'consumeInitialIncomingSources drops incoming files exceeding maxBatchSourceBytes',
      () async {
        final chunk40Mb = Uint8List(40 * 1024 * 1024);
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(incomingChannel, (call) async {
          return <String, Object?>{
            'files': [
              <String, Object?>{'fileName': 'a.gpx', 'bytes': chunk40Mb},
              <String, Object?>{'fileName': 'b.gpx', 'bytes': chunk40Mb},
              <String, Object?>{'fileName': 'c.gpx', 'bytes': chunk40Mb},
            ],
            'errors': const <String>[],
          };
        });

        const port = DevicePlatformIoPort();
        final batch = await port.consumeInitialIncomingSources();
        expect(batch, isNotNull);
        expect(batch!.files, hasLength(2));
        expect(batch.errors, isNotEmpty);
        expect(batch.errors.single, contains('1'));
      },
    );

    test('listRecentHealthWorkouts and readHealthBiometrics decode channel payloads and propagate errors', () async {
      final t1 = DateTime.utc(2026, 11, 20, 6, 0).millisecondsSinceEpoch;
      final t2 = DateTime.utc(2026, 11, 20, 6, 30).millisecondsSinceEpoch;
      var failBiometrics = false;

      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(healthChannel, (call) async {
        if (call.method == 'listRecentWorkouts') {
          return <Object?>[
            <String, Object?>{
              'id': 'w1',
              'title': 'Morning Run',
              'sportType': '56',
              'startTimeMs': t1,
              'endTimeMs': t2,
              'distanceMeters': 5000.0,
              'calories': 320,
              'sourceAppName': 'Huawei Health',
              'availableChannels': ['gps', 'heartRate', 'unknown'],
            },
            'malformed',
          ];
        }
        if (call.method == 'readBiometrics') {
          if (failBiometrics) {
            throw PlatformException(code: 'HEALTH_READ_ERROR', message: 'boom');
          }
          return <String, Object?>{
            'heartRateSamples': [
              <String, Object?>{'timestampMs': t1, 'bpm': 152},
              'bad',
            ],
            'cadenceSamples': [
              <String, Object?>{'timestampMs': t1, 'rpm': 88},
            ],
            'stepIntervals': [
              <String, Object?>{'startTimeMs': t1, 'endTimeMs': t2, 'steps': 5000},
            ],
            'totalCalories': 320,
          };
        }
        return null;
      });

      const port = DevicePlatformIoPort();
      final workouts = await port.listRecentHealthWorkouts();
      expect(workouts, hasLength(1));
      expect(workouts.single.id, 'w1');
      expect(workouts.single.sportType, SportType.running);
      expect(workouts.single.availableChannels, {Channel.gps, Channel.heartRate});

      final bio = await port.readHealthBiometrics(
        startTime: DateTime.fromMillisecondsSinceEpoch(t1, isUtc: true),
        endTime: DateTime.fromMillisecondsSinceEpoch(t2, isUtc: true),
      );
      expect(bio.heartRateSamples.single.bpm, 152);
      expect(bio.cadenceSamples.single.rpm, 88);
      expect(bio.stepIntervals.single.steps, 5000);
      expect(bio.totalCalories, 320);

      failBiometrics = true;
      await expectLater(
        port.readHealthBiometrics(
          startTime: DateTime.fromMillisecondsSinceEpoch(t1, isUtc: true),
          endTime: DateTime.fromMillisecondsSinceEpoch(t2, isUtc: true),
        ),
        throwsA(isA<PlatformException>()),
      );
    });
  });

  group('Single-file picker extension validation', () {
    testWidgets(
      'Import Source File rejects unsupported picked file with clear error',
      (tester) async {
        final port = _PickerFakePort(
          nextPickedFile: PickedSourceFile(
            fileName: 'notes.txt',
            bytes: Uint8List.fromList(utf8.encode('plain text')),
          ),
        );

        await tester.pumpWidget(GpxLabApp(platformIoPort: port));
        await tester.pumpAndSettle();

        await tester.tap(find.byKey(const Key('speed-dial-fab')));
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const Key('import-source-button')));
        await _settleIsolateWork(tester);

        expect(find.byKey(const Key('speed-dial-fab')), findsOneWidget);
        expect(
          find.textContaining('Unsupported file type "notes.txt".'),
          findsOneWidget,
        );
        expect(
          find.textContaining(
            'GPX Lab only supports .gpx, .tcx, .fit, and .kml files.',
          ),
          findsOneWidget,
        );
      },
    );

    testWidgets(
      'Import Source File accepts uppercase .GPX extension',
      (tester) async {
        final port = _PickerFakePort(
          nextPickedFile: PickedSourceFile(
            fileName: 'MORNING_RUN.GPX',
            bytes: Uint8List.fromList(utf8.encode(_validGpx)),
          ),
        );

        await tester.pumpWidget(GpxLabApp(platformIoPort: port));
        await tester.pumpAndSettle();

        await tester.tap(find.byKey(const Key('speed-dial-fab')));
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const Key('import-source-button')));
        await _settleIsolateWork(tester);

        expect(find.text('Overview'), findsOneWidget);
        expect(find.text('Morning Canal Run'), findsWidgets);
      },
    );

    testWidgets(
      'Import Source File accepts extensionless SAF file via content sniffing',
      (tester) async {
        final port = _PickerFakePort(
          nextPickedFile: PickedSourceFile(
            fileName: 'exported_activity',
            bytes: Uint8List.fromList(utf8.encode(_validGpx)),
          ),
        );

        await tester.pumpWidget(GpxLabApp(platformIoPort: port));
        await tester.pumpAndSettle();

        await tester.tap(find.byKey(const Key('speed-dial-fab')));
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const Key('import-source-button')));
        await _settleIsolateWork(tester);

        expect(find.text('Overview'), findsOneWidget);
        expect(find.text('Morning Canal Run'), findsWidgets);
      },
    );
  });

  group('Multi-file picker extension validation', () {
    testWidgets(
      'Blend Channels rejects unsupported picked file with clear error',
      (tester) async {
        final port = _PickerFakePort(
          nextPickedFiles: [
            PickedSourceFile(
              fileName: 'run.gpx',
              bytes: Uint8List.fromList(utf8.encode(_validGpx)),
            ),
            PickedSourceFile(
              fileName: 'receipt.pdf',
              bytes: Uint8List.fromList(utf8.encode('%PDF-1.4')),
            ),
          ],
        );

        await tester.pumpWidget(GpxLabApp(platformIoPort: port));
        await tester.pumpAndSettle();

        await tester.tap(find.byKey(const Key('speed-dial-fab')));
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const Key('blend-channels-button')));
        await _settleIsolateWork(tester);

        expect(find.byKey(const Key('speed-dial-fab')), findsOneWidget);
        expect(
          find.textContaining('Unsupported file type "receipt.pdf".'),
          findsOneWidget,
        );
      },
    );

    testWidgets(
      'Stitch Parts rejects unsupported picked file with clear error',
      (tester) async {
        final port = _PickerFakePort(
          nextPickedFiles: [
            PickedSourceFile(
              fileName: 'part1.gpx',
              bytes: Uint8List.fromList(utf8.encode(_validGpx)),
            ),
            PickedSourceFile(
              fileName: 'photo.jpg',
              bytes: Uint8List.fromList([0xFF, 0xD8, 0xFF, 0xE0]),
            ),
          ],
        );

        await tester.pumpWidget(GpxLabApp(platformIoPort: port));
        await tester.pumpAndSettle();

        await tester.tap(find.byKey(const Key('speed-dial-fab')));
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const Key('stitch-parts-button')));
        await _settleIsolateWork(tester);

        expect(find.byKey(const Key('speed-dial-fab')), findsOneWidget);
        expect(
          find.textContaining('Unsupported file type "photo.jpg".'),
          findsOneWidget,
        );
      },
    );
  });

  group('DevicePlatformIoPort app preferences persistence', () {
    late Directory tempDir;

    setUp(() async {
      tempDir = await Directory.systemTemp.createTemp('gpx_lab_prefs_test_');
    });

    tearDown(() async {
      if (await tempDir.exists()) {
        await tempDir.delete(recursive: true);
      }
    });

    test('readAppPreferences returns null when file does not exist', () async {
      final port = DevicePlatformIoPort(
        supportDirectoryProvider: () async => tempDir,
      );
      expect(await port.readAppPreferences(), isNull);
    });

    test(
      'writeAppPreferences atomically writes and overwrites app_preferences.json without leaving temp files',
      () async {
        final port = DevicePlatformIoPort(
          supportDirectoryProvider: () async => tempDir,
        );
        const first = AppPreferences(
          unitSystem: UnitSystem.imperial,
          themeMode: AppThemeMode.dark,
          onboardingCompleted: false,
        );
        await port.writeAppPreferences(CoreEngine.encodeAppPreferences(first));

        final rawFirst = await port.readAppPreferences();
        expect(CoreEngine.decodeAppPreferences(rawFirst), first);
        expect(
          File('${tempDir.path}${Platform.pathSeparator}app_preferences.json.tmp')
              .existsSync(),
          isFalse,
        );

        final second = first.copyWith(onboardingCompleted: true);
        await port.writeAppPreferences(CoreEngine.encodeAppPreferences(second));

        final rawSecond = await port.readAppPreferences();
        expect(CoreEngine.decodeAppPreferences(rawSecond), second);
        expect(
          File('${tempDir.path}${Platform.pathSeparator}app_preferences.json.tmp')
              .existsSync(),
          isFalse,
        );
      },
    );

    test(
      'concurrent writeAppPreferences calls succeed with valid JSON and no leftover .tmp files',
      () async {
        final port = DevicePlatformIoPort(
          supportDirectoryProvider: () async => tempDir,
        );
        await Future.wait(
          List.generate(10, (i) {
            final prefs = AppPreferences(
              unitSystem: i.isEven ? UnitSystem.metric : UnitSystem.imperial,
              themeMode: i.isEven ? AppThemeMode.light : AppThemeMode.dark,
              onboardingCompleted: i % 3 == 0,
            );
            return port.writeAppPreferences(
              CoreEngine.encodeAppPreferences(prefs),
            );
          }),
        );

        final raw = await port.readAppPreferences();
        expect(raw, isNotNull);
        final decoded = jsonDecode(raw!);
        expect(decoded, isA<Map<String, dynamic>>());

        final leftoverTmpFiles = tempDir
            .listSync()
            .where((entity) => entity.path.endsWith('.tmp'))
            .toList();
        expect(leftoverTmpFiles, isEmpty);
      },
    );
  });

  group('DevicePlatformIoPort account-scoped Recent Sessions isolation', () {
    late Directory tempDir;

    setUp(() async {
      tempDir = await Directory.systemTemp.createTemp('gpx_lab_sessions_test_');
    });

    tearDown(() async {
      if (await tempDir.exists()) {
        await tempDir.delete(recursive: true);
      }
    });

    test(
      'isolates index.json and cached source files per accountId without leaking across accounts',
      () async {
        final port = DevicePlatformIoPort(
          supportDirectoryProvider: () async => tempDir,
        );
        final bytesA = Uint8List.fromList(utf8.encode('<gpx>A</gpx>'));
        final bytesB = Uint8List.fromList(utf8.encode('<gpx>B</gpx>'));

        await port.writeRecentSessionsIndex(
          '{"sessions":["a"]}',
          accountId: 'user-a',
        );
        await port.writeRecentSessionSourceFile(
          sessionId: 'sess-1',
          storedFileName: '0_a.gpx',
          bytes: bytesA,
          accountId: 'user-a',
        );

        await port.writeRecentSessionsIndex(
          '{"sessions":["b"]}',
          accountId: 'user-b',
        );
        await port.writeRecentSessionSourceFile(
          sessionId: 'sess-1',
          storedFileName: '0_b.gpx',
          bytes: bytesB,
          accountId: 'user-b',
        );

        expect(
          await port.readRecentSessionsIndex(accountId: 'user-a'),
          '{"sessions":["a"]}',
        );
        expect(
          await port.readRecentSessionsIndex(accountId: 'user-b'),
          '{"sessions":["b"]}',
        );
        expect(await port.readRecentSessionsIndex(accountId: 'user-c'), isNull);
        expect(await port.readRecentSessionsIndex(), isNull);

        expect(
          await port.readRecentSessionSourceFile(
            sessionId: 'sess-1',
            storedFileName: '0_a.gpx',
            accountId: 'user-a',
          ),
          bytesA,
        );
        expect(
          await port.readRecentSessionSourceFile(
            sessionId: 'sess-1',
            storedFileName: '0_a.gpx',
            accountId: 'user-b',
          ),
          isNull,
        );

        // Clearing user-a must not delete user-b's index or files.
        await port.clearAllRecentSessionFiles(accountId: 'user-a');
        expect(await port.readRecentSessionsIndex(accountId: 'user-a'), isNull);
        expect(
          await port.readRecentSessionSourceFile(
            sessionId: 'sess-1',
            storedFileName: '0_a.gpx',
            accountId: 'user-a',
          ),
          isNull,
        );
        expect(
          await port.readRecentSessionsIndex(accountId: 'user-b'),
          '{"sessions":["b"]}',
        );
        expect(
          await port.readRecentSessionSourceFile(
            sessionId: 'sess-1',
            storedFileName: '0_b.gpx',
            accountId: 'user-b',
          ),
          bytesB,
        );
      },
    );

    test(
      'clearAllRecentSessionFiles(accountId: null) clears ungated files while preserving per-account directories',
      () async {
        final port = DevicePlatformIoPort(
          supportDirectoryProvider: () async => tempDir,
        );
        await port.writeRecentSessionsIndex('{"sessions":["ungated"]}');
        await port.writeRecentSessionsIndex(
          '{"sessions":["acct"]}',
          accountId: 'user-1',
        );

        await port.clearAllRecentSessionFiles();

        expect(await port.readRecentSessionsIndex(), isNull);
        expect(
          await port.readRecentSessionsIndex(accountId: 'user-1'),
          '{"sessions":["acct"]}',
        );
      },
    );

    test(
      'readRecentSessionsIndex propagates real filesystem read errors instead of returning null',
      () async {
        final port = DevicePlatformIoPort(
          supportDirectoryProvider: () async => tempDir,
        );
        // Write invalid UTF-8 bytes to index.json so File.exists() is true and
        // File.readAsString() throws a real FileSystemException.
        final indexFile = File(
          '${tempDir.path}${Platform.pathSeparator}recent_sessions'
          '${Platform.pathSeparator}index.json',
        );
        await indexFile.parent.create(recursive: true);
        await indexFile.writeAsBytes(const [0xFF, 0xFE, 0xFD]);

        await expectLater(
          port.readRecentSessionsIndex(),
          throwsA(isA<FileSystemException>()),
        );
      },
    );

    test(
      'deleteRecentSessionFiles and clearAllRecentSessionFiles succeed when target does not exist',
      () async {
        final port = DevicePlatformIoPort(
          supportDirectoryProvider: () async => tempDir,
        );
        await port.deleteRecentSessionFiles('missing-session');
        await port.clearAllRecentSessionFiles();
        await port.clearAllRecentSessionFiles(accountId: 'missing-account');
      },
    );

    test(
      'deleteRecentSessionFiles and clearAllRecentSessionFiles propagate FileSystemException on non-missing failure',
      () async {
        final port = DevicePlatformIoPort(
          supportDirectoryProvider: () async => tempDir,
        );
        await port.writeRecentSessionSourceFile(
          sessionId: 'sess-locked',
          storedFileName: '0_run.gpx',
          bytes: Uint8List.fromList(utf8.encode('<gpx/>')),
        );
        final recentRoot = Directory(
          '${tempDir.path}${Platform.pathSeparator}recent_sessions',
        );
        final chmodLock = Process.runSync('chmod', ['555', recentRoot.path]);
        expect(chmodLock.exitCode, 0);
        addTearDown(() {
          Process.runSync('chmod', ['755', recentRoot.path]);
        });

        await expectLater(
          port.deleteRecentSessionFiles('sess-locked'),
          throwsA(isA<FileSystemException>()),
        );
        await expectLater(
          port.clearAllRecentSessionFiles(),
          throwsA(isA<FileSystemException>()),
        );
      },
      skip: Platform.isWindows,
    );

    test(
      'consumeInitialIncomingSources returns null when native handoff times out',
      () async {
        const channel = MethodChannel('com.gabiuz.gpx_lab/incoming_files');
        final stalled = Completer<dynamic>();
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(channel, (call) async {
          if (call.method == 'getInitialIncomingSources') {
            return stalled.future;
          }
          return null;
        });
        addTearDown(() {
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
              .setMockMethodCallHandler(channel, null);
        });

        const port = DevicePlatformIoPort(
          incomingInitialTimeout: Duration(milliseconds: 30),
        );
        final batch = await port.consumeInitialIncomingSources();
        expect(batch, isNull);
      },
    );
  });

  group('sticker image I/O', () {
    const stickerChannel = MethodChannel('com.gabiuz.gpx_lab/sticker_image');

    setUp(() {
      TestWidgetsFlutterBinding.ensureInitialized();
    });

    tearDown(() {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(stickerChannel, null);
    });

    test('sanitizeImageFileName strips traversal, ensures .png suffix, and falls back on empty input', () {
      expect(
        DevicePlatformIoPort.sanitizeImageFileName('../evil'),
        'evil.png',
      );
      expect(
        DevicePlatformIoPort.sanitizeImageFileName('../../evil/dir\\my sticker'),
        'my sticker.png',
      );
      expect(
        DevicePlatformIoPort.sanitizeImageFileName('sticker.png'),
        'sticker.png',
      );
      expect(
        DevicePlatformIoPort.sanitizeImageFileName('sticker.PNG'),
        'sticker.png',
      );
      expect(
        DevicePlatformIoPort.sanitizeImageFileName('../..'),
        'gpx_lab_sticker.png',
      );
      expect(
        DevicePlatformIoPort.sanitizeImageFileName(''),
        'gpx_lab_sticker.png',
      );
      expect(
        DevicePlatformIoPort.sanitizeImageFileName('   '),
        'gpx_lab_sticker.png',
      );
    });

    test('saveImageToGallery sends sanitized fileName and pngBytes and maps statuses', () async {
      final pngBytes = Uint8List.fromList([137, 80, 78, 71, 13, 10, 26, 10]);
      final recordedArgs = <Map<Object?, Object?>>[];
      var response = 'saved';

      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(stickerChannel, (call) async {
        expect(call.method, 'saveImageToGallery');
        recordedArgs.add(call.arguments as Map<Object?, Object?>);
        return response;
      });

      const port = DevicePlatformIoPort();
      final saved = await port.saveImageToGallery(
        fileName: '../morning_run',
        pngBytes: pngBytes,
      );
      expect(saved.status, ImageSaveStatus.saved);
      expect(saved.isSuccess, isTrue);
      expect(recordedArgs.single['fileName'], 'morning_run.png');
      expect(recordedArgs.single['pngBytes'], pngBytes);

      response = 'permission_denied';
      final denied = await port.saveImageToGallery(
        fileName: 'morning_run.png',
        pngBytes: pngBytes,
      );
      expect(denied.status, ImageSaveStatus.permissionDenied);
      expect(denied.isSuccess, isFalse);

      response = 'unexpected_value';
      final unexpected = await port.saveImageToGallery(
        fileName: 'morning_run.png',
        pngBytes: pngBytes,
      );
      expect(unexpected.status, ImageSaveStatus.failed);
      expect(unexpected.isSuccess, isFalse);
    });

    test('saveImageToGallery maps MissingPluginException, PlatformException, and TimeoutException cleanly', () async {
      final pngBytes = Uint8List.fromList([1, 2, 3, 4]);

      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(stickerChannel, (_) async {
        throw MissingPluginException('missing');
      });
      const port = DevicePlatformIoPort(
        imageChannelTimeout: Duration(milliseconds: 25),
      );
      final unavailable = await port.saveImageToGallery(
        fileName: 'sticker.png',
        pngBytes: pngBytes,
      );
      expect(unavailable.status, ImageSaveStatus.unavailable);
      expect(unavailable.isSuccess, isFalse);

      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(stickerChannel, (_) async {
        throw PlatformException(code: 'SAVE_ERR', message: 'disk full');
      });
      final platformFailed = await port.saveImageToGallery(
        fileName: 'sticker.png',
        pngBytes: pngBytes,
      );
      expect(platformFailed.status, ImageSaveStatus.failed);
      expect(platformFailed.message, 'disk full');
      expect(platformFailed.isSuccess, isFalse);

      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(stickerChannel, (_) {
        return Completer<Object?>().future;
      });
      final timedOut = await port.saveImageToGallery(
        fileName: 'sticker.png',
        pngBytes: pngBytes,
      );
      expect(timedOut.status, ImageSaveStatus.failed);
      expect(timedOut.isSuccess, isFalse);
    });

    test('copyImageToClipboard sends sanitized fileName and pngBytes and handles errors', () async {
      final pngBytes = Uint8List.fromList([137, 80, 78, 71]);
      Map<Object?, Object?>? recordedArgs;

      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(stickerChannel, (call) async {
        expect(call.method, 'copyImageToClipboard');
        recordedArgs = call.arguments as Map<Object?, Object?>;
        return true;
      });

      const port = DevicePlatformIoPort(
        imageChannelTimeout: Duration(milliseconds: 25),
      );
      final ok = await port.copyImageToClipboard(
        fileName: '../evil',
        pngBytes: pngBytes,
      );
      expect(ok.copied, isTrue);
      expect(recordedArgs?['fileName'], 'evil.png');
      expect(recordedArgs?['pngBytes'], pngBytes);

      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(stickerChannel, (_) async {
        throw MissingPluginException('missing');
      });
      final missing = await port.copyImageToClipboard(
        fileName: 'sticker.png',
        pngBytes: pngBytes,
      );
      expect(missing.copied, isFalse);

      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(stickerChannel, (_) async {
        throw PlatformException(code: 'CLIP_ERR', message: 'clipboard locked');
      });
      final failed = await port.copyImageToClipboard(
        fileName: 'sticker.png',
        pngBytes: pngBytes,
      );
      expect(failed.copied, isFalse);
      expect(failed.message, 'clipboard locked');

      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(stickerChannel, (_) {
        return Completer<Object?>().future;
      });
      final timedOut = await port.copyImageToClipboard(
        fileName: 'sticker.png',
        pngBytes: pngBytes,
      );
      expect(timedOut.copied, isFalse);
    });

    test('shareImageFile writes sanitized .png to temp dir and resolves image/png MIME type', () async {
      final tempDir = await Directory.systemTemp.createTemp(
        'gpx_lab_sticker_share_test_',
      );
      addTearDown(() async {
        if (await tempDir.exists()) {
          await tempDir.delete(recursive: true);
        }
      });

      final pngBytes = Uint8List.fromList([137, 80, 78, 71, 1, 2, 3]);
      ShareParams? captured;
      final port = DevicePlatformIoPort(
        temporaryDirectoryProvider: () async => tempDir,
        shareHandler: (params) async {
          captured = params;
        },
      );

      await port.shareImageFile(
        fileName: '../../evil/morning_sticker',
        pngBytes: pngBytes,
      );

      expect(captured, isNotNull);
      expect(captured!.subject, 'morning_sticker.png');
      expect(captured!.files, hasLength(1));
      final sharedFile = captured!.files!.single;
      expect(sharedFile.mimeType, 'image/png');
      expect(
        sharedFile.path,
        '${tempDir.path}${Platform.pathSeparator}morning_sticker.png',
      );
      expect(File(sharedFile.path).readAsBytesSync(), pngBytes);
    });
  });
}

class _PickerFakePort
    with InMemoryRecentSessionsPortMixin, NoOpStickerImagePortMixin
    implements PlatformIoPort {
  _PickerFakePort({
    this.nextPickedFile,
    this.nextPickedFiles = const [],
  });

  PickedSourceFile? nextPickedFile;
  List<PickedSourceFile> nextPickedFiles;

  @override
  Future<PickedSourceFile?> pickSourceFile() async => nextPickedFile;

  @override
  Future<List<PickedSourceFile>> pickMultipleSourceFiles() async =>
      nextPickedFiles;

  @override
  Future<bool> saveExportFile({
    required String suggestedFileName,
    required Uint8List bytes,
  }) async =>
      true;

  @override
  Future<void> shareExportFile({
    required String fileName,
    required Uint8List bytes,
  }) async {}

  @override
  Future<bool> isMapTilesAvailable() async => false;

  @override
  Future<void> copyToClipboard(String text) async {}

  @override
  Future<bool> launchExternalUrl(Uri url) async => true;

  @override
  Future<IncomingSourceBatch?> consumeInitialIncomingSources() async => null;

  @override
  Stream<IncomingSourceBatch> get incomingSourceBatches => const Stream.empty();
}

Future<void> _settleIsolateWork(WidgetTester tester) async {
  await tester.pump();
  await tester.runAsync(
    () => Future<void>.delayed(const Duration(milliseconds: 150)),
  );
  await tester.pumpAndSettle();
}

const _validGpx = '''<?xml version="1.0" encoding="UTF-8"?>
<gpx version="1.1" creator="GPX Lab"
  xmlns="http://www.topografix.com/GPX/1/1">
  <trk>
    <name>Morning Canal Run</name>
    <type>running</type>
    <trkseg>
      <trkpt lat="14.600000" lon="120.984000">
        <ele>10.0</ele>
        <time>2026-11-20T06:00:00Z</time>
      </trkpt>
      <trkpt lat="14.601000" lon="120.984000">
        <ele>12.0</ele>
        <time>2026-11-20T06:10:00Z</time>
      </trkpt>
    </trkseg>
  </trk>
</gpx>''';
