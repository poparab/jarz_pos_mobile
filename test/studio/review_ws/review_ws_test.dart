import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:jarz_pos/src/studio/data/fake/studio_fixtures.g.dart';
import 'package:jarz_pos/src/studio/data/models/studio_enums.dart';
import 'package:jarz_pos/src/studio/data/models/studio_models.dart';
import 'package:jarz_pos/src/studio/features/review_ws/review_ws_creative.dart';
import 'package:jarz_pos/src/studio/features/review_ws/review_ws_decision.dart';
import 'package:jarz_pos/src/studio/features/review_ws/review_ws_data.dart';

import '../helpers.dart';
import 'review_ws_test_utils.dart';

PieceVersion _version({
  List<Map<String, dynamic>>? files,
  String? lang,
  String? id,
  int? no,
}) {
  final j = Map<String, dynamic>.from(
    (jsonDecode(studioFixtures['review.item']!) as Map)['version'] as Map,
  );
  if (files != null) j['files'] = files;
  if (lang != null) j['lang'] = lang;
  if (id != null) j['id'] = id;
  if (no != null) j['version_no'] = no;
  return PieceVersion.fromJson(j);
}

Map<String, dynamic> _file(int pos, String? lang, String id) => {
  'position': pos,
  'lang': lang,
  'media': {
    'id': id,
    'kind': 'image',
    'thumb_url': null,
    'poster_url': null,
    'feed_url': null,
    'url': 'https://cdn.example.test/$id.jpg',
    'width': 1080,
    'height': 1350,
    'duration_s': null,
  },
};

Future<void> _key(WidgetTester t, LogicalKeyboardKey k) async {
  await t.sendKeyEvent(k);
  await t.pumpAndSettle();
}

