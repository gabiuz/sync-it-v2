import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

void main() {
  group('Android security and reliability contracts', () {
    const manifestPath = 'android/app/src/main/AndroidManifest.xml';
    const backupRulesPath = 'android/app/src/main/res/xml/backup_rules.xml';
    const dataExtractionRulesPath =
        'android/app/src/main/res/xml/data_extraction_rules.xml';
    const mainActivityPath =
        'android/app/src/main/kotlin/com/gabiuz/gpx_lab/MainActivity.kt';
    const healthBridgePath =
        'android/app/src/main/kotlin/com/gabiuz/gpx_lab/HealthConnectBridge.kt';

    test(
      'AndroidManifest disables Auto Backup and references backup XML rules',
      () {
        final manifest = File(manifestPath).readAsStringSync();
        expect(manifest, contains('android:allowBackup="false"'));
        expect(
          manifest,
          contains('android:fullBackupContent="@xml/backup_rules"'),
        );
        expect(
          manifest,
          contains('android:dataExtractionRules="@xml/data_extraction_rules"'),
        );

        final backupFile = File(backupRulesPath);
        expect(
          backupFile.existsSync(),
          isTrue,
          reason: '$backupRulesPath must exist',
        );
        final backupXml = backupFile.readAsStringSync();
        expect(backupXml, contains('<full-backup-content>'));
        for (final domain in const [
          'root',
          'file',
          'database',
          'sharedpref',
          'external',
        ]) {
          expect(
            backupXml,
            matches(RegExp('<exclude\\s+[^>]*domain="$domain"')),
            reason: 'backup_rules.xml must exclude $domain',
          );
        }

        final extractionFile = File(dataExtractionRulesPath);
        expect(
          extractionFile.existsSync(),
          isTrue,
          reason: '$dataExtractionRulesPath must exist',
        );
        final extractionXml = extractionFile.readAsStringSync();
        expect(extractionXml, contains('<data-extraction-rules>'));

        final cloudBackupMatch = RegExp(
          r'<cloud-backup>([\s\S]*?)</cloud-backup>',
        ).firstMatch(extractionXml);
        final deviceTransferMatch = RegExp(
          r'<device-transfer>([\s\S]*?)</device-transfer>',
        ).firstMatch(extractionXml);
        expect(cloudBackupMatch, isNotNull);
        expect(deviceTransferMatch, isNotNull);

        for (final section in [
          cloudBackupMatch!.group(1)!,
          deviceTransferMatch!.group(1)!,
        ]) {
          for (final domain in const [
            'root',
            'file',
            'database',
            'sharedpref',
            'external',
          ]) {
            expect(
              section,
              matches(RegExp('<exclude\\s+[^>]*domain="$domain"')),
              reason: 'data_extraction_rules.xml section must exclude $domain',
            );
          }
        }
      },
    );

    test(
      'MainActivity enforces batch byte cap, canonical private-file isolation, read timeouts, and batch merging',
      () {
        final source = File(mainActivityPath).readAsStringSync();

        // Uniform 100 MB aggregate batch cap.
        expect(source, contains('MAX_BATCH_BYTES = 100 * 1024 * 1024'));

        // Canonical path check against app-private directories for file:// URIs.
        expect(source, contains('isBlockedPrivateFileUri'));
        expect(source, contains('canonicalPath'));
        expect(source, contains('dataDir'));
        expect(source, contains('filesDir'));
        expect(source, contains('cacheDir'));
        expect(source, contains('externalCacheDir'));
        expect(source, contains('getExternalFilesDir'));

        // Both enqueueInitialIntent and onNewIntent wrap extraction with INCOMING_READ_TIMEOUT_MS.
        final onNewIntentSection = _extractKotlinMethod(source, 'onNewIntent');
        final enqueueInitialSection = _extractKotlinMethod(
          source,
          'enqueueInitialIntent',
        );
        expect(
          onNewIntentSection,
          contains('withTimeoutOrNull(INCOMING_READ_TIMEOUT_MS)'),
        );
        expect(
          enqueueInitialSection,
          contains('withTimeoutOrNull(INCOMING_READ_TIMEOUT_MS)'),
        );

        // Bounded read checks coroutine cancellation so timeouts close streams promptly.
        final readBytesSection = _extractKotlinMethod(
          source,
          'readBytesBounded',
        );
        expect(readBytesSection, contains('ensureActive()'));

        // Cold-start pending batches are merged rather than overwritten.
        expect(source, contains('fun mergeBatches('));
        expect(
          RegExp(r'mergeBatches\(').allMatches(source).length,
          greaterThanOrEqualTo(2),
        );
      },
    );

    test(
      'HealthConnectBridge guards overlapping permission requests and resolves pending result in dispose',
      () {
        final source = File(healthBridgePath).readAsStringSync();

        expect(source, contains('permissionRequestInFlight'));
        final requestPermsSection = _extractKotlinMethod(
          source,
          'handleRequestPermissions',
        );
        expect(requestPermsSection, contains('if (permissionRequestInFlight)'));
        expect(requestPermsSection, contains('PERMISSION_IN_PROGRESS'));
        expect(requestPermsSection, contains('permissionRequestInFlight = true'));

        final disposeSection = _extractKotlinMethod(source, 'dispose');
        expect(disposeSection, contains('pendingPermissionResult'));
        expect(disposeSection, contains('permissionRequestInFlight = false'));
        expect(disposeSection, contains('success("denied")'));
      },
    );
  });

  group('iOS security and reliability contracts', () {
    const appDelegatePath = 'ios/Runner/AppDelegate.swift';
    const sceneDelegatePath = 'ios/Runner/SceneDelegate.swift';

    test(
      'AppDelegate filters non-file URLs, delegates non-file URLs to super, caps batch bytes, and guards post-timeout HealthKit queries',
      () {
        final source = File(appDelegatePath).readAsStringSync();

        // Uniform 100 MB aggregate batch cap in IncomingFilesCoordinator.
        final coordinatorSection = _extractSwiftBlock(
          source,
          'final class IncomingFilesCoordinator',
        );
        expect(
          coordinatorSection,
          contains('maxBatchBytes = 100 * 1024 * 1024'),
        );
        final extractBatchSection = _extractSwiftMethod(
          coordinatorSection,
          'extractBatch',
        );
        final mergeInitialBatchSection = _extractSwiftMethod(
          coordinatorSection,
          'mergeInitialBatch',
        );
        expect(extractBatchSection, contains('maxBatchBytes'));
        expect(mergeInitialBatchSection, contains('maxBatchBytes'));

        // AppDelegate checks url.isFileURL in both launch and open URL handlers,
        // and delegates non-file URLs to super.application(app, open: url, options: options).
        final appDelegateSection = _extractSwiftBlock(
          source,
          'class AppDelegate:',
        );
        final didFinishLaunchingSection = _extractSwiftMethodBySignature(
          appDelegateSection,
          'didFinishLaunchingWithOptions',
        );
        final openUrlSection = _extractSwiftMethodBySignature(
          appDelegateSection,
          'open url: URL',
        );
        expect(didFinishLaunchingSection, contains('url.isFileURL'));
        expect(openUrlSection, contains('url.isFileURL'));
        expect(
          openUrlSection,
          contains('super.application(app, open: url, options: options)'),
        );

        // HealthKitBridge executeTracked guards didFinish under stateLock before executing queries.
        final workoutPayloadSection = _extractSwiftMethod(
          source,
          'handleReadWorkoutPayload',
        );
        final biometricsSection = _extractSwiftMethod(
          source,
          'handleReadBiometrics',
        );
        for (final methodSection in [workoutPayloadSection, biometricsSection]) {
          final executeTrackedSection = _extractSwiftMethod(
            methodSection,
            'executeTracked',
          );
          expect(executeTrackedSection, isNotEmpty);
          expect(executeTrackedSection, contains('stateLock.lock()'));
          expect(executeTrackedSection, contains('if didFinish'));
          expect(executeTrackedSection, contains('stateLock.unlock()'));
          final didFinishIndex = executeTrackedSection.indexOf('if didFinish');
          final executeIndex = executeTrackedSection.indexOf(
            'healthStore.execute(query)',
          );
          expect(didFinishIndex, greaterThanOrEqualTo(0));
          expect(executeIndex, greaterThan(didFinishIndex));
        }
      },
    );

    test(
      'SceneDelegate filters urlContexts with isFileURL before forwarding to IncomingFilesCoordinator',
      () {
        final source = File(sceneDelegatePath).readAsStringSync();

        final willConnectSection = _extractSwiftMethodBySignature(
          source,
          'willConnectTo session: UISceneSession',
        );
        final openContextsSection = _extractSwiftMethodBySignature(
          source,
          'openURLContexts URLContexts: Set<UIOpenURLContext>',
        );

        expect(willConnectSection, contains('isFileURL'));
        expect(
          willConnectSection.indexOf('isFileURL'),
          lessThan(willConnectSection.indexOf('handleIncomingUrls')),
        );

        expect(openContextsSection, contains('isFileURL'));
        expect(
          openContextsSection.indexOf('isFileURL'),
          lessThan(openContextsSection.indexOf('handleIncomingUrls')),
        );
      },
    );
  });

  group('CI workflow security and reliability contracts', () {
    const workflowPath = '.github/workflows/build-apk.yml';

    test(
      'build-apk workflow declares timeout-minutes under jobs.build-apk and omits FIREBASE_IOS_API_KEY',
      () {
        final source = File(workflowPath).readAsStringSync();

        final buildApkJobMatch = RegExp(
          r'^\s{2}build-apk:\s*$([\s\S]*?)(?=^\s{2}[a-zA-Z0-9_-]+:\s*$|\z)',
          multiLine: true,
        ).firstMatch(source);
        expect(buildApkJobMatch, isNotNull);
        final buildApkJobBody = buildApkJobMatch!.group(1)!;
        expect(
          buildApkJobBody,
          matches(RegExp(r'^\s{4}timeout-minutes:\s*\d+', multiLine: true)),
        );

        expect(source, isNot(contains('FIREBASE_IOS_API_KEY')));
      },
    );
  });
}

