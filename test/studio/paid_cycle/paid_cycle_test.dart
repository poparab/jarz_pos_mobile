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
import '../pieces/harness.dart' show patchedFixtures;

const _ali = {'key': 'ali', 'full_name': 'Ali Mamdouh'};

Map<String, dynamic> _winner() => {
  'ads_count': 3,
  'spend': 4120,
  'purchases': 31,
  'cost_per_purchase': 133,
  'first_ran': '2026-11-21',
  'last_ran': '2026-12-11',
  'in_ads_now': true,
  'verdict': 'winner',
  'verdict_line': '7+ purchases at 150 EGP or less',
};

/// The contract fixtures plus the cases the paid cycle needs: PC-00379 is in
/// For ads with no call yet, PC-00378 was refused, PC-00380 is a winner, and
/// the To edit card on the Make board carries Ali's edit note.
Map<String, String> _fixtures() {
  final out = patchedFixtures({
    'pieces.library': (j) {
      final rows = j['items'] as List;
      for (final r in rows) {
        final p = r['piece'] as Map;
        if (p['id'] == 'PC-00380') p['paid_result'] = _winner();
      }
      final refused = jsonDecode(
        jsonEncode(rows.firstWhere((r) => r['piece']['id'] == 'PC-00379')),
      );
      refused['piece']['id'] = 'PC-00378';
      refused['piece']['title'] = 'Orange drizzle static';
      refused['piece']['ad_decision'] = {
        'decision': 'refused',
        'reason': 'The hook is too slow',
        'by': _ali,
        'at': '2026-12-12T11:20:00+02:00',
      };
      refused['unused_since'] = '2026-12-08';
      rows.add(refused);
    },
    'pieces.get': (j) {
      j['id'] = 'PC-00379';
      j['title'] = 'Gathering box static';
      j['stage'] = 'Approved';
      j['use'] = 'Paid only';
      j['use_lane'] = 'paid';
      j['ad_decision'] = null;
      j['paid_result'] = null;
      j['actions'] = ['edit'];
    },
    'pieces.board': (j) {
      for (final col in j['columns'] as List) {
        if (col['stage'] != 'To edit') continue;
        for (final p in col['items'] as List) {
          p['ad_decision'] = {
            'decision': 'edit_asked',
            'reason': 'Cut the first 2 seconds, start on the spoon',
            'by': _ali,
            'at': '2026-12-12T10:05:00+02:00',
          };
          p['waiting_for'] = 'maker';
        }
      }
    },
  });
  // For ads reads pieces.paid_view: PC-00379 is ready there, PC-00380 ran.
  final rows = (jsonDecode(out['pieces.library']!) as Map)['items'] as List;
  Map<String, dynamic> item(String id) => {
    'piece': rows.firstWhere((r) => r['piece']['id'] == id)['piece'],
    'verdict': null,
    'ads': 0,
  };
  out['pieces.paid_view'] = jsonEncode({
    'since': '2026-11-01',
    'week_start': '2026-12-06',
    'until': '2026-12-12',
    'exclude_format': ['story'],
    'ready': {
      'count': 1,
      'items': [item('PC-00379')],
    },
    'in_ads': {'count': 0, 'items': []},
    'ran_before': {'count': 0, 'items': []},
    'needs_fix': {'count': 0, 'items': []},
  });
  // The origin grouping has its own sample.
  final win = jsonDecode(out['results.winning']!) as Map<String, dynamic>;
  out['results.winning.origin'] = jsonEncode({
    ...win,
    'by': 'origin',
    'groups': [
      {
        'key': 'remake',
        'label': 'Remakes',
        'pieces': 5,
        'spend': 2300,
        'purchases': 21,
        'cost_per_purchase': 110,
        'winners': 2,
        'top_pieces': <dynamic>[],
      },
    ],
  });
  // A winner on the panel of PC-00163 (the sample piece of pieces.get).
  return out;
}

