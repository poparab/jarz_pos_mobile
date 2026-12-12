import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:jarz_pos/src/studio/core/config/studio_config.dart';
import 'package:jarz_pos/src/studio/core/frame/studio_frame.dart';
import 'package:jarz_pos/src/studio/core/l10n/studio_locale.dart';
import 'package:jarz_pos/src/studio/core/network/studio_api.dart';
import 'package:jarz_pos/src/studio/core/offline/kv_store.dart';
import 'package:jarz_pos/src/studio/data/fake/fake_studio_api.dart';
import 'package:jarz_pos/src/studio/features/frame/frame_search.dart';
import 'package:jarz_pos/src/studio/features/make/state/make_state.dart';
import 'package:jarz_pos/src/studio/features/pieces/state/piece_filters.dart';
import 'package:jarz_pos/src/studio/studio_app.dart';

import 'package:jarz_pos/src/studio/shared/studio_chips.dart';
import '../helpers.dart';
import '../pieces/harness.dart' show patchedFixtures;

Future<ProviderContainer> pumpMake(
  WidgetTester tester, {
  double width = 1536,
  double height = 800,
  String locale = 'en',
  String role = 'founder',
  String location = '/make',
  bool makingList = false,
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
            // The fake ignores `stage`: the list serves making-stage pieces.
            fixtures: makingList
                ? patchedFixtures({
                    'pieces.list': (j) {
                      for (final i in j['items'] as List) {
                        i['stage'] = 'To edit';
                      }
                    },
                  })
                : null,
          ),
        ),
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
  return c;
}

Future<void> _tapTab(WidgetTester tester, String key) async {
  await tester.ensureVisible(find.byKey(ValueKey(key)));
  await tester.pumpAndSettle();
  await tester.tap(find.byKey(ValueKey(key)));
  await tester.pumpAndSettle();
}

Finder _k(String key) => find.byKey(ValueKey(key));

