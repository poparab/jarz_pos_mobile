import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:jarz_pos/src/studio/core/config/studio_config.dart';
import 'package:jarz_pos/src/studio/core/frame/studio_frame.dart';
import 'package:jarz_pos/src/studio/core/l10n/studio_locale.dart';
import 'package:jarz_pos/src/studio/core/network/studio_api.dart';
import 'package:jarz_pos/src/studio/core/offline/kv_store.dart';
import 'package:jarz_pos/src/studio/data/fake/fake_studio_api.dart';
import 'package:jarz_pos/src/studio/data/fake/studio_fixtures.g.dart';
import 'package:jarz_pos/src/studio/data/models/studio_models.dart';
import 'package:jarz_pos/src/studio/features/calendar/state/calendar_state.dart';
import 'package:jarz_pos/src/studio/features/paid/presentation/paid_round_screen.dart';
import 'package:jarz_pos/src/studio/features/review_ws/review_ws_queue.dart';
import 'package:jarz_pos/src/studio/studio_app.dart';

import '../helpers.dart';
import '../more/more_test_utils.dart';
import '../pieces/harness.dart' show patchedFixtures;

Finder _k(String key) => find.byKey(ValueKey(key));

class _Lead extends RecordingApi {
  _Lead({super.fixtures}) : super(role: 'lead');
}

/// Rows shaped like staging: the first dated, then paid-only remakes at In
/// review with no post. [flagged] false leaves `for_ads` false (only the
/// piece's own `use` says Paid only).
List<ReviewRow> _rows({required bool flagged}) {
  final q = jsonDecode(studioFixtures['review.queue']!) as Map<String, dynamic>;
  final first = (q['items'] as List).first as Map<String, dynamic>;
  ReviewRow row(String id, {required bool ads}) {
    final j = jsonDecode(jsonEncode(first)) as Map<String, dynamic>;
    j['id'] = id;
    j['title'] = 'Remake $id';
    (j['version'] as Map)['id'] = id;
    (j['piece'] as Map)['id'] = id.split('-v').first;
    (j['piece'] as Map)['use'] = ads ? 'Paid only' : 'Feed + paid';
    j['for_ads'] = ads && flagged;
    j['next_slot'] = ads ? null : '2026-12-01T13:00:00+02:00';
    return ReviewRow.fromJson(j);
  }

  return [
    // The server's order can put paid-only rows first; the group still comes
    // after every dated row.
    row('PC-00500-v1', ads: true),
    row('PC-00501-v1', ads: false),
    row('PC-00502-v1', ads: true),
  ];
}