Future<({ProviderContainer c, FakeStudioApi api})> _pump(
  WidgetTester tester, {
  double width = 1536,
  double height = 800,
  String role = 'founder',
  String location = '/library?view=ads',
  String locale = 'en',
  Map<String, String>? fixtures,
}) async {
  usePhone(tester, width: width, height: height);
  final api = FakeStudioApi(
    role: role,
    delay: Duration.zero,
    serverLang: 'en',
    fixtures: fixtures ?? _fixtures(),
  );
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
        studioFrameOverrideProvider.overrideWithValue(true),
      ],
      child: const StudioApp(),
    ),
  );
  await tester.pumpAndSettle();
  final c = ProviderScope.containerOf(tester.element(find.byType(StudioApp)));
  await goTo(tester, c, location);
  return (c: c, api: api);
}

Finder _k(String key) => find.byKey(ValueKey(key));

Future<void> _tap(WidgetTester tester, String key) async {
  await tester.ensureVisible(_k(key));
  await tester.pumpAndSettle();
  await tester.tap(_k(key));
  await tester.pumpAndSettle();
}

Future<void> _type(WidgetTester tester, String key, String text) async {
  await tester.enterText(_k(key), text);
  await tester.pumpAndSettle();
}

List<Map<String, dynamic>> _calls(FakeStudioApi api, String key) => [
  for (final c in api.callLog)
    if (c.key == key) c.params,
];

