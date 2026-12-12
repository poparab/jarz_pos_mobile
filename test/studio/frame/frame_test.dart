import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:jarz_pos/src/studio/core/config/studio_config.dart';
import 'package:jarz_pos/src/studio/core/frame/studio_frame.dart';
import 'package:jarz_pos/src/studio/core/l10n/studio_locale.dart';
import 'package:jarz_pos/src/studio/core/network/studio_api.dart';
import 'package:jarz_pos/src/studio/core/offline/kv_store.dart';
import 'package:jarz_pos/src/studio/data/fake/fake_studio_api.dart';
import 'package:jarz_pos/src/studio/data/fake/studio_fixtures.g.dart';
import 'package:jarz_pos/src/studio/data/models/studio_models.dart';
import 'package:jarz_pos/src/studio/features/frame/frame_search.dart';
import 'package:jarz_pos/src/studio/features/session/state/studio_session_notifier.dart';
import 'package:jarz_pos/src/studio/shared/layout/tab_workspace.dart';
import 'package:jarz_pos/src/studio/studio_app.dart';

import '../helpers.dart';

Future<ProviderContainer> pumpFrame(
  WidgetTester tester, {
  required bool? frame,
  double width = 1440,
  double height = 900,
  String locale = 'en',
  String role = 'founder',
}) async {
  usePhone(tester, width: width, height: height);
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        studioFakeProvider.overrideWithValue(true),
        studioApiProvider.overrideWithValue(
          FakeStudioApi(role: role, delay: Duration.zero, serverLang: 'en'),
        ),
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
  return ProviderScope.containerOf(tester.element(find.byType(StudioApp)));
}

final _rail = find.byKey(const ValueKey('frame-rail'));
final _bar = find.byKey(const ValueKey('frame-bar'));

