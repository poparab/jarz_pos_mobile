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
import 'package:jarz_pos/src/studio/data/models/studio_enums.dart';
import 'package:jarz_pos/src/studio/data/models/studio_models.dart';
import 'package:jarz_pos/src/studio/features/calendar/state/calendar_state.dart';
import 'package:jarz_pos/src/studio/features/plan/post_panel_parts.dart';
import 'package:jarz_pos/src/studio/studio_app.dart';

import '../helpers.dart';
import '../pieces/harness.dart' show patchedFixtures;

/// The week of 28 Nov to 4 Dec 2026 holds the R4 launch, R3's day-7 read, a
/// budget step, and two posts that wait for the founder.
final _today = DateTime(2026, 11, 28);

Future<ProviderContainer> pumpPlan(
  WidgetTester tester, {
  double width = 1536,
  double height = 790,
  String locale = 'en',
  String role = 'founder',
  String location = '/plan',
  bool frame = true,
  Map<String, String>? fixtures,
}) async {
  usePhone(tester, width: width, height: height);
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        studioFakeProvider.overrideWithValue(true),
        studioApiProvider.overrideWithValue(
          FakeStudioApi(
            role: role,
            delay: Duration.zero,
            serverLang: 'en',
            fixtures: fixtures,
          ),
        ),
        studioKvStoreProvider.overrideWithValue(
          MemoryKvStore({'studio.lang.device': locale}),
        ),
        studioFakeRoleProvider.overrideWithValue(role),
        studioLocaleProvider.overrideWith((ref) => Locale(locale)),
        studioFrameOverrideProvider.overrideWithValue(frame),
        calendarTodayProvider.overrideWithValue(_today),
      ],
      child: const StudioApp(),
    ),
  );
  await tester.pumpAndSettle();
  final c = ProviderScope.containerOf(tester.element(find.byType(StudioApp)));
  await goTo(tester, c, location);
  return c;
}

Finder _k(String key) => find.byKey(ValueKey(key));

/// The panel is a lazy list: scroll a section into view before reading it.
Future<void> _reveal(WidgetTester tester, Finder f) async {
  await tester.scrollUntilVisible(
    f,
    200,
    scrollable: find
        .descendant(of: _k('post-body'), matching: find.byType(Scrollable))
        .first,
  );
  await tester.pumpAndSettle();
}

PieceVersion _version({
  String? lang,
  List<String>? siblings,
  List<(int, StudioLang?)> files = const [],
}) {
  final j = jsonDecode(studioFixtures['versions.get']!) as Map<String, dynamic>;
  j['files'] = [
    for (final (pos, l) in files)
      {
        'position': pos,
        'lang': l?.wire,
        'media': {
          'id': 'M$pos${l?.wire ?? ''}',
          'kind': 'image',
          'url': 'https://cdn.example.test/$pos.jpg',
        },
      },
  ];
  j['lang'] = lang;
  j['siblings'] = siblings ?? <String>[];
  j['langs'] = null;
  return PieceVersion.fromJson(j);
}