void main() {
  for (final (name, width, height) in [
    ('wide 1536', 1536.0, 800.0),
    ('phone 390', 390.0, 844.0),
  ]) {
    group('Ali\'s call, $name', () {
      testWidgets('Refuse needs a reason, then leaves For ads for the filter', (
        tester,
      ) async {
        final (:c, :api) = await _pump(tester, width: width, height: height);
        expect(_k('library-card-PC-00379'), findsOneWidget);
        // The refused piece is not in For ads.
        expect(_k('library-card-PC-00378'), findsNothing);

        await _tap(tester, 'ad-refuse-PC-00379');
        expect(_k('pc-ask'), findsOneWidget);
        // Too short: refused in the box, nothing sent.
        await _type(tester, 'pc-ask-field-0', 'no');
        await _tap(tester, 'pc-ask-confirm');
        expect(find.text('Write at least 5 characters.'), findsOneWidget);
        expect(_calls(api, 'paid.creative_decide'), isEmpty);

        await _type(tester, 'pc-ask-field-0', 'Slow hook, loses the scroll');
        await _tap(tester, 'pc-ask-confirm');
        final sent = _calls(api, 'paid.creative_decide').single;
        expect(sent['piece_id'], 'PC-00379');
        expect(sent['decision'], 'refuse');
        expect(sent['reason'], 'Slow hook, loses the scroll');
        expect(find.text('Refused. It left For ads.'), findsOneWidget);
        expect(_k('library-card-PC-00379'), findsNothing);

        // The Refused filter lists both refused pieces.
        await _tap(tester, 'library-refused');
        expect(currentLocation(c), contains('f=refused'));
        expect(_k('library-card-PC-00379'), findsOneWidget);
        expect(_k('library-card-PC-00378'), findsOneWidget);
        expect(
          find.textContaining('Refused for ads · Ali Mamdouh'),
          findsWidgets,
        );
      });

      testWidgets('Ask for an edit needs what to change', (tester) async {
        final (:c, :api) = await _pump(tester, width: width, height: height);
        await _tap(tester, 'ad-askedit-PC-00379');
        await _tap(tester, 'pc-ask-confirm');
        expect(find.text('Write at least 5 characters.'), findsOneWidget);
        expect(_calls(api, 'paid.creative_decide'), isEmpty);
        await _type(tester, 'pc-ask-field-0', 'Start on the spoon');
        await _tap(tester, 'pc-ask-confirm');
        final sent = _calls(api, 'paid.creative_decide').single;
        expect(sent['decision'], 'ask_edit');
        expect(sent['reason'], 'Start on the spoon');
        expect(find.text('Edit asked. It is back in To edit.'), findsOneWidget);
        expect(_k('library-card-PC-00379'), findsNothing);
      });

      testWidgets('Take into ads sends no reason and shows Taken by Ali', (
        tester,
      ) async {
        final (:c, :api) = await _pump(tester, width: width, height: height);
        await _tap(tester, 'ad-take-PC-00379');
        final sent = _calls(api, 'paid.creative_decide').single;
        expect(sent['decision'], 'take');
        expect(sent.containsKey('reason'), isFalse);
        expect(find.text('Taken into ads.'), findsOneWidget);
        // Still in For ads, marked as taken.
        expect(_k('library-card-PC-00379'), findsOneWidget);
        expect(find.text('Taken by Ali Mamdouh'), findsWidgets);
      });

      testWidgets('the creator never sees the three buttons', (tester) async {
        await _pump(
          tester,
          width: width,
          height: height,
          role: 'creator',
          location: '/library?view=ads',
        );
        expect(_k('ad-take-PC-00379'), findsNothing);
        expect(_k('ad-refuse-PC-00379'), findsNothing);
        expect(_k('ad-askedit-PC-00379'), findsNothing);
      });

      testWidgets('the panel has the same three buttons', (tester) async {
        final (:c, :api) = await _pump(
          tester,
          width: width,
          height: height,
          location: '/library/piece/PC-00379?view=ads',
        );
        expect(_k('panel-ad-take-PC-00379'), findsOneWidget);
        await _tap(tester, 'panel-ad-refuse-PC-00379');
        await _type(tester, 'pc-ask-field-0', 'Not for this round');
        await _tap(tester, 'pc-ask-confirm');
        expect(
          _calls(api, 'paid.creative_decide').single['decision'],
          'refuse',
        );
        await tester.pumpAndSettle();
        expect(
          find.textContaining('Refused for ads · Ali Mamdouh'),
          findsWidgets,
        );
      });
    });

    group('results strip, $name', () {
      testWidgets('a winner has a gold chip, purchases, cost and last ran', (
        tester,
      ) async {
        await _pump(tester, width: width, height: height, location: '/library');
        expect(_k('result-strip-PC-00380'), findsOneWidget);
        expect(
          find.descendant(
            of: _k('result-chip-PC-00380'),
            matching: find.text('Winner'),
          ),
          findsOneWidget,
        );
        // Gold #C4A265.
        final chip = tester.widget<Container>(
          find.descendant(
            of: _k('result-chip-PC-00380'),
            matching: find.byType(Container),
          ),
        );
        expect(
          (chip.decoration as BoxDecoration).color,
          const Color(0xFFC4A265),
        );
        expect(find.text('31 purchases'), findsOneWidget);
        expect(find.text('133 EGP per purchase'), findsOneWidget);
        expect(find.text('Last ran 11 Dec'), findsOneWidget);
        // A piece that never ran has no strip.
        expect(_k('result-strip-PC-00379'), findsNothing);
      });

      testWidgets('the panel says how many ads it ran in', (tester) async {
        final fx = _fixtures();
        final g = jsonDecode(fx['pieces.get']!) as Map<String, dynamic>;
        g['paid_result'] = _winner();
        fx['pieces.get'] = jsonEncode(g);
        await _pump(
          tester,
          width: width,
          height: height,
          location: '/library/piece/PC-00379',
          fixtures: fx,
        );
        expect(_k('panel-result-strip-PC-00379'), findsOneWidget);
        expect(_k('panel-result-ads-PC-00379'), findsOneWidget);
        expect(find.text('Ran in 3 ads'), findsOneWidget);
        expect(find.text('Spent 4120 EGP'), findsOneWidget);
      });

      testWidgets('the Review decision column carries the strip', (
        tester,
      ) async {
        final fx = patchedFixtures({
          'review.queue': (j) {
            for (final r in j['items'] as List) {
              r['piece']['paid_result'] = _winner();
            }
          },
        });
        await _pump(
          tester,
          width: width,
          height: height,
          location: '/review',
          fixtures: fx,
        );
        expect(find.text('Winner'), findsWidgets);
        expect(find.text('31 purchases'), findsWidgets);
      });
    });

    group('Make a variation, $name', () {
      testWidgets('a winner offers it; the brief is required; opens in Make', (
        tester,
      ) async {
        final fx = _fixtures();
        final g = jsonDecode(fx['pieces.get']!) as Map<String, dynamic>;
        g['paid_result'] = _winner();
        fx['pieces.get'] = jsonEncode(g);
        final (:c, :api) = await _pump(
          tester,
          width: width,
          height: height,
          location: '/library/piece/PC-00379',
          fixtures: fx,
        );
        await _tap(tester, 'make-variation-PC-00379');
        await _tap(tester, 'pc-ask-confirm');
        expect(find.text('Write at least 5 characters.'), findsOneWidget);
        expect(_calls(api, 'pieces.variation_from'), isEmpty);
        await _type(tester, 'pc-ask-field-0', 'Same hook, Mango flavour');
        await _tap(tester, 'pc-ask-confirm');
        final sent = _calls(api, 'pieces.variation_from').single;
        expect(sent['piece_id'], 'PC-00379');
        expect(sent['brief'], 'Same hook, Mango flavour');
        expect(currentLocation(c), startsWith('/make/piece/PC-'));
      });

      testWidgets('every piece panel has it for the lead', (tester) async {
        await _pump(
          tester,
          width: width,
          height: height,
          role: 'lead',
          location: '/library/piece/PC-00379',
        );
        expect(_k('make-variation-PC-00379'), findsOneWidget);
      });

      testWidgets('the creator does not get it', (tester) async {
        await _pump(
          tester,
          width: width,
          height: height,
          role: 'creator',
          location: '/library/piece/PC-00379',
        );
        expect(_k('make-variation-PC-00379'), findsNothing);
      });
    });

    group('Remake, $name', () {
      testWidgets(
        'why it won is required (15+), the reel defaults to Feed + paid',
        (tester) async {
          final fx = patchedFixtures({
            'references.get': (j) {
              j['media_type'] = 'reel';
            },
          });
          final (:c, :api) = await _pump(
            tester,
            width: width,
            height: 2400,
            location: '/more/references/ad-1114412864248331',
            fixtures: fx,
          );
          await _tap(tester, 'ref-remake');
          await _type(tester, 'pc-ask-field-0', 'too short');
          await _tap(tester, 'pc-ask-confirm');
          expect(find.text('Write at least 15 characters.'), findsOneWidget);
          expect(_calls(api, 'references.remake'), isEmpty);
          await _type(
            tester,
            'pc-ask-field-0',
            'The spoon lifts out in the first frame',
          );
          await _type(tester, 'pc-ask-field-1', 'Our jar, Mango');
          await _tap(tester, 'pc-ask-confirm');
          final sent = _calls(api, 'references.remake').single;
          expect(sent['reference_id'], 'ad-1114412864248331');
          expect(sent['why_it_won'], 'The spoon lifts out in the first frame');
          expect(sent['brief'], 'Our jar, Mango');
          expect(sent['use'], 'Feed + paid');
          expect(currentLocation(c), startsWith('/make/piece/PC-'));
        },
      );

      testWidgets('a static defaults to Paid only', (tester) async {
        final fx = patchedFixtures({
          'references.get': (j) {
            j['media_type'] = 'static';
          },
        });
        final (:c, :api) = await _pump(
          tester,
          width: width,
          height: 2400,
          location: '/more/references/ad-1114412864248331',
          fixtures: fx,
        );
        await _tap(tester, 'ref-remake');
        await _type(
          tester,
          'pc-ask-field-0',
          'A cut open jar stops the scroll',
        );
        await _tap(tester, 'pc-ask-confirm');
        expect(_calls(api, 'references.remake').single['use'], 'Paid only');
      });
    });

    group('What is winning, $name', () {
      testWidgets('groups, group by and days go to the server', (tester) async {
        final (:c, :api) = await _pump(
          tester,
          width: width,
          height: height,
          location: '/library?view=winning',
        );
        expect(_k('winning-pane'), findsOneWidget);
        expect(_k('winning-group-The solo reward'), findsOneWidget);
        expect(find.text('Not set'), findsOneWidget);
        expect(_calls(api, 'results.winning').last, {
          'days': 60,
          'by': 'angle',
        });
        // Angle is not labelled on any piece yet.
        // Group by Origin, then 90 days.
        await _tap(tester, 'winning-by-origin');
        expect(currentLocation(c), contains('by=origin'));
        expect(_k('winning-group-remake'), findsOneWidget);
        expect(find.text('Remakes'), findsOneWidget);
        await _tap(tester, 'winning-days-90');
        expect(currentLocation(c), contains('days=90'));
        final last = _calls(api, 'results.winning').last;
        expect(last['days'], 90);
        expect(last['by'], 'origin');
      });

      testWidgets('angle with nothing labelled says how to see it', (
        tester,
      ) async {
        final fx = patchedFixtures({
          'results.winning': (j) {
            j['groups'] = [
              {
                'key': 'none',
                'label': 'Not set',
                'pieces': 9,
                'spend': 100,
                'purchases': 0,
                'cost_per_purchase': null,
                'winners': 0,
                'top_pieces': <dynamic>[],
              },
            ];
          },
        });
        await _pump(
          tester,
          width: width,
          height: height,
          location: '/library?view=winning',
          fixtures: fx,
        );
        expect(
          find.text('Label angle and hook to see this grouping.'),
          findsOneWidget,
        );
      });

      testWidgets('the creator has no What is winning view', (tester) async {
        await _pump(
          tester,
          width: width,
          height: height,
          role: 'creator',
          location: '/library',
        );
        expect(_k('library-view-winning'), findsNothing);
      });
    });

    group('Make badge, $name', () {
      testWidgets('Ali asked for an edit shows with his note', (tester) async {
        await _pump(tester, width: width, height: height, location: '/make');
        if (width < 600) await _tap(tester, 'make-tab-To edit');
        expect(_k('ali-edit-PC-00112'), findsOneWidget);
        expect(
          find.text('The marketing lead asked for an edit'),
          findsOneWidget,
        );
        expect(
          find.text('Cut the first 2 seconds, start on the spoon'),
          findsOneWidget,
        );
        expect(find.text('Waiting for: maker'), findsOneWidget);
      });
    });

    group('link health, $name', () {
      for (final role in ['founder', 'lead']) {
        testWidgets('More > Paid shows N of M for the $role', (tester) async {
          usePhone(tester, width: width, height: 3200);
          await _pump(
            tester,
            width: width,
            height: 3200,
            role: role,
            location: '/more/paid',
          );
          final h = jsonDecode(studioFixtures['results.link_health']!) as Map;
          expect(
            find.text(
              '${h['ads_linked']} of ${h['ads_total']} ads linked to a creative',
            ),
            findsOneWidget,
          );
          for (final n in (h['unlinked'] as List)) {
            expect(_k('link-health-ad-$n'), findsOneWidget);
          }
        });
      }
    });
  }

  testWidgets('Arabic: the three buttons and the filter', (tester) async {
    await _pump(tester, locale: 'ar');
    expect(find.text('خدها في الإعلانات'), findsWidgets);
    expect(find.text('ارفض'), findsWidgets);
    expect(find.text('اطلب تعديل'), findsWidgets);
    expect(find.textContaining('مرفوضة للإعلانات'), findsWidgets);
  });
}
