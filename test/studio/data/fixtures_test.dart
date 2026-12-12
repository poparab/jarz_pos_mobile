import 'dart:convert';

import 'package:collection/collection.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:jarz_pos/src/studio/data/fake/studio_fixtures.g.dart';

import 'generated/fixture_codecs.g.dart';

/// A key a 1.14 shape marks optional (`name?`) may be absent from one fixture and
/// an explicit null in another: both read as null, so null entries are dropped
/// before the comparison.
Object? _withoutNulls(Object? v) {
  if (v is Map) {
    return {
      for (final e in v.entries)
        if (e.value != null) e.key: _withoutNulls(e.value),
    };
  }
  if (v is List) return [for (final x in v) _withoutNulls(x)];
  return v;
}

void main() {
  test('every contract fixture has a codec and every codec a fixture', () {
    expect(fixtureCodecs.keys.toSet(), studioFixtures.keys.toSet());
    expect(studioFixtures.length, greaterThanOrEqualTo(140));
  });

  group('fixture parses into its model and round-trips', () {
    for (final name in studioFixtures.keys) {
      test(name, () {
        final raw = jsonDecode(studioFixtures[name]!);
        final codec = fixtureCodecs[name]!;
        final model = codec.parse(raw);
        final back = jsonDecode(jsonEncode(codec.toJson(model)));
        // An optional key (contract 1.14) may sit in a fixture as an explicit
        // null or be left out; the model writes null as no key. Both read the
        // same, so compare with the nulls dropped.
        expect(
          const DeepCollectionEquality().equals(
            _withoutNulls(back),
            _withoutNulls(raw),
          ),
          isTrue,
          reason: 'round trip changed $name',
        );
      });
    }
  });
}