void main() {
  group('the creative panes, from both data shapes', () {
    test('two versions of one variant group sit side by side, AR first', () {
      final ar = _version(lang: 'ar', files: [(1, null), (2, null)]);
      final en = _version(lang: 'en', files: [(1, null)]);
      final panes = creativePanes(en, siblings: [ar]);
      expect(panes.map((p) => p.lang), ['ar', 'en']);
      expect(panes[0].files.length, 2);
      expect(panes[1].files.length, 1);
    });

    test('one version with both languages splits by file language', () {
      final v = _version(
        files: [
          (1, StudioLang.ar),
          (2, StudioLang.en),
          (3, StudioLang.ar),
          (4, StudioLang.en),
        ],
      );
      final panes = creativePanes(v);
      expect(panes.map((p) => p.lang), ['ar', 'en']);
      expect(panes[0].files.length, 2);
      expect(panes[1].files.length, 2);
    });

    test('a file with no language sits in both panes', () {
      final v = _version(
        files: [(1, StudioLang.ar), (2, StudioLang.en), (3, null)],
      );
      final panes = creativePanes(v);
      expect(panes[0].files.length, 2);
      expect(panes[1].files.length, 2);
    });

    test('one language only is one pane with no label', () {
      final v = _version(files: [(1, StudioLang.en), (2, StudioLang.en)]);
      final panes = creativePanes(v);
      expect(panes.length, 1);
      expect(panes.single.lang, isNull);
      expect(panes.single.files.length, 2);
    });
  });

  group('the caption in two languages', () {
    test('a stacked caption splits at the blank line', () {
      final c = splitCaption(
        'الـ Jarz Gathering Box جاهز لضيوفك.\n#Jarz\n\n'
        'The Jarz Gathering Box, ready for your guests.\n#JarzEgypt',
      );
      expect(c.ar, contains('جاهز'));
      expect(c.ar, contains('#Jarz'));
      expect(c.en, contains('ready for your guests'));
      expect(c.en, contains('#JarzEgypt'));
    });

    test('a caption in one language leaves the other empty', () {
      expect(splitCaption('Only English here.').ar, isNull);
      expect(splitCaption('عربي بس.').en, isNull);
      expect(splitCaption('').ar, isNull);
    });
  });

  group('Plan, wide (1536x790)', () {
    testWidgets('lanes: Organic and Paid for the founder', (tester) async {
      await pumpPlan(tester);
      expect(_k('plan-lane-chips'), findsOneWidget);
      expect(_k('week-wide'), findsOneWidget);
      expect(_k('paid-item-R4-launch'), findsOneWidget);
      expect(find.text('R4 launch'), findsOneWidget);
      expect(_k('paid-item-R3-d7'), findsOneWidget);
      expect(_k('post-tile-SP-2026-00218'), findsOneWidget);
      // Paid only: the posts go.
      await tester.tap(_k('plan-lane-paid'));
      await tester.pumpAndSettle();
      expect(_k('post-tile-SP-2026-00218'), findsNothing);
      expect(_k('paid-item-R4-launch'), findsOneWidget);
      // Organic only: the paid entries go.
      await tester.tap(_k('plan-lane-organic'));
      await tester.pumpAndSettle();
      expect(_k('post-tile-SP-2026-00218'), findsOneWidget);
      expect(_k('paid-item-R4-launch'), findsNothing);
    });

    testWidgets('a creator sees no Paid lane', (tester) async {
      await pumpPlan(tester, role: 'creator');
      expect(_k('plan-lane-chips'), findsNothing);
      expect(_k('paid-item-R4-launch'), findsNothing);
      expect(find.byKey(const ValueKey('paid-lane-2026-11-28')), findsNothing);
    });

    testWidgets('a post opens as a panel beside the week', (tester) async {
      final c = await pumpPlan(tester);
      await tester.tap(_k('post-tile-SP-2026-00218'));
      await tester.pumpAndSettle();
      expect(currentLocation(c), '/plan/post/SP-2026-00218');
      expect(_k('tab-workspace-panel'), findsOneWidget);
      // The week is still there.
      expect(_k('week-wide'), findsOneWidget);
      expect(_k('panel-bar'), findsOneWidget);
    });

    testWidgets('a post that waits shows Waiting for and Open in Review', (
      tester,
    ) async {
      final c = await pumpPlan(
        tester,
        location: '/plan/post/SP-2026-00218',
        fixtures: patchedFixtures({
          'calendar.post_get': (j) {
            j['id'] = 'SP-2026-00218';
            j['post_state'] = 'needs_approval';
            j['version_id'] = 'PC-00163-v2';
          },
        }),
      );
      await _reveal(tester, _k('plan-waiting-text'));
      expect(_k('plan-waiting-text'), findsOneWidget);
      // The panel banner plus the slot block and the week card (review's
      // WaitingForReview) each word it; the banner key is the single one.
      expect(find.text('Waiting for: founder'), findsWidgets);
      // No Approve anywhere: not in the panel, not on the cards.
      expect(
        find.byKey(const ValueKey('approve-post-SP-2026-00218')),
        findsNothing,
      );
      expect(
        find.byWidgetPredicate(
          (w) =>
              w.key is ValueKey &&
              '${(w.key! as ValueKey).value}'.startsWith('approve-'),
        ),
        findsNothing,
      );
      await tester.tap(_k('plan-open-in-review'));
      await tester.pumpAndSettle();
      expect(currentLocation(c), '/review/v/PC-00163-v2');
    });

    testWidgets('the creative shows AR and EN side by side with arrows', (
      tester,
    ) async {
      await pumpPlan(tester, location: '/plan/post/SP-2026-00218');
      expect(_k('post-pane-ar'), findsOneWidget);
      expect(_k('post-pane-en'), findsOneWidget);
      expect(_k('post-pane-label-ar'), findsOneWidget);
      expect(_k('post-pane-label-en'), findsOneWidget);
      final ar = tester.getRect(_k('post-pane-ar'));
      final en = tester.getRect(_k('post-pane-en'));
      expect(ar.top, en.top);
      expect(ar.right, lessThanOrEqualTo(en.left));
    });

    testWidgets('caption tabs read caption_ar and caption_en', (tester) async {
      await pumpPlan(
        tester,
        location: '/plan/post/SP-2026-00221',
        fixtures: patchedFixtures({
          'calendar.post_get': (j) {
            j['caption_ar'] = 'كابشن عربي';
            j['caption_en'] = 'English caption';
          },
        }),
      );
      expect(find.text('كابشن عربي'), findsOneWidget);
      await _reveal(tester, _k('caption-tab-en'));
      await tester.tap(_k('caption-tab-en'));
      await tester.pumpAndSettle();
      expect(find.text('English caption'), findsOneWidget);
    });

    testWidgets('caption tabs split an older stacked caption', (tester) async {
      await pumpPlan(
        tester,
        location: '/plan/post/SP-2026-00221',
        fixtures: patchedFixtures({
          'calendar.post_get': (j) {
            j['caption_ar'] = null;
            j['caption_en'] = null;
            j['caption'] = 'كابشن عربي\n\nEnglish caption';
          },
        }),
      );
      expect(find.text('كابشن عربي'), findsOneWidget);
      await _reveal(tester, _k('caption-tab-en'));
      await tester.tap(_k('caption-tab-en'));
      await tester.pumpAndSettle();
      expect(find.text('English caption'), findsOneWidget);
    });

    testWidgets('an Arabic-only post says there is no English caption', (
      tester,
    ) async {
      await pumpPlan(tester, location: '/plan/post/SP-2026-00221');
      await _reveal(tester, _k('caption-tab-en'));
      await tester.tap(_k('caption-tab-en'));
      await tester.pumpAndSettle();
      expect(_k('post-caption-empty'), findsOneWidget);
      expect(find.text('No English caption.'), findsOneWidget);
    });

    testWidgets('slot time has a pencil, Move and Won\'t post stay', (
      tester,
    ) async {
      await pumpPlan(tester, location: '/plan/post/SP-2026-00221');
      await _reveal(tester, _k('post-slot-edit'));
      expect(_k('post-slot-edit'), findsOneWidget);
      await _reveal(tester, _k('post-move'));
      expect(_k('post-move'), findsOneWidget);
      await _reveal(tester, _k('wont-post'));
      expect(_k('wont-post'), findsOneWidget);
    });
  });

  group('Plan, phone (390)', () {
    testWidgets('a post is a full page', (tester) async {
      await pumpPlan(
        tester,
        width: 390,
        height: 844,
        fixtures: patchedFixtures({
          'calendar.post_get': (j) {
            j['id'] = 'SP-2026-00218';
            j['post_state'] = 'needs_approval';
            j['version_id'] = 'PC-00163-v2';
          },
        }),
      );
      await tester.ensureVisible(_k('post-tile-SP-2026-00218'));
      await tester.pumpAndSettle();
      await tester.tap(_k('post-tile-SP-2026-00218'));
      await tester.pumpAndSettle();
      expect(_k('panel-bar'), findsOneWidget);
      expect(_k('tab-workspace-panel'), findsNothing);
      await _reveal(tester, _k('plan-open-in-review'));
      expect(_k('plan-open-in-review'), findsOneWidget);
    });
  });

  group('frame off stays as it was', () {
    testWidgets('the old Calendar keeps its Approve button and no lanes', (
      tester,
    ) async {
      await pumpPlan(tester, frame: false, location: '/calendar');
      expect(_k('plan-lane-chips'), findsNothing);
      expect(
        find.byKey(const ValueKey('approve-post-SP-2026-00218')),
        findsOneWidget,
      );
    });
  });

  group('Today snapshot', () {
    testWidgets('five counts, each a link into the Library', (tester) async {
      final c = await pumpPlan(tester, location: '/today');
      expect(_k('library-snapshot'), findsOneWidget);
      expect(find.text('Posted 41'), findsOneWidget);
      expect(find.text('Scheduled 9'), findsOneWidget);
      expect(find.text('Ready 14'), findsOneWidget);
      expect(find.text('In ads 22'), findsOneWidget);
      expect(find.text('Not used 6'), findsOneWidget);
      await tester.tap(_k('library-snapshot-ready'));
      await tester.pumpAndSettle();
      expect(currentLocation(c), '/library?f=ready');
      expect(
        tester
            .widget<ChoiceChip>(
              find.descendant(
                of: _k('library-chip-ready'),
                matching: find.byType(ChoiceChip),
              ),
            )
            .selected,
        isTrue,
      );
    });

    testWidgets('no snapshot, no card (an older server)', (tester) async {
      await pumpPlan(
        tester,
        location: '/today',
        fixtures: patchedFixtures({
          'today.get': (j) => (j as Map).remove('library_snapshot'),
        }),
      );
      expect(_k('library-snapshot'), findsNothing);
    });

    testWidgets('frame off: Today keeps the Ready count card', (tester) async {
      await pumpPlan(tester, frame: false, location: '/today');
      expect(_k('library-snapshot'), findsNothing);
    });
  });
}
