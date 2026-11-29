import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// Structural tests for the Firestore + Storage rules fixes from the security
/// audit at 5073d81.
///
/// The repo has NO `@firebase/rules-unit-testing` / emulator harness (see
/// `firestore_rules_seeding_test.dart` and the AGENTS.md environment notes),
/// so — exactly like the existing rules suites — these tests encode the rule
/// CONTRACT by parsing the `.rules` files and asserting the allow clauses.
///
/// Covered findings:
///   • H3 — Veld `stockHistory` (per-camp + farm mirror) and per-camp
///     `rainfall` subcollections were MISSING and therefore default-denied,
///     breaking the live Veld screens. They now follow the stock / plantedAreas
///     pattern: owner read/write, allowed-hunter read only, no hunter write.
///   • H1/H2 — `users/{userId}` was readable by ANY signed-in user and
///     listable in full. Reads are now owner + admin only; the global list was
///     removed. Location (lat/lng) moved to the owner-only private document.
///   • S7 — `permit_signatures/**` writes were open to any authenticated user;
///     now only the owning outfitter (verified against the permit document via
///     the Storage cross-service `firestore.get()`) or an admin may write.
void main() {
  final firestore = _load('firestore.rules');
  final storage = _load('storage.rules');

  // ── H3 — Veld stockHistory + rainfall subcollections ────────────────────
  group('H3 — Veld stockHistory + rainfall rules exist and are scoped', () {
    test('per-camp stockHistory: owner read/write + allowed-hunter read only',
        () {
      final block = _matchBlock(
        firestore,
        'match /users/{outfitterUid}/farms/{farmId}/veldCamps/{campId}/'
        'stockHistory/{movementId}',
      );
      // Owner full access.
      expect(block, contains('isVeldOwner(outfitterUid)'));
      expect(block, contains('allow delete: if isVeldOwner(outfitterUid);'));
      // Hunter read via the camp allow-list.
      expect(
        block,
        contains('|| isAllowedCamper(outfitterUid, farmId, campId)'),
      );
      // NO hunter write: the create/update grant is owner-only.
      expect(
        block,
        contains('allow create, update: if isVeldOwner(outfitterUid)'),
      );
      // Transfers write the SAME payload (primary campId) into every affected
      // camp's history, so campId must NOT be enforced (would break moved_in /
      // moved_out); the farm scope is.
      expect(block, isNot(contains('request.resource.data.campId == campId')));
      expect(block, contains('request.resource.data.farmId == farmId'));
    });

    test('farm-level stockHistory mirror: owner-only', () {
      final block = _matchBlock(
        firestore,
        'match /users/{outfitterUid}/farms/{farmId}/stockHistory/{movementId}',
      );
      expect(block, contains('allow read: if isVeldOwner(outfitterUid);'));
      expect(
        block,
        contains('allow create, update: if isVeldOwner(outfitterUid)'),
      );
      expect(block, contains('request.resource.data.farmId == farmId'));
      // No hunter clause on the farm mirror (no camp in the path).
      expect(block, isNot(contains('isAllowedCamper')));
    });

    test('per-camp rainfall: owner read/write + allowed-hunter read only', () {
      final block = _matchBlock(
        firestore,
        'match /users/{outfitterUid}/farms/{farmId}/veldCamps/{campId}/'
        'rainfall/{month}',
      );
      expect(block, contains('isVeldOwner(outfitterUid)'));
      expect(
        block,
        contains('|| isAllowedCamper(outfitterUid, farmId, campId)'),
      );
      expect(
        block,
        contains('allow create, update: if isVeldOwner(outfitterUid)'),
      );
      // A rainfall row is per-camp, so both scope guards apply.
      expect(block, contains('request.resource.data.campId == campId'));
      expect(block, contains('request.resource.data.farmId == farmId'));
    });

    test('no bare isSignedIn() read/write survives in any new veld block', () {
      for (final header in const [
        'match /users/{outfitterUid}/farms/{farmId}/veldCamps/{campId}/'
            'stockHistory/{movementId}',
        'match /users/{outfitterUid}/farms/{farmId}/stockHistory/{movementId}',
        'match /users/{outfitterUid}/farms/{farmId}/veldCamps/{campId}/'
            'rainfall/{month}',
      ]) {
        final block = _matchBlock(firestore, header);
        expect(block, isNot(contains('allow read: if isSignedIn();')));
        expect(block, isNot(contains('allow write: if isSignedIn()')));
        // Unauthenticated access is impossible: every grant requires
        // isVeldOwner (which requires isSignedIn) or isAllowedCamper.
      }
    });

    test('the GO_LIVE_READY fragment is in sync (same 3 subcollections)', () {
      final goLive = _load('firestore.rules.veld_carry.GO_LIVE_READY');
      for (final header in const [
        'match /users/{outfitterUid}/farms/{farmId}/veldCamps/{campId}/'
            'stockHistory/{movementId}',
        'match /users/{outfitterUid}/farms/{farmId}/stockHistory/{movementId}',
        'match /users/{outfitterUid}/farms/{farmId}/veldCamps/{campId}/'
            'rainfall/{month}',
      ]) {
        expect(goLive, contains(header),
            reason: 'GO_LIVE_READY must mirror the live stockHistory/rainfall '
                'rules so it does not go stale again');
      }
    });

    test('every rule the repository queries still has an allow (regression '
        'guard against the default-deny that broke the live screens)', () {
      // recordStockMovement writes per-camp + farm stockHistory; getStockMovements
      // reads both; saveRainfallEntry / getRainfallEntries read+write rainfall.
      expect(
        firestore,
        contains('/veldCamps/{campId}/stockHistory/{movementId}'),
      );
      expect(firestore, contains('/farms/{farmId}/stockHistory/{movementId}'));
      expect(firestore, contains('/veldCamps/{campId}/rainfall/{month}'));
    });
  });

  // ── H1/H2 — users collection ────────────────────────────────────────────
  group('H1/H2 — users collection reads are party-scoped', () {
    final usersBlock = _matchBlock(firestore, 'match /users/{userId}');

    test('read = owner OR admin (never any signed-in user)', () {
      expect(usersBlock, isNot(contains('allow read: if isSignedIn();')));
      expect(
        usersBlock,
        contains(
          'allow read: if (isSignedIn() && request.auth.uid == userId) '
          '|| isAdmin();',
        ),
      );
    });

    test('the open collection-level list grant was removed', () {
      // `match /users { allow list: if isSignedIn(); }` must not exist in the
      // executable rules (check the comment-stripped text so the explanatory
      // comment above does not trip this assertion).
      final code = _stripComments(firestore);
      expect(code, isNot(contains('match /users {')));
      expect(code, isNot(contains('allow list:')));
    });

    test('owner write + delete remain intact', () {
      expect(
        usersBlock,
        contains('allow write: if isSignedIn() && request.auth.uid == userId'),
      );
      expect(
        usersBlock,
        contains(
          'allow delete: if isSignedIn() && request.auth.uid == userId;',
        ),
      );
    });

    test('latitude / longitude are frozen on the cross-user-readable doc', () {
      // The helper must guard location like the other PII fields.
      expect(firestore, contains("sensitiveFieldUnchanged('latitude')"));
      expect(firestore, contains("sensitiveFieldUnchanged('longitude')"));
      expect(usersBlock, contains('noSensitiveFieldAdded()'));
    });

    test('hunter_profile_screen writes lat/lng to private, not the public doc',
        () {
      final src = _load('lib/features/hunter_mode/hunter_profile_screen.dart');
      final publicStart = src.indexOf('final publicProfile = {');
      final privateStart = src.indexOf('final privateProfile = {');
      expect(publicStart, greaterThan(-1));
      expect(privateStart, greaterThan(publicStart));
      final publicMap = src.substring(publicStart, privateStart);
      // Coordinates must NOT be in the public map...
      expect(publicMap, isNot(contains('_latitudeController')));
      expect(publicMap, isNot(contains('_longitudeController')));
      // ...and must be in the private map.
      final privateMap = src.substring(
        privateStart,
        src.indexOf('final db = FirebaseFirestore.instance;', privateStart),
      );
      expect(privateMap, contains("'latitude': _latitudeController.text.trim()"));
      expect(
        privateMap,
        contains("'longitude': _longitudeController.text.trim()"),
      );
      // Legacy public copies are deleted on save.
      expect(src, contains("'latitude': FieldValue.delete()"));
      expect(src, contains("'longitude': FieldValue.delete()"));
    });
  });

  // ── S7 — permit signature storage writes ────────────────────────────────
  group('S7 — permit_signatures writes are owner/admin scoped', () {
    final block = _matchBlock(
      storage,
      'match /permit_signatures/{permitId}/{allPaths=**}',
    );

    test('write is NOT open to any authenticated user', () {
      expect(block, isNot(contains('allow write: if request.auth != null;')));
    });

    test('only the owning outfitter (or admin) may write', () {
      // Admin bypass.
      expect(block, contains('request.auth.token.admin == true'));
      // Ownership verified against the permit document (Storage cannot query
      // Firestore, so the cross-service get() accessor is used).
      expect(block, contains('firestore.get('));
      expect(block, contains('outfitter_venison_permits'));
      expect(block, contains('.data.outfitterId == request.auth.uid'));
    });

    test('reads stay authenticated (both permit parties render signatures)',
        () {
      expect(block, contains('allow read: if request.auth != null;'));
    });
  });

  // ── Structural integrity of both rulesets ───────────────────────────────
  group('ruleset structural integrity', () {
    for (final entry in {
      'firestore.rules': firestore,
      'storage.rules': storage,
      'firestore.rules.veld_carry.GO_LIVE_READY': _load(
        'firestore.rules.veld_carry.GO_LIVE_READY',
      ),
    }.entries) {
      test('${entry.key}: braces + parentheses balanced', () {
        final text = entry.value;
        expect('{'.allMatches(text).length, '}'.allMatches(text).length);
        expect('('.allMatches(text).length, ')'.allMatches(text).length);
      });
    }

    test('firestore.rules keeps its single default-deny catch-all', () {
      expect(firestore, contains('allow read, write: if false;'));
    });
  });
}