void main() {
  group('board, wide (1536 px)', () {
    testWidgets('only the four making stages', (tester) async {
      await pumpMake(tester);
      for (final s in ['Idea', 'Script', 'To shoot', 'To edit']) {
        expect(_k('make-column-$s'), findsOneWidget, reason: s);
      }
      for (final s in [
        'In review',
        'Approved',
        'Scheduled',
        'Posted',
        'Read',
      ]) {
        expect(_k('make-column-$s'), findsNothing, reason: s);
      }
      expect(makeStages.map((s) => s.wire), [
        'Idea',
        'Script',
        'To shoot',
        'To edit',
      ]);
      // No Organic / Paid switch.
      expect(_k('studio-mode-switch'), findsNothing);
      // The rail stays.
      expect(_k('frame-rail'), findsOneWidget);
      // Cards carry a Use chip.
      expect(
        find.descendant(of: _k('make-card-PC-00331'), matching: _k('use-chip')),
        findsOneWidget,
      );
    });

    testWidgets('sub-views are Board, List, Shoots, My ideas', (tester) async {
      await pumpMake(tester);
      for (final k in [
        'make-sub-board',
        'make-sub-list',
        'make-sub-shoots',
        'make-sub-ideas',
      ]) {
        expect(_k(k), findsOneWidget, reason: k);
      }
    });

    testWidgets('use chips narrow the cards', (tester) async {
      await pumpMake(tester);
      expect(_k('make-card-PC-00331'), findsOneWidget); // Feed only
      expect(_k('make-card-PC-00101'), findsOneWidget); // Trial + paid

      await tester.tap(_k('make-use-ads'));
      await tester.pumpAndSettle();
      expect(_k('make-card-PC-00331'), findsNothing);
      expect(_k('make-card-PC-00101'), findsOneWidget);
      expect(_k('make-card-PC-00112'), findsOneWidget); // Feed + paid

      await tester.tap(_k('make-use-feed'));
      await tester.pumpAndSettle();
      expect(_k('make-card-PC-00331'), findsOneWidget);
      expect(_k('make-card-PC-00101'), findsOneWidget); // trial feed + paid

      await tester.tap(_k('make-use-all'));
      await tester.pumpAndSettle();
      expect(_k('make-card-PC-00331'), findsOneWidget);
    });

    testWidgets('search is registered with the frame and sends q', (
      tester,
    ) async {
      final c = await pumpMake(tester);
      expect(c.read(frameSearchRegistryProvider).focus(), isTrue);
      await tester.pump();
      await tester.enterText(_k('make-search'), 'PC-00101');
      await tester.pump(const Duration(milliseconds: 400));
      await tester.pumpAndSettle();
      expect(c.read(pieceFiltersProvider).q, 'PC-00101');
    });

    testWidgets('a card opens the panel beside the board', (tester) async {
      final c = await pumpMake(tester);
      expect(_k('tab-workspace-panel'), findsNothing);
      await tester.tap(_k('piece-card-PC-00112'));
      await tester.pumpAndSettle();
      expect(currentLocation(c), '/make/piece/PC-00112');
      expect(_k('tab-workspace-panel'), findsOneWidget);
      expect(_k('panel-bar'), findsOneWidget);
      // The board and the rail are still there.
      expect(_k('make-column-Idea'), findsOneWidget);
      expect(_k('frame-rail'), findsOneWidget);

      // Close goes back to the bare board.
      await tester.tap(_k('panel-close'));
      await tester.pumpAndSettle();
      expect(currentLocation(c), '/make');
      expect(_k('tab-workspace-panel'), findsNothing);
      expect(_k('make-column-Idea'), findsOneWidget);
    });

    testWidgets('opening another card swaps the panel only', (tester) async {
      final c = await pumpMake(tester);
      await tester.tap(_k('piece-card-PC-00112'));
      await tester.pumpAndSettle();
      await tester.tap(_k('piece-card-PC-00101'));
      await tester.pumpAndSettle();
      expect(currentLocation(c), '/make/piece/PC-00101');
      expect(_k('tab-workspace-panel'), findsOneWidget);
    });

    testWidgets('panel: waiting for founder, Open in Review, no Approve', (
      tester,
    ) async {
      final c = await pumpMake(tester);
      await tester.tap(_k('piece-card-PC-00112'));
      await tester.pumpAndSettle();
      expect(_k('panel-waiting'), findsOneWidget);
      expect(find.text('Waiting for: founder'), findsOneWidget);
      expect(find.text('Approve'), findsNothing);
      expect(_k('move-Approved'), findsNothing);
      await tester.ensureVisible(_k('open-in-review'));
      await tester.tap(_k('open-in-review'));
      await tester.pumpAndSettle();
      expect(currentLocation(c), '/review/v/PC-00163-v2');
    });

    testWidgets('panel: the version pager moves in place', (tester) async {
      final c = await pumpMake(tester);
      await tester.tap(_k('piece-card-PC-00112'));
      await tester.pumpAndSettle();
      await tester.scrollUntilVisible(
        _k('version-prev'),
        200,
        scrollable: find
            .descendant(of: _k('piece-body'), matching: find.byType(Scrollable))
            .first,
      );
      await tester.ensureVisible(_k('version-prev'));
      await tester.pumpAndSettle();
      expect(find.text('Version 2 of 2 · Current'), findsOneWidget);
      await tester.tap(_k('version-prev'));
      await tester.pumpAndSettle();
      expect(
        tester.widget<Text>(_k('version-pager-label')).data,
        startsWith('Version 1 of 2'),
      );
      // Nothing was pushed: still on the piece.
      expect(currentLocation(c), '/make/piece/PC-00112');
      await tester.tap(_k('version-next'));
      await tester.pumpAndSettle();
      expect(
        tester.widget<Text>(_k('version-pager-label')).data,
        startsWith('Version 2 of 2'),
      );
      tester.widget<StudioChoiceChip>(_k('version-chip-1')).onSelected!(true);
      await tester.pumpAndSettle();
      expect(
        tester.widget<Text>(_k('version-pager-label')).data,
        startsWith('Version 1 of 2'),
      );
    });

    testWidgets('List view shows the stage chips and the panel', (
      tester,
    ) async {
      final c = await pumpMake(tester, makingList: true);
      await tester.tap(_k('make-sub-list'));
      await tester.pumpAndSettle();
      expect(_k('make-list'), findsOneWidget);
      for (final s in ['all', 'Idea', 'Script', 'To shoot', 'To edit']) {
        expect(_k('make-list-stage-$s'), findsOneWidget, reason: s);
      }
      expect(_k('make-list-stage-In review'), findsNothing);
      await tester.tap(find.byType(Card).first);
      await tester.pumpAndSettle();
      expect(currentLocation(c), startsWith('/make/piece/'));
      expect(_k('tab-workspace-panel'), findsOneWidget);
      // One split only: the old Pieces list is not mounted inside.
      expect(_k('pieces-view-switch'), findsNothing);
    });
  });

  group('board layout by width', () {
    testWidgets('1536: four columns side by side, compact cards', (
      tester,
    ) async {
      await pumpMake(tester);
      final xs = [
        for (final s in ['Idea', 'Script', 'To shoot', 'To edit'])
          tester.getTopLeft(_k('make-column-$s')).dx,
      ];
      expect(xs[0] < xs[1] && xs[1] < xs[2] && xs[2] < xs[3], isTrue);
      expect(_k('make-board-wide'), findsOneWidget);
      final h = tester.getSize(_k('piece-card-PC-00331')).height;
      expect(h, lessThan(130));
      expect(tester.getSize(_k('make-column-Idea')).width, greaterThan(250));
    });

    testWidgets('1024: columns scroll sideways', (tester) async {
      await pumpMake(tester, width: 1024);
      final board = tester.widget<ListView>(_k('make-board-wide'));
      expect(board.scrollDirection, Axis.horizontal);
      expect(_k('make-column-Idea'), findsOneWidget);
    });
  });

  group('phone (390 px)', () {
    testWidgets('stage chips, one stage at a time', (tester) async {
      await pumpMake(tester, width: 390, height: 844);
      for (final s in ['Idea', 'Script', 'To shoot', 'To edit']) {
        expect(_k('make-tab-$s'), findsOneWidget, reason: s);
      }
      expect(_k('make-tab-In review'), findsNothing);
      expect(_k('make-card-PC-00331'), findsOneWidget);
      await _tapTab(tester, 'make-tab-To shoot');
      await tester.pumpAndSettle();
      expect(_k('make-card-PC-00101'), findsOneWidget);
      expect(_k('make-card-PC-00331'), findsNothing);
    });

    testWidgets('a card opens the piece as a full page, Back returns', (
      tester,
    ) async {
      final c = await pumpMake(tester, width: 390, height: 844);
      await _tapTab(tester, 'make-tab-To edit');
      await tester.pumpAndSettle();
      await tester.tap(_k('piece-card-PC-00112'));
      await tester.pumpAndSettle();
      // A phone pushes the piece over the board: a page, not a side panel.
      expect(_k('tab-workspace-panel'), findsNothing);
      expect(_k('panel-bar'), findsOneWidget);
      expect(_k('panel-waiting'), findsOneWidget);
      await tester.tap(_k('panel-back'));
      await tester.pumpAndSettle();
      expect(currentLocation(c), '/make');
      expect(_k('make-tab-Idea'), findsOneWidget);
    });

    testWidgets('Arabic labels', (tester) async {
      await pumpMake(tester, width: 390, height: 844, locale: 'ar');
      expect(find.text('اللوحة'), findsOneWidget);
      expect(find.text('أفكاري'), findsOneWidget);
      expect(find.text('إعلانات بس'), findsOneWidget);
      await _tapTab(tester, 'make-tab-To edit');
      await tester.pumpAndSettle();
      await tester.tap(_k('piece-card-PC-00112'));
      await tester.pumpAndSettle();
      expect(find.text('مستني الموافقة'), findsOneWidget);
      expect(find.text('افتح في المراجعة'), findsOneWidget);
    });
  });
}