Future<void> _pumpQueue(
  WidgetTester tester,
  List<ReviewRow> rows, {
  String locale = 'en',
}) async {
  usePhone(tester, width: 1536, height: 790);
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        studioLocaleProvider.overrideWith((ref) => Locale(locale)),
        studioKvStoreProvider.overrideWithValue(
          MemoryKvStore({'studio.lang.device': locale}),
        ),
      ],
      child: MaterialApp(
        locale: Locale(locale),
        supportedLocales: const [Locale('en'), Locale('ar')],
        localizationsDelegates: const [
          GlobalMaterialLocalizations.delegate,
          GlobalWidgetsLocalizations.delegate,
          GlobalCupertinoLocalizations.delegate,
        ],
        home: Scaffold(
          body: ReviewQueueList(
            rows: rows,
            selectedId: null,
            onOpen: (_) {},
            emptyChild: const SizedBox(),
          ),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

void main() {
  group('1. Review queue groups paid only pieces', () {
    for (final flagged in [true, false]) {
      testWidgets('for_ads=$flagged: one group after the dated rows', (
        tester,
      ) async {
        await _pumpQueue(tester, _rows(flagged: flagged));
        expect(_k('rq-group-ads'), findsOneWidget);
        expect(find.text('For ads (no date)'), findsOneWidget);
        final heading = tester.getTopLeft(_k('rq-group-ads')).dy;
        expect(
          tester.getTopLeft(_k('rq-PC-00501-v1')).dy,
          lessThan(heading),
          reason: 'the dated row comes before the heading',
        );
        expect(
          tester.getTopLeft(_k('rq-PC-00500-v1')).dy,
          greaterThan(heading),
        );
        expect(
          tester.getTopLeft(_k('rq-PC-00502-v1')).dy,
          greaterThan(heading),
        );
      });
    }

    testWidgets('Arabic heading', (tester) async {
      await _pumpQueue(tester, _rows(flagged: true), locale: 'ar');
      expect(find.text('للإعلانات (بدون ميعاد)'), findsOneWidget);
    });

    testWidgets('no paid only row, no heading', (tester) async {
      await _pumpQueue(tester, [_rows(flagged: true)[1]]);
      expect(_k('rq-group-ads'), findsNothing);
    });
  });

  group('2. A round opens with its content on a wide window', () {
    testWidgets('1536 wide: the dates and the ads show, no layout error', (
      tester,
    ) async {
      await pumpMore(
        tester,
        const PaidRoundScreen(roundCode: 'R2b'),
        api: _Lead(),
        size: const Size(1536, 790),
      );
      expect(tester.takeException(), isNull);
      expect(find.text('Launch date'), findsOneWidget);
      expect(find.text('Day 7 read'), findsOneWidget);
      expect(_k('round-body'), findsOneWidget);
    });

    testWidgets('a round with no ads still shows its dates', (tester) async {
      await pumpMore(
        tester,
        const PaidRoundScreen(roundCode: 'R4'),
        api: _Lead(
          fixtures: patchedFixtures({
            'paid.round_get': (j) {
              j['ads'] = [];
              j['state_counts'] = {};
            },
          }),
        ),
        size: const Size(1536, 790),
      );
      expect(tester.takeException(), isNull);
      expect(find.text('Launch date'), findsOneWidget);
    });
  });

  group('3 and 4. Plan moments', () {
    Future<ProviderContainer> pump(
      WidgetTester tester, {
      double width = 1536,
    }) async {
      usePhone(tester, width: width, height: 790);
      final fixtures = patchedFixtures({
        'calendar.range': (j) {
          final m = Map<String, dynamic>.from(
            ((j['moments'] as List).last as Map).cast<String, dynamic>(),
          );
          m['id'] = 'MOM-HERO';
          m['kind'] = 'hero_window';
          m['title'] = 'December Hero window';
          m['date'] = '2026-12-02';
          m['effective_date'] = '2026-12-02';
          m['actions'] = ['edit', 'move'];
          (j['moments'] as List).add(m);
        },
      });
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            studioFakeProvider.overrideWithValue(true),
            studioApiProvider.overrideWithValue(
              FakeStudioApi(
                role: 'founder',
                delay: Duration.zero,
                serverLang: 'en',
                fixtures: fixtures,
              ),
            ),
            studioKvStoreProvider.overrideWithValue(
              MemoryKvStore({'studio.lang.device': 'en'}),
            ),
            studioFakeRoleProvider.overrideWithValue('founder'),
            studioLocaleProvider.overrideWith((ref) => const Locale('en')),
            studioFrameOverrideProvider.overrideWithValue(true),
            calendarTodayProvider.overrideWithValue(DateTime(2026, 11, 28)),
          ],
          child: const StudioApp(),
        ),
      );
      await tester.pumpAndSettle();
      final c = ProviderScope.containerOf(
        tester.element(find.byType(StudioApp)),
      );
      await goTo(tester, c, '/plan');
      return c;
    }

    testWidgets('a moment opens as the side panel on a wide window', (
      tester,
    ) async {
      final c = await pump(tester);
      await tester.tap(_k('moment-chip-MOM-HERO'));
      await tester.pumpAndSettle();
      expect(currentLocation(c), '/plan/moment/MOM-HERO');
      expect(_k('tab-workspace-panel'), findsOneWidget);
      expect(_k('moment-panel'), findsOneWidget);
      // The week is still there beside it, and no sheet was opened.
      expect(_k('week-wide'), findsOneWidget);
      expect(find.byType(BottomSheet), findsNothing);
      expect(find.text('December Hero window'), findsWidgets);
      await tester.tap(_k('moment-panel-close'));
      await tester.pumpAndSettle();
      expect(currentLocation(c), '/plan');
      expect(_k('tab-workspace-panel'), findsNothing);
    });

    testWidgets('a post still opens as the side panel', (tester) async {
      final c = await pump(tester);
      await tester.tap(_k('post-tile-SP-2026-00218'));
      await tester.pumpAndSettle();
      expect(currentLocation(c), '/plan/post/SP-2026-00218');
      expect(_k('tab-workspace-panel'), findsOneWidget);
      expect(find.byType(BottomSheet), findsNothing);
    });

    testWidgets('a moment is a bottom sheet on a phone', (tester) async {
      await pump(tester, width: 390);
      await tester.ensureVisible(_k('moment-chip-MOM-HERO'));
      await tester.pumpAndSettle();
      await tester.tap(_k('moment-chip-MOM-HERO'));
      await tester.pumpAndSettle();
      expect(find.byType(BottomSheet), findsOneWidget);
    });

    testWidgets('a day with a moment has no "Nothing planned" line', (
      tester,
    ) async {
      await pump(tester);
      final day = find.byKey(const ValueKey('day-2026-12-02'));
      expect(day, findsOneWidget);
      expect(
        find.descendant(of: day, matching: find.text('Nothing planned')),
        findsNothing,
      );
      expect(
        find.descendant(of: day, matching: _k('moment-chip-MOM-HERO')),
        findsOneWidget,
      );
      // An empty day keeps it.
      final empty = find.byKey(const ValueKey('day-2026-12-03'));
      expect(
        find.descendant(of: empty, matching: find.text('Nothing planned')),
        findsOneWidget,
      );
    });
  });
}