String _extractBraceBlock(String source, int start) {
  final braceStart = source.indexOf('{', start);
  if (braceStart < 0) return '';
  var depth = 0;
  for (var i = braceStart; i < source.length; i++) {
    final ch = source[i];
    if (ch == '{') {
      depth++;
    } else if (ch == '}') {
      depth--;
      if (depth == 0) {
        return source.substring(start, i + 1);
      }
    }
  }
  return source.substring(start);
}

String _extractKotlinMethod(String source, String methodName) {
  final start = source.indexOf('fun $methodName(');
  if (start < 0) return '';
  return _extractBraceBlock(source, start);
}

String _extractSwiftBlock(String source, String anchor) {
  final start = source.indexOf(anchor);
  if (start < 0) return '';
  return _extractBraceBlock(source, start);
}

String _extractSwiftMethod(String source, String methodName) {
  final start = source.indexOf('func $methodName(');
  if (start < 0) return '';
  return _extractBraceBlock(source, start);
}

String _extractSwiftMethodBySignature(String source, String signatureSnippet) {
  final snippetIndex = source.indexOf(signatureSnippet);
  if (snippetIndex < 0) return '';
  final funcStart = source.lastIndexOf('func ', snippetIndex);
  if (funcStart < 0) return '';
  return _extractBraceBlock(source, funcStart);
}