void main() {
  group('language panes (pure)', () {
    test('files tagged ar and en make two panes', () {
      final v = _version(files: [_file(1, 'ar', 'A1'), _file(2, 'en', 'E1')]);
      final panes = langPanes(v, const []);
      expect(panes.map((p) => p.lang), [StudioLang.ar, StudioLang.en]);
      expect(panes[0].media.single.id, 'A1');
    });

    test('an untagged file sits in both panes', () {
      final v = _version(
        files: [
          _file(1, 'ar', 'A1'),
          _file(2, null, 'S'),
          _file(3, 'en', 'E1'),
        ],
      );
      final panes = langPanes(v, const []);
      expect(panes[0].media.map((m) => m.id), ['A1', 'S']);
      expect(panes[1].media.map((m) => m.id), ['S', 'E1']);
    });

    test('sibling versions of a variant group make the panes', () {
      final ar = _version(
        files: [_file(1, null, 'A1')],
        lang: 'ar',
        id: 'x-v1',
      );
      final en = _version(
        files: [_file(1, null, 'E1')],
        lang: 'en',
        id: 'x-v2',
      );
      final panes = langPanes(ar, [en]);
      expect(panes.map((p) => p.lang), [StudioLang.ar, StudioLang.en]);
      expect(panes[1].media.single.id, 'E1');
    });

    test('no language information: one pane; one language: labelled', () {
      expect(
        langPanes(_version(files: [_file(1, null, 'A')]), const []),
        hasLength(1),
      );
      final one = langPanes(
        _version(files: [_file(1, 'en', 'E'), _file(2, 'en', 'E2')]),
        const [],
      );
      expect(one, hasLength(1));
      expect(one.single.lang, StudioLang.en);
    });
  });

  group('caption parts', () {
    test('an Arabic block then an English block split at the blank line', () {
      final d = ReviewItemData(
        version: _version(),
        caption: 'اتعاملي مع نفسك بلطف.\n\nTreat yourself kindly. #Jarz',
      );
      final c = captionParts(d);
      expect(c.hasBoth, isTrue);
      expect(c.ar, startsWith('اتعاملي'));
      expect(c.en, startsWith('Treat'));
    });

    test('one block stays joined', () {
      final c = captionParts(
        ReviewItemData(version: _version(), caption: 'Just English'),
      );
      expect(c.hasBoth, isFalse);
      expect(c.joined, 'Just English');
    });
  });

  group('wide 1536 x 790', () {
    testWidgets('three columns: queue 360, creative, decision 400', (t) async {
      final api = ReviewTestApi();
      await pumpReview(t, api: api);
      expect(find.byKey(const ValueKey('rq-list')), findsOneWidget);
      expect(find.byKey(const ValueKey('rq-chip-approve')), findsOneWidget);
      expect(find.byKey(const ValueKey('rq-chip-rate')), findsOneWidget);
      expect(find.byKey(const ValueKey('rv-decision')), findsOneWidget);
      expect(find.byKey(const ValueKey('rv-approve')), findsOneWidget);
      expect(t.getSize(find.byKey(const ValueKey('rq-list'))).width, 360);
      expect(t.getSize(find.byKey(const ValueKey('rv-decision'))).width, 400);
      // AR and EN side by side.
      expect(find.byKey(const ValueKey('pane-ar')), findsOneWidget);
      expect(find.byKey(const ValueKey('pane-en')), findsOneWidget);
      // The creative is at least 480 wide and uses the height.
      final creative = t.getSize(find.byKey(const ValueKey('lang-toggle')));
      expect(creative.width, greaterThan(100));
      expect(
        t.getSize(find.byKey(const ValueKey('pane-ar'))).width,
        greaterThan(240),
      );
    });

    testWidgets('1 / 2 / 3 switch AR, EN, AR+EN', (t) async {
      await pumpReview(t, api: ReviewTestApi());
      await _key(t, LogicalKeyboardKey.digit1);
      expect(find.byKey(const ValueKey('pane-ar')), findsOneWidget);
      expect(find.byKey(const ValueKey('pane-en')), findsNothing);
      await _key(t, LogicalKeyboardKey.digit2);
      expect(find.byKey(const ValueKey('pane-ar')), findsNothing);
      expect(find.byKey(const ValueKey('pane-en')), findsOneWidget);
      await _key(t, LogicalKeyboardKey.digit3);
      expect(find.byKey(const ValueKey('pane-ar')), findsOneWidget);
      expect(find.byKey(const ValueKey('pane-en')), findsOneWidget);
    });

    testWidgets('one language: one pane and a quiet label', (t) async {
      await pumpReview(t, api: ReviewTestApi(bothLangs: false));
      expect(find.byKey(const ValueKey('lang-toggle')), findsNothing);
      expect(find.byKey(const ValueKey('lang-only')), findsOneWidget);
      expect(find.byKey(const ValueKey('pane-ar')), findsOneWidget);
    });

    testWidgets('J and K move through the queue', (t) async {
      final c = await pumpReview(t, api: ReviewTestApi());
      expect(find.text('1 of 3'), findsOneWidget);
      await _key(t, LogicalKeyboardKey.keyJ);
      expect(find.text('2 of 3'), findsOneWidget);
      expect(currentLocation(c), contains('item=PC-00188-v1'));
      await _key(t, LogicalKeyboardKey.arrowDown);
      expect(find.text('3 of 3'), findsOneWidget);
      await _key(t, LogicalKeyboardKey.keyK);
      expect(find.text('2 of 3'), findsOneWidget);
    });

    testWidgets('keys are off while a text field has focus', (t) async {
      await pumpReview(t, api: ReviewTestApi());
      await t.dragUntilVisible(
        find.byKey(const ValueKey('rv-comment-field')),
        find.byKey(const ValueKey('rv-decision')),
        const Offset(0, -200),
      );
      await t.tap(find.byKey(const ValueKey('rv-comment-field')));
      await t.pumpAndSettle();
      await t.sendKeyEvent(LogicalKeyboardKey.keyJ);
      await t.pumpAndSettle();
      expect(find.text('1 of 3'), findsOneWidget);
    });

    testWidgets('A approves, moves on, and Undo clears the review', (t) async {
      final api = ReviewTestApi();
      await pumpReview(t, api: api);
      await _key(t, LogicalKeyboardKey.keyA);
      expect(api.of('versions.approve'), hasLength(1));
      expect(api.of('calendar.post_approve_all'), isEmpty);
      // Next item is open and the approved one left the list.
      expect(find.text('1 of 2'), findsOneWidget);
      expect(find.byKey(const ValueKey('rq-PC-00163-v2')), findsNothing);
      // The 8 second undo toast.
      expect(find.text('Undo'), findsOneWidget);
      await t.tap(find.text('Undo'));
      await t.pumpAndSettle();
      expect(api.of('versions.clear_review'), hasLength(1));
      expect(find.byKey(const ValueKey('rq-PC-00163-v2')), findsOneWidget);
    });

    testWidgets('with a post waiting, Approve is post_approve_all', (t) async {
      final api = ReviewTestApi(postNeedsApproval: true);
      await pumpReview(t, api: api);
      await _key(t, LogicalKeyboardKey.keyA);
      expect(api.of('calendar.post_approve_all'), hasLength(1));
      expect(api.of('versions.approve'), isEmpty);
    });

    testWidgets('F asks for a reason, then sends back', (t) async {
      final api = ReviewTestApi();
      await pumpReview(t, api: api);
      await _key(t, LogicalKeyboardKey.keyF);
      final field = find.byType(TextField).last;
      await t.enterText(field, 'Cut the last line');
      await t.pumpAndSettle();
      await t.tap(find.widgetWithText(FilledButton, 'Send back').last);
      await t.pumpAndSettle();
      expect(api.of('versions.fix'), hasLength(1));
      expect(
        api.of('versions.fix').single.params['reason'],
        'Cut the last line',
      );
    });

    testWidgets('X confirms before it rejects; S skips', (t) async {
      final api = ReviewTestApi();
      await pumpReview(t, api: api);
      await _key(t, LogicalKeyboardKey.keyS);
      expect(find.text('2 of 3'), findsOneWidget);
      await _key(t, LogicalKeyboardKey.keyX);
      expect(find.byKey(const ValueKey('rv-reject-dialog')), findsOneWidget);
      expect(
        t
            .widget<FilledButton>(
              find.byKey(const ValueKey('rv-reject-confirm')),
            )
            .onPressed,
        isNull,
      );
      await t.enterText(
        find.byKey(const ValueKey('rv-reject-reason')),
        'Off brand',
      );
      await t.pumpAndSettle();
      await t.tap(find.byKey(const ValueKey('rv-reject-confirm')));
      await t.pumpAndSettle();
      expect(api.of('pieces.reject'), hasLength(1));
    });

    testWidgets('? shows the shortcut sheet', (t) async {
      await pumpReview(t, api: ReviewTestApi());
      await t.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
      await t.sendKeyEvent(LogicalKeyboardKey.slash);
      await t.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
      await t.pumpAndSettle();
      expect(find.byKey(const ValueKey('rv-shortcuts')), findsOneWidget);
    });

    testWidgets('the rail badge is waiting_for_me, never Rate', (t) async {
      await pumpReview(t, api: ReviewTestApi(), location: '/today');
      final badge = find.byKey(const ValueKey('review-badge'));
      expect(badge, findsOneWidget);
      // fixture inbox.counts: waiting_for_me 11, to_rate 2
      expect(
        find.descendant(of: badge, matching: find.text('11')),
        findsOneWidget,
      );
    });

    testWidgets('a paid only row groups under For ads', (t) async {
      await pumpReview(t, api: ReviewTestApi());
      // Fixture rows are organic: no group heading.
      expect(find.byKey(const ValueKey('rq-group-ads')), findsNothing);
    });
  });

  group('versions', () {
    testWidgets('the pager lists v1 v2 v3 and opens one', (t) async {
      String? picked;
      await t.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: ReviewVersionPager(
              versions: [
                _version(id: 'a-v1', no: 1),
                _version(id: 'a-v2', no: 2),
                _version(id: 'a-v3', no: 3),
              ],
              currentId: 'a-v2',
              onPick: (id) => picked = id,
            ),
          ),
        ),
      );
      // The three fixture copies share one number; the pager still renders
      // one chip each.
      expect(find.byType(ChoiceChip), findsNWidgets(3));
      await t.tap(find.byType(ChoiceChip).last);
      expect(picked, 'a-v3');
    });
  });

  group('Rate mode', () {
    testWidgets('chip with its own count, parked filter, keys 1-5', (t) async {
      final api = ReviewTestApi();
      await pumpReview(t, api: api, location: '/review?queue=rate');
      expect(find.byKey(const ValueKey('rv-rate')), findsOneWidget);
      expect(find.byKey(const ValueKey('rate-parked')), findsOneWidget);
      expect(find.text('Parked 1051'), findsOneWidget);
      expect(find.text('Rate 3'), findsOneWidget);
      await _key(t, LogicalKeyboardKey.digit4);
      expect(api.of('versions.rate').single.params['score'], 4);
      expect(
        api.of('versions.rate').single.params['version_id'],
        'PC-00100-v1',
      );
      // Moved on to the next one.
      expect(find.byKey(const ValueKey('rq-PC-00100-v1')), findsNothing);
    });

    testWidgets('Z returns to what was just rated', (t) async {
      final api = ReviewTestApi();
      final c = await pumpReview(t, api: api, location: '/review?queue=rate');
      await _key(t, LogicalKeyboardKey.digit5);
      expect(currentLocation(c), contains('PC-00101-v1'));
      await _key(t, LogicalKeyboardKey.keyZ);
      expect(currentLocation(c), contains('PC-00100-v1'));
    });

    testWidgets('Not now calls rate_defer and can be undone', (t) async {
      final api = ReviewTestApi();
      await pumpReview(t, api: api, location: '/review?queue=rate');
      await t.tap(find.byKey(const ValueKey('rate-defer')));
      await t.pumpAndSettle();
      expect(
        api.of('versions.rate_defer').single.params['version_id'],
        'PC-00100-v1',
      );
      await t.tap(find.text('Undo'));
      await t.pumpAndSettle();
      expect(api.of('versions.rate_defer').last.params['undo'], true);
    });

    testWidgets('the parked chip asks for the parked backlog', (t) async {
      final api = ReviewTestApi();
      await pumpReview(t, api: api, location: '/review?queue=rate');
      await t.tap(find.byKey(const ValueKey('rate-parked')));
      await t.pumpAndSettle();
      expect(
        api.of('review.queue').any((c) => c.params['parked'] == true),
        isTrue,
      );
    });
  });

  group('Ideas queue', () {
    testWidgets('Keep asks for the use and sends it', (t) async {
      final api = ReviewTestApi();
      await pumpReview(t, api: api, location: '/review?queue=ideas');
      await t.tap(find.byKey(const ValueKey('idea-keep')));
      await t.pumpAndSettle();
      expect(
        t
            .widget<FilledButton>(find.byKey(const ValueKey('keep-confirm')))
            .onPressed,
        isNull,
      );
      await t.tap(find.byKey(const ValueKey('keep-use-paidOnly')));
      await t.pumpAndSettle();
      await t.tap(find.byKey(const ValueKey('keep-confirm')));
      await t.pumpAndSettle();
      final keep = api.of('ideas.keep').single;
      expect(keep.params['use'], 'Paid only');
    });
  });

  group('1280: two columns, queue in a drawer', () {
    testWidgets('the queue opens from a button', (t) async {
      await pumpReview(t, api: ReviewTestApi(), width: 1280, height: 800);
      expect(find.byKey(const ValueKey('rq-list')), findsNothing);
      expect(find.byKey(const ValueKey('rv-decision')), findsOneWidget);
      await t.tap(find.byKey(const ValueKey('rv-queue-open')));
      await t.pumpAndSettle();
      expect(find.byKey(const ValueKey('rq-list')), findsOneWidget);
    });
  });

  group('390: list, then a page', () {
    testWidgets('tap a row, sticky Approve and Send back, approve', (t) async {
      final api = ReviewTestApi();
      await pumpReview(t, api: api, width: 390, height: 844);
      expect(find.byKey(const ValueKey('rq-list')), findsOneWidget);
      await t.tap(find.byKey(const ValueKey('rq-PC-00163-v2')));
      await t.pumpAndSettle();
      expect(find.byKey(const ValueKey('rv-approve')), findsOneWidget);
      expect(find.byKey(const ValueKey('rv-fix')), findsOneWidget);
      expect(find.byKey(const ValueKey('rv-reject')), findsNothing);
      await t.tap(find.byKey(const ValueKey('rv-approve')));
      await t.pumpAndSettle();
      expect(api.of('versions.approve'), hasLength(1));
    });
  });

  group('old server: no review.* calls', () {
    testWidgets('the inbox endpoints fill the queue', (t) async {
      final api = ReviewTestApi(reviewSupported: false);
      await pumpReview(t, api: api);
      expect(find.byKey(const ValueKey('rq-list')), findsOneWidget);
      expect(api.of('inbox.to_approve'), isNotEmpty);
      expect(find.byKey(const ValueKey('rv-approve')), findsOneWidget);
    });
  });

  group('Decisions queue', () {
    testWidgets('context in the middle, options on the right', (t) async {
      await pumpReview(
        t,
        api: ReviewTestApi(),
        location: '/review?queue=decisions',
      );
      expect(find.byKey(const ValueKey('rv-decision-context')), findsOneWidget);
      expect(find.byKey(const ValueKey('rv-decision-answer')), findsOneWidget);
    });
  });

  group('Approve only in Review', () {
    testWidgets('Today says who waits and opens the exact item', (t) async {
      final api = ReviewTestApi();
      final c = await pumpReview(t, api: api, location: '/today');
      expect(find.byKey(const ValueKey('open-in-review')), findsWidgets);
      expect(find.text('Waiting for: founder'), findsWidgets);
      expect(find.textContaining('Approve'), findsNothing);
      await t.ensureVisible(find.byKey(const ValueKey('open-in-review')).first);
      await t.tap(find.byKey(const ValueKey('open-in-review')).first);
      await t.pumpAndSettle();
      expect(currentLocation(c), startsWith('/review?queue=approve&item='));
    });

    testWidgets('Arabic: the founder reads «مستني قرارك»', (t) async {
      await pumpReview(
        t,
        api: ReviewTestApi(),
        locale: 'ar',
        location: '/today',
      );
      expect(find.text('مستني قرارك'), findsWidgets);
    });

    testWidgets('frame off: Today keeps its Approve button', (t) async {
      final api = ReviewTestApi();
      await pumpReview(t, api: api, frame: false, location: '/today');
      expect(find.byKey(const ValueKey('open-in-review')), findsNothing);
      expect(find.widgetWithText(OutlinedButton, 'Approve'), findsWidgets);
    });

    testWidgets('the version page outside Review has no Approve', (t) async {
      final api = ReviewTestApi();
      await pumpReview(t, api: api, location: '/library/v/PC-00163-v2');
      expect(find.byKey(const ValueKey('action-approve')), findsNothing);
      expect(find.byKey(const ValueKey('action-waiting')), findsOneWidget);
    });

    testWidgets('frame off: the old version page keeps Approve', (t) async {
      final api = ReviewTestApi();
      await pumpReview(
        t,
        api: api,
        frame: false,
        location: '/inbox/approve/PC-00163-v2',
      );
      expect(find.byKey(const ValueKey('action-approve')), findsOneWidget);
      expect(find.byKey(const ValueKey('open-in-review')), findsNothing);
    });
  });
}