String _load(String path) =>
    File(path).readAsStringSync().replaceAll('\r\n', '\n');

/// Extracts the block that begins with [header] (e.g.
/// `match /users/{userId}`), walking brace depth over the comment-stripped
/// text so a documentation line that mentions a path cannot offset the count.
String _matchBlock(String rules, String header) {
  final scan = _stripComments(rules);
  final start = scan.indexOf(header);
  if (start < 0) {
    fail('No match block found for header: $header');
  }
  // The block-opening brace is the LAST `{` on the match line — earlier `{`
  // characters belong to the path variables (`{userId}`, `{campId}`, ...).
  final lineEnd = scan.indexOf('\n', start);
  final line = scan.substring(start, lineEnd < 0 ? scan.length : lineEnd);
  final braceInLine = line.lastIndexOf('{');
  if (braceInLine < 0) {
    fail('No opening brace after: $header');
  }
  final openBrace = start + braceInLine;
  var depth = 0;
  for (var i = openBrace; i < scan.length; i++) {
    final ch = scan[i];
    if (ch == '{') {
      depth++;
    } else if (ch == '}') {
      depth--;
      if (depth == 0) {
        return scan.substring(start, i + 1);
      }
    }
  }
  fail('No closing brace found for: $header');
}

String _stripComments(String rules) => rules
    .split('\n')
    .where((l) => !l.trimLeft().startsWith('//'))
    .join('\n');
