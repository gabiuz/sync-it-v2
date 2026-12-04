import 'dart:io';

import 'package:firebase_data_connect/firebase_data_connect.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gpx_lab/dataconnect_generated/default.dart';

void main() {
  group('Data Connect UpsertCurrentUser security contract', () {
    test(
      'mutations.gql derives email from auth.token.email, requires verified email, and bounds displayName length',
      () {
        final mutationsFile = File('dataconnect/connector/mutations.gql');
        expect(mutationsFile.existsSync(), isTrue);
        final source = mutationsFile.readAsStringSync();

        // Must never accept client-supplied $email variable.
        expect(source, isNot(contains(r'$email')));
        expect(source, contains('email_expr: "auth.token.email"'));
        expect(source, contains('uid_expr: "auth.uid"'));

        // Must require authenticated user with verified email and bounded displayName.
        expect(source, contains('auth.token.email_verified == true'));
        expect(source, contains('size(vars.displayName) <= 100'));
      },
    );

    test(
      'generated UpsertCurrentUserVariables omits client-supplied email field',
      () {
        final displayName = Optional<String>.optional(
          nativeFromJson,
          nativeToJson,
        )..value = 'Alex Runner';
        final vars = UpsertCurrentUserVariables(displayName: displayName);
        final json = vars.toJson();

        expect(json, equals({'displayName': 'Alex Runner'}));
        expect(json.containsKey('email'), isFalse);
      },
    );
  });
}