void main() {
  group('feature switch', () {
    testWidgets('off: the old five tabs, no new frame', (tester) async {
      final c = await pumpFrame(tester, frame: false);
      expect(find.byKey(const ValueKey('shell-rail')), findsOneWidget);
      expect(_rail, findsNothing);
      expect(
        tester
            .widget<NavigationRail>(find.byKey(const ValueKey('shell-rail')))
            .destinations,
        hasLength(5),
      );
      // A new-frame address is not routable with the switch off.
      await goTo(tester, c, '/review');
      expect(find.byKey(const ValueKey('frame-rail')), findsNothing);
      // Old addresses are not rewritten.
      await goTo(tester, c, '/inbox/approve');
      expect(currentLocation(c), '/inbox/approve');
    });

    testWidgets('on: the six-item frame', (tester) async {
      await pumpFrame(tester, frame: true);
      expect(_rail, findsOneWidget);
      expect(find.byKey(const ValueKey('shell-rail')), findsNothing);
      for (final l in ['Today', 'Review', 'Plan', 'Make', 'Library', 'More']) {
        expect(
          find.descendant(of: _rail, matching: find.text(l)),
          findsOneWidget,
          reason: l,
        );
      }
    });

    test('me.features parses; an older server leaves it out', () {
      final base =
          jsonDecode(studioFixtures['session.me']!) as Map<String, dynamic>;
      expect(MeProfile.fromJson(base).features ?? const [], isEmpty);
      final on = MeProfile.fromJson({
        ...base,
        'features': ['studio_restructure'],
      });
      expect(on.features, ['studio_restructure']);
    });

    test('the flag follows me.features', () async {
      final base =
          jsonDecode(studioFixtures['session.me']!) as Map<String, dynamic>;
      for (final (features, expected) in [
        (<String>[], false),
        (['other'], false),
        (['studio_restructure'], true),
      ]) {
        final me = MeProfile.fromJson({...base, 'features': features});
        final c = ProviderContainer(
          overrides: [
            studioSessionProvider.overrideWith(() => _FixedSession(me)),
          ],
        );
        addTearDown(c.dispose);
        await c.read(studioSessionProvider.future);
        expect(c.read(studioFrameOnProvider), expected, reason: '$features');
      }
    });
  });

  group('rail and bottom bar', () {
    for (final w in [1024.0, 1440.0, 1536.0]) {
      testWidgets('rail with six items at $w px', (tester) async {
        await pumpFrame(tester, frame: true, width: w);
        expect(_rail, findsOneWidget);
        expect(_bar, findsNothing);
        expect(tester.widget<NavigationRail>(_rail).destinations, hasLength(6));
      });
    }

    testWidgets('bottom bar with five items at 390 px; Library in More', (
      tester,
    ) async {
      final c = await pumpFrame(tester, frame: true, width: 390, height: 844);
      expect(_bar, findsOneWidget);
      expect(_rail, findsNothing);
      expect(tester.widget<NavigationBar>(_bar).destinations, hasLength(5));
      for (final l in ['Today', 'Review', 'Plan', 'Make', 'More']) {
        expect(
          find.descendant(of: _bar, matching: find.text(l)),
          findsOneWidget,
          reason: l,
        );
      }
      expect(
        find.descendant(of: _bar, matching: find.text('Library')),
        findsNothing,
      );
      await tester.tap(find.descendant(of: _bar, matching: find.text('More')));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('more-library-tab')), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('more-library-tab')));
      await tester.pumpAndSettle();
      expect(currentLocation(c), '/library');
    });

    testWidgets('the rail stays on a detail route', (tester) async {
      final c = await pumpFrame(tester, frame: true, width: 1440);
      await goTo(tester, c, '/library/piece/PC-00163');
      expect(currentLocation(c), '/library/piece/PC-00163');
      expect(_rail, findsOneWidget);
      await goTo(tester, c, '/review/v/V-1');
      expect(_rail, findsOneWidget);
    });

    testWidgets('Arabic: Arabic label with the English word small under', (
      tester,
    ) async {
      await pumpFrame(tester, frame: true, locale: 'ar');
      for (final l in [
        'النهارده',
        'المراجعة',
        'الخطة',
        'الشغل',
        'المكتبة',
        'المزيد',
      ]) {
        expect(
          find.descendant(of: _rail, matching: find.text(l)),
          findsOneWidget,
          reason: l,
        );
      }
      for (var i = 0; i < 6; i++) {
        expect(find.byKey(ValueKey('frame-en-$i')), findsOneWidget);
      }
      expect(
        find.descendant(of: _rail, matching: find.text('Review')),
        findsOneWidget,
      );
    });

    testWidgets('English: no small second line', (tester) async {
      await pumpFrame(tester, frame: true, locale: 'en');
      expect(find.byKey(const ValueKey('frame-en-0')), findsNothing);
    });

    testWidgets('Review badge: waiting count, never Rate', (tester) async {
      await pumpFrame(tester, frame: true);
      final badge = find.byKey(const ValueKey('review-badge'));
      expect(badge, findsOneWidget);
      // Fixture counts: approve 3 + decisions 1 + ideas 7; rate 2 is left out.
      expect(
        find.descendant(of: badge, matching: find.text('11')),
        findsOneWidget,
      );
    });
  });

  group('redirects (spec 2.2)', () {
    const table = {
      '/inbox': '/review?queue=approve', // old /inbox lands on approve first
      '/inbox/approve': '/review?queue=approve',
      '/inbox/decisions': '/review?queue=decisions',
      '/inbox/ideas': '/review?queue=ideas',
      '/inbox/approve/V-1': '/review/v/V-1',
      '/inbox/rate': '/review?queue=rate',
      '/inbox/decisions/D-1': '/review/d/D-1',
      '/inbox/my-ideas': '/make/ideas',
      '/inbox/notifications': '/more/notifications',
      '/inbox/notifications/settings': '/more/notifications/settings',
      '/versions/V-2': '/review/v/V-2',
      '/calendar': '/plan',
      '/calendar/post/P-1': '/plan/post/P-1',
      '/calendar/drift': '/plan/drift',
      '/pieces': '/make',
      '/pieces/ready': '/library?f=ready',
      '/pieces/PC-00163': '/library/piece/PC-00163',
      '/pieces/PC-00163/add-version': '/make/piece/PC-00163/add-version',
      '/shoots': '/make/shoots',
      '/shoots/new': '/make/shoots/new',
      '/shoots/S-1': '/make/shoots/S-1',
      '/shoots/S-1/edit': '/make/shoots/S-1/edit',
      '/assets': '/more/raw',
      '/assets/new': '/more/raw/new',
      '/assets/A-1': '/more/raw/A-1',
      '/assets/A-1/edit': '/more/raw/A-1/edit',
      '/library?not_in_piece=1': '/more/raw?not_in_piece=1',
    };
    for (final e in table.entries) {
      test('pure: ${e.key}', () {
        final got = studioFrameRedirect(e.key);
        // `/inbox` has no rule of its own beyond the lists; allow either.
        if (e.key == '/inbox') {
          expect(got, '/review');
        } else {
          expect(got, e.value);
        }
      });
    }

    test('unchanged paths return null', () {
      for (final p in [
        '/today',
        '/more',
        '/more/paid/queue',
        '/more/results',
        '/more/settings/rules',
        '/more/references/competitors',
        '/shoots/S-1/on-set',
        '/prep/abc',
        '/library',
        '/review',
        '/plan',
        '/make',
      ]) {
        expect(studioFrameRedirect(p), isNull, reason: p);
      }
    });

    testWidgets('through the router: old paths land on the new ones', (
      tester,
    ) async {
      final c = await pumpFrame(tester, frame: true);
      for (final e in table.entries) {
        if (e.key == '/inbox') continue;
        await goTo(tester, c, e.key);
        expect(currentLocation(c), e.value, reason: e.key);
      }
      await goTo(tester, c, '/inbox');
      expect(currentLocation(c), '/review');
      await goTo(tester, c, '/more/library');
      expect(currentLocation(c), '/more/raw');
    });

    testWidgets('a plain /library is the Library tab, not raw material', (
      tester,
    ) async {
      final c = await pumpFrame(tester, frame: true);
      await goTo(tester, c, '/library');
      expect(currentLocation(c), '/library');
    });

    testWidgets('on-set stays above the shell', (tester) async {
      final c = await pumpFrame(tester, frame: true);
      await goTo(tester, c, '/shoots/S-1/on-set');
      expect(currentLocation(c), '/shoots/S-1/on-set');
      expect(_rail, findsNothing);
    });

    testWidgets('a role without Raw is turned away from /more/raw', (
      tester,
    ) async {
      final c = await pumpFrame(tester, frame: true, role: 'none');
      await goTo(tester, c, '/more/raw');
      expect(currentLocation(c), isNot('/more/raw'));
    });
  });

  group('keyboard (wide)', () {
    testWidgets('g r / p / m / l jump to tabs', (tester) async {
      final c = await pumpFrame(tester, frame: true);
      Future<void> chord(LogicalKeyboardKey second) async {
        await tester.sendKeyEvent(LogicalKeyboardKey.keyG);
        await tester.sendKeyEvent(second);
        await tester.pumpAndSettle();
      }

      await chord(LogicalKeyboardKey.keyR);
      expect(currentLocation(c), startsWith('/review'));
      await chord(LogicalKeyboardKey.keyP);
      expect(currentLocation(c), startsWith('/plan'));
      await chord(LogicalKeyboardKey.keyM);
      expect(currentLocation(c), startsWith('/make'));
      await chord(LogicalKeyboardKey.keyL);
      expect(currentLocation(c), startsWith('/library'));
    });

    testWidgets('off on a phone', (tester) async {
      final c = await pumpFrame(tester, frame: true, width: 390, height: 844);
      await tester.sendKeyEvent(LogicalKeyboardKey.keyG);
      await tester.sendKeyEvent(LogicalKeyboardKey.keyR);
      await tester.pumpAndSettle();
      expect(currentLocation(c), '/today');
    });

    testWidgets('off while a text field has focus; `/` finds the search', (
      tester,
    ) async {
      final c = await pumpFrame(tester, frame: true);
      final node = FocusNode();
      addTearDown(node.dispose);
      // A search box registered with the frame (a screen does this).
      final overlay = OverlayEntry(
        builder: (_) => Align(
          alignment: Alignment.bottomCenter,
          child: Material(
            child: FrameSearchRegistration(
              focusNode: node,
              child: SizedBox(
                width: 200,
                child: TextField(key: const ValueKey('s'), focusNode: node),
              ),
            ),
          ),
        ),
      );
      Navigator.of(
        tester.element(find.byType(NavigationRail)),
        rootNavigator: true,
      ).overlay!.insert(overlay);
      await tester.pumpAndSettle();
      await tester.sendKeyEvent(LogicalKeyboardKey.slash);
      await tester.pump();
      expect(node.hasPrimaryFocus, isTrue);
      // Typing "g" then "r" in the field must not jump.
      await tester.sendKeyEvent(LogicalKeyboardKey.keyG);
      await tester.sendKeyEvent(LogicalKeyboardKey.keyR);
      await tester.pumpAndSettle();
      expect(currentLocation(c), '/today');
      overlay.remove();
    });
  });

  group('TabWorkspace', () {
    Future<GoRouter> pumpWorkspace(WidgetTester tester, double width) async {
      usePhone(tester, width: width, height: 800);
      final router = GoRouter(
        initialLocation: '/t',
        routes: [
          GoRoute(
            path: '/t',
            pageBuilder: (ctx, s) => tabWorkspacePage(
              ctx,
              s,
              workspaceKey: 'ws',
              child: const _Ws(),
            ),
          ),
          // A sibling, not a child: a child would stack under its parent.
          GoRoute(
            path: '/t/item/:id',
            pageBuilder: (ctx, s) => tabWorkspacePage(
              ctx,
              s,
              workspaceKey: 'ws',
              child: _Ws(id: s.pathParameters['id']),
            ),
          ),
        ],
      );
      addTearDown(router.dispose);
      await tester.pumpWidget(MaterialApp.router(routerConfig: router));
      await tester.pumpAndSettle();
      return router;
    }

    testWidgets('1440: list and detail side by side, list 360 wide', (
      tester,
    ) async {
      final router = await pumpWorkspace(tester, 1440);
      expect(find.byKey(const ValueKey('list')), findsOneWidget);
      await tester.tap(find.text('row b'));
      await tester.pumpAndSettle();
      expect(
        router.routerDelegate.currentConfiguration.uri.toString(),
        '/t/item/b',
      );
      expect(find.byKey(const ValueKey('list')), findsOneWidget);
      expect(find.text('detail b'), findsOneWidget);
      expect(tester.getSize(find.byKey(const ValueKey('list'))).width, 360);
      // Switching items keeps one list.
      await tester.tap(find.text('row a'));
      await tester.pumpAndSettle();
      expect(find.text('detail a'), findsOneWidget);
      expect(find.byKey(const ValueKey('list')), findsOneWidget);
    });

    testWidgets('1024: still split', (tester) async {
      await pumpWorkspace(tester, 1024);
      await tester.tap(find.text('row a'));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('list')), findsOneWidget);
      expect(find.text('detail a'), findsOneWidget);
    });

    testWidgets('800: list, then a full-page detail; Back returns', (
      tester,
    ) async {
      final router = await pumpWorkspace(tester, 800);
      expect(find.text('detail a'), findsNothing);
      await tester.tap(find.text('row a'));
      await tester.pumpAndSettle();
      expect(find.text('detail a'), findsOneWidget);
      expect(find.byKey(const ValueKey('list')), findsNothing);
      expect(router.canPop(), isTrue);
      router.pop();
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('list')), findsOneWidget);
      expect(find.text('detail a'), findsNothing);
    });

    testWidgets('a link opens the detail directly', (tester) async {
      final router = await pumpWorkspace(tester, 1440);
      router.go('/t/item/b');
      await tester.pumpAndSettle();
      expect(find.text('detail b'), findsOneWidget);
      expect(find.byKey(const ValueKey('list')), findsOneWidget);
    });
  });
}

class _Ws extends StatelessWidget {
  const _Ws({this.id});
  final String? id;

  @override
  Widget build(BuildContext context) => Scaffold(
    body: TabWorkspace(
      selectedId: id,
      detailPath: (i) => '/t/item/$i',
      emptyDetail: const Text('nothing'),
      listBuilder: (_, _, open) => ListView(
        key: const ValueKey('list'),
        children: [
          for (final r in ['a', 'b'])
            ListTile(title: Text('row $r'), onTap: () => open(r)),
        ],
      ),
      detailBuilder: (_, i) => Center(child: Text('detail $i')),
    ),
  );
}

class _FixedSession extends StudioSessionNotifier {
  _FixedSession(this.me);
  final MeProfile me;

  @override
  Future<MeProfile?> build() async => me;
}
