import 'dart:io';

import 'package:firebase_data_connect/firebase_data_connect.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gpx_lab/dataconnect_generated/default.dart';

/// Strips GraphQL `#` line comments outside of quoted strings.
String _stripGraphQlComments(String source) {
  final buffer = StringBuffer();
  var inString = false;
  var escaped = false;
  var inComment = false;

  for (var i = 0; i < source.length; i++) {
    final ch = source[i];
    if (inComment) {
      if (ch == '\n') {
        inComment = false;
        buffer.write(ch);
      }
      continue;
    }

    if (inString) {
      buffer.write(ch);
      if (escaped) {
        escaped = false;
      } else if (ch == r'\') {
        escaped = true;
      } else if (ch == '"') {
        inString = false;
      }
      continue;
    }

    if (ch == '"') {
      inString = true;
      buffer.write(ch);
    } else if (ch == '#') {
      inComment = true;
    } else {
      buffer.write(ch);
    }
  }

  return buffer.toString();
}

class _ParsedMutation {
  const _ParsedMutation({
    required this.name,
    required this.header,
    required this.body,
  });

  final String name;
  final String header;
  final String body;
}

/// Extracts every `mutation <Name>(...) ... { ... }` block from comment-stripped GraphQL.
List<_ParsedMutation> _extractMutations(String commentStrippedSource) {
  final mutations = <_ParsedMutation>[];
  final headerPattern = RegExp(r'\bmutation\s+([A-Za-z_][A-Za-z0-9_]*)\b');

  var searchOffset = 0;
  while (searchOffset < commentStrippedSource.length) {
    final match = headerPattern.firstMatch(
      commentStrippedSource.substring(searchOffset),
    );
    if (match == null) break;

    final start = searchOffset + match.start;
    final name = match.group(1)!;

    // Find the opening `{` of the mutation selection set (outside strings and parens).
    var parenDepth = 0;
    var inString = false;
    var escaped = false;
    var openBrace = -1;
    for (var i = searchOffset + match.end; i < commentStrippedSource.length; i++) {
      final ch = commentStrippedSource[i];
      if (inString) {
        if (escaped) {
          escaped = false;
        } else if (ch == r'\') {
          escaped = true;
        } else if (ch == '"') {
          inString = false;
        }
        continue;
      }
      if (ch == '"') {
        inString = true;
      } else if (ch == '(') {
        parenDepth++;
      } else if (ch == ')') {
        parenDepth--;
      } else if (ch == '{' && parenDepth == 0) {
        openBrace = i;
        break;
      }
    }

    if (openBrace < 0) break;

    // Balance braces to find the matching closing `}` of the mutation block.
    var braceDepth = 0;
    inString = false;
    escaped = false;
    var closeBrace = -1;
    for (var i = openBrace; i < commentStrippedSource.length; i++) {
      final ch = commentStrippedSource[i];
      if (inString) {
        if (escaped) {
          escaped = false;
        } else if (ch == r'\') {
          escaped = true;
        } else if (ch == '"') {
          inString = false;
        }
        continue;
      }
      if (ch == '"') {
        inString = true;
      } else if (ch == '{') {
        braceDepth++;
      } else if (ch == '}') {
        braceDepth--;
        if (braceDepth == 0) {
          closeBrace = i;
          break;
        }
      }
    }

    if (closeBrace < 0) break;

    mutations.add(
      _ParsedMutation(
        name: name,
        header: commentStrippedSource.substring(start, openBrace),
        body: commentStrippedSource.substring(openBrace, closeBrace + 1),
      ),
    );
    searchOffset = closeBrace + 1;
  }

  return mutations;
}

/// Splits a CEL expression on a top-level binary operator (outside parentheses and strings).
List<String> _splitTopLevel(String expr, String operator) {
  final parts = <String>[];
  var parenDepth = 0;
  var inString = false;
  var escaped = false;
  var segmentStart = 0;

  for (var i = 0; i < expr.length; i++) {
    final ch = expr[i];
    if (inString) {
      if (escaped) {
        escaped = false;
      } else if (ch == r'\') {
        escaped = true;
      } else if (ch == '"') {
        inString = false;
      }
      continue;
    }
    if (ch == '"') {
      inString = true;
    } else if (ch == '(') {
      parenDepth++;
    } else if (ch == ')') {
      parenDepth--;
    } else if (parenDepth == 0 &&
        i + operator.length <= expr.length &&
        expr.substring(i, i + operator.length) == operator) {
      parts.add(expr.substring(segmentStart, i).trim());
      i += operator.length - 1;
      segmentStart = i + 1;
    }
  }
  parts.add(expr.substring(segmentStart).trim());
  return parts;
}

