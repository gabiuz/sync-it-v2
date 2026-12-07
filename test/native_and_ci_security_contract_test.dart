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
}

String _extractKotlinMethod(String source, String methodName) {
  final start = source.indexOf('fun $methodName(');
  if (start < 0) return '';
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
