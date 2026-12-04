import 'dart:convert';
import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gpx_lab/app/gpx_lab_app.dart';
import 'package:gpx_lab/core/core_engine.dart';
import 'package:gpx_lab/port/device_platform_io_port.dart';
import 'package:gpx_lab/port/platform_io_port.dart';

import '../app/test_helpers.dart';

base class _FakePlatformFile extends PlatformFile {
  _FakePlatformFile({
    required this.name,
    required this.bytes,
  }) : uri = Uri.file('/tmp/$name');

  @override
  final String name;

  final Uint8List bytes;

  @override
  final Uri uri;

  @override
  Never get xFile => throw UnimplementedError();

  @override
  int? lengthSync() => bytes.length;

  @override
  Future<int?> length() async => bytes.length;

  @override
  Future<Uint8List> readAsBytes() async => bytes;

  @override
  Stream<Uint8List> readAsByteStream() => Stream.value(bytes);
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
  });
}

class _PickerFakePort
    with InMemoryRecentSessionsPortMixin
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
