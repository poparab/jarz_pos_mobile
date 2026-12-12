import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:jarz_pos/src/studio/core/config/studio_config.dart';
import 'package:jarz_pos/src/studio/core/frame/studio_frame.dart';
import 'package:jarz_pos/src/studio/core/l10n/studio_locale.dart';
import 'package:jarz_pos/src/studio/core/network/studio_api.dart';
import 'package:jarz_pos/src/studio/core/offline/kv_store.dart';
import 'package:jarz_pos/src/studio/data/fake/fake_studio_api.dart';
import 'package:jarz_pos/src/studio/data/fake/studio_fixtures.g.dart';
import 'package:jarz_pos/src/studio/studio_app.dart';

import '../helpers.dart';

Map<String, dynamic> _fx(String key) =>
    jsonDecode(studioFixtures[key]!) as Map<String, dynamic>;

/// A fake server that knows the 1.14 Review calls: a queue of versions per
/// queue key, the item read, and the writes it records.
class ReviewTestApi extends FakeStudioApi {
  ReviewTestApi({
    this.ids = const ['PC-00163-v2', 'PC-00188-v1', 'PC-00147-v1'],
    this.rateIds = const ['PC-00100-v1', 'PC-00101-v1', 'PC-00102-v1'],
    this.reviewSupported = true,
    this.postNeedsApproval = false,
    this.bothLangs = true,
  }) : super(delay: Duration.zero, serverLang: 'en');

  final List<String> ids;
  final List<String> rateIds;
  final bool reviewSupported;

  /// true: the version carries a post waiting for its own Approve (the Approve
  /// then goes through `calendar.post_approve_all`).
  final bool postNeedsApproval;
  final bool bothLangs;

  final gone = <String>{};
  final deferred = <String>{};
  final log = <({String key, Map<String, dynamic> params})>[];

  List<({String key, Map<String, dynamic> params})> of(String key) => [
    for (final c in log)
      if (c.key == key) c,
  ];

  Map<String, dynamic> _row(String queue, String id) {
    final q = _fx('review.queue');
    final row = Map<String, dynamic>.from((q['items'] as List).first as Map);
    row['queue'] = queue;
    row['id'] = id;
    row['title'] = 'Piece $id';
    (row['version'] as Map)['id'] = id;
    (row['piece'] as Map)['id'] = id.split('-v').first;
    return row;
  }

  Map<String, dynamic> _counts() => {
    'approve': ids.where((i) => !gone.contains(i)).length,
    'decisions': 1,
    'ideas': 2,
    'rate': rateIds
        .where((i) => !gone.contains(i) && !deferred.contains(i))
        .length,
    'rate_parked': 1051,
    'waiting_for_me': ids.where((i) => !gone.contains(i)).length + 3,
  };

  @override
  Future<dynamic> call(
    String method, {
    Map<String, dynamic>? params,
    bool get = false,
  }) async {
    final key = method.replaceFirst('jarz_social.api.studio.', '');
    final p = params ?? const <String, dynamic>{};
    log.add((key: key, params: Map<String, dynamic>.of(p)));
    if (key.startsWith('review.') && !reviewSupported) {
      throw const StudioNotFound('no such method', statusCode: 404);
    }
    final out = _handle(key, p);
    if (out != null) return jsonDecode(jsonEncode(out));
    if (key == 'versions.approve') gone.add('${p['version_id']}');
    if (key == 'calendar.post_approve_all') gone.add(ids.first);
    if (key == 'versions.clear_review') gone.remove('${p['version_id']}');
    return super.call(method, params: params, get: get);
  }

  Object? _handle(String key, Map<String, dynamic> p) {
    switch (key) {
      case 'review.queue':
        final q = '${p['queue'] ?? 'approve'}';
        if (q == 'decisions' || q == 'ideas') {
          final src = _fx('review.queue.decisions');
          final row = Map<String, dynamic>.from(
            (src['items'] as List).first as Map,
          );
          if (q == 'ideas') {
            row['queue'] = 'ideas';
            row['kind'] = 'idea';
            row['id'] = 'IDEA-0001';
          }
          return {
            'queue': q,
            'items': [row],
            'next': null,
            'counts': _counts(),
          };
        }
        final list = q == 'rate' ? rateIds : ids;
        return {
          'queue': q,
          'items': [
            for (final id in list)
              if (!gone.contains(id) && !deferred.contains(id)) _row(q, id),
          ],
          'next': null,
          'counts': _counts(),
        };
      case 'review.item':
        final id = '${p['version_id']}';
        final item = _fx('review.item');
        final v = item['version'] as Map<String, dynamic>;
        v['id'] = id;
        v['version_no'] = int.tryParse(id.split('-v').last) ?? 1;
        v['title'] = 'Piece $id';
        if (!bothLangs) {
          v['files'] = [(v['files'] as List).first];
        }
        (item['piece'] as Map)['id'] = id.split('-v').first;
        v['piece'] = {...(v['piece'] as Map), 'id': id.split('-v').first};
        if (!postNeedsApproval) {
          for (final post in item['posts'] as List) {
            (post as Map)['post_state'] = 'scheduled';
          }
        }
        item['queue'] = p['queue'] ?? 'approve';
        return item;
      case 'versions.rate_defer':
        final id = '${p['version_id']}';
        if (p['undo'] == true) {
          deferred.remove(id);
        } else {
          deferred.add(id);
        }
        return {'version_id': id, 'deferred': p['undo'] != true};
    }
    return null;
  }
}

Future<ProviderContainer> pumpReview(
  WidgetTester tester, {
  required ReviewTestApi api,
  double width = 1536,
  double height = 790,
  String locale = 'en',
  String role = 'founder',
  bool? frame = true,
  String location = '/review',
}) async {
  usePhone(tester, width: width, height: height);
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        studioFakeProvider.overrideWithValue(true),
        studioApiProvider.overrideWithValue(api),
        studioKvStoreProvider.overrideWithValue(
          MemoryKvStore({'studio.lang.device': locale}),
        ),
        studioFakeRoleProvider.overrideWithValue(role),
        studioLocaleProvider.overrideWith((ref) => Locale(locale)),
        studioFrameOverrideProvider.overrideWithValue(frame),
      ],
      child: const StudioApp(),
    ),
  );
  await tester.pumpAndSettle();
  final c = ProviderScope.containerOf(tester.element(find.byType(StudioApp)));
  if (location != '/today') await goTo(tester, c, location);
  return c;
}