/// Validates every mutation block in [rawSource] against GPX Lab's Data Connect security contract.
/// Returns a list of violations (empty when valid).
List<String> _validateMutationsSecurity(String rawSource) {
  final violations = <String>[];
  final stripped = _stripGraphQlComments(rawSource);
  final mutations = _extractMutations(stripped);

  if (mutations.isEmpty) {
    violations.add('No mutation blocks found.');
    return violations;
  }

  final authDirectivePattern = RegExp(
    r'@auth\s*\(\s*expr\s*:\s*"((?:[^"\\]|\\.)*)"\s*\)',
    dotAll: true,
  );

  for (final mutation in mutations) {
    final fullBlock = '${mutation.header}${mutation.body}';
    if (fullBlock.contains(r'$email')) {
      violations.add(
        'Mutation ${mutation.name} must never declare or use client-supplied \$email.',
      );
    }

    final authMatch = authDirectivePattern.firstMatch(mutation.header);
    if (authMatch == null) {
      violations.add(
        'Mutation ${mutation.name} is missing a valid @auth(expr: "...") directive.',
      );
    } else {
      final expr = authMatch.group(1)!;
      final topLevelOrParts = _splitTopLevel(expr, '||');
      if (topLevelOrParts.length > 1) {
        violations.add(
          'Mutation ${mutation.name} @auth expr must not use top-level || (found: $expr).',
        );
      }

      final topLevelAndClauses = _splitTopLevel(expr, '&&')
          .map((c) => c.replaceAll(RegExp(r'\s+'), ' ').trim())
          .toList();

      if (!topLevelAndClauses.contains('auth != null')) {
        violations.add(
          'Mutation ${mutation.name} @auth expr must require top-level `auth != null` joined with &&.',
        );
      }
      if (!topLevelAndClauses.contains('auth.token.email_verified == true')) {
        violations.add(
          'Mutation ${mutation.name} @auth expr must require top-level `auth.token.email_verified == true` joined with &&.',
        );
      }
      if (!expr.contains('size(vars.displayName) <= 100')) {
        violations.add(
          'Mutation ${mutation.name} @auth expr must bound `size(vars.displayName) <= 100`.',
        );
      }
    }

    if (!mutation.body.contains('uid_expr: "auth.uid"')) {
      violations.add(
        'Mutation ${mutation.name} must derive uid_expr: "auth.uid".',
      );
    }
    if (!mutation.body.contains('email_expr: "auth.token.email"')) {
      violations.add(
        'Mutation ${mutation.name} must derive email_expr: "auth.token.email".',
      );
    }
  }

  return violations;
}

void main() {
  group('Data Connect UpsertCurrentUser security contract', () {
    test(
      'mutations.gql structurally validates every mutation after stripping # comments',
      () {
        final mutationsFile = File('dataconnect/connector/mutations.gql');
        expect(mutationsFile.existsSync(), isTrue);
        final source = mutationsFile.readAsStringSync();

        final mutations = _extractMutations(_stripGraphQlComments(source));
        expect(mutations, isNotEmpty);

        final violations = _validateMutationsSecurity(source);
        expect(violations, isEmpty, reason: violations.join('\n'));
      },
    );

    test(
      'validator self-test rejects commented-out @auth, || bypass, and client-supplied \$email',
      () {
        const commentedOutAuthFixture = r'''
mutation UpsertCurrentUser($displayName: String)
  # @auth(expr: "auth != null && auth.token.email_verified == true && (!has(vars.displayName) || vars.displayName == null || size(vars.displayName) <= 100)")
{
  user_upsert(
    data: {
      uid_expr: "auth.uid"
      email_expr: "auth.token.email"
      displayName: $displayName
    }
  )
}
''';
        expect(
          _validateMutationsSecurity(commentedOutAuthFixture),
          isNotEmpty,
          reason: 'Commented-out @auth must fail validation.',
        );

        const orBypassFixture = r'''
mutation UpsertCurrentUser($displayName: String)
  @auth(
    expr: "auth != null || auth.token.email_verified == true && (!has(vars.displayName) || vars.displayName == null || size(vars.displayName) <= 100)"
  ) {
  user_upsert(
    data: {
      uid_expr: "auth.uid"
      email_expr: "auth.token.email"
      displayName: $displayName
    }
  )
}
''';
        expect(
          _validateMutationsSecurity(orBypassFixture),
          isNotEmpty,
          reason: '||-weakened @auth must fail validation.',
        );

        const trailingOrTrueBypassFixture = r'''
mutation UpsertCurrentUser($displayName: String)
  @auth(
    expr: "auth != null && auth.token.email_verified == true && (!has(vars.displayName) || vars.displayName == null || size(vars.displayName) <= 100) || true"
  ) {
  user_upsert(
    data: {
      uid_expr: "auth.uid"
      email_expr: "auth.token.email"
      displayName: $displayName
    }
  )
}
''';
        expect(
          _validateMutationsSecurity(trailingOrTrueBypassFixture),
          isNotEmpty,
          reason: 'Top-level || true bypass must fail validation.',
        );

        const clientEmailFixture = r'''
mutation UpsertCurrentUser($displayName: String, $email: String)
  @auth(
    expr: "auth != null && auth.token.email_verified == true && (!has(vars.displayName) || vars.displayName == null || size(vars.displayName) <= 100)"
  ) {
  user_upsert(
    data: {
      uid_expr: "auth.uid"
      email_expr: "auth.token.email"
      displayName: $displayName
    }
  )
}
''';
        expect(
          _validateMutationsSecurity(clientEmailFixture),
          isNotEmpty,
          reason: 'Client-supplied \$email must fail validation.',
        );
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
