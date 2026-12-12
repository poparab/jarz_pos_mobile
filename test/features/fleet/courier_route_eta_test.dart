import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:jarz_pos/l10n/app_localizations.dart';
import 'package:jarz_pos/src/features/fleet/data/models/courier_tracking_models.dart';
import 'package:jarz_pos/src/features/fleet/data/models/fleet_models.dart';
import 'package:jarz_pos/src/features/fleet/presentation/courier_tracking_labels.dart';
import 'package:jarz_pos/src/features/fleet/presentation/widgets/courier_live_panels.dart';

final _now = DateTime(2026, 12, 12, 19, 5);

CourierPosition _courier(
  List<Map<String, dynamic>> orders, {
  Object? routeSummary,
}) => CourierPosition.fromJson(
  {
    'party_type': 'Employee',
    'party': 'HR-EMP-5',
    'courier_name': 'Ahmed',
    'lat': 30.05,
    'lng': 31.24,
    'orders': orders,
    'route_summary': ?routeSummary,
  },
  branch: 'Nasr city',
  branchAsOf: _now,
  ttl: const Duration(minutes: 15),
  fetchedAt: _now,
);

Map<String, dynamic> _order(String inv, Map<String, dynamic> extra) => {
  'invoice': inv,
  'customer_name': 'Cust $inv',
  'address': '12 Abbas St',
  'lat': 30.06,
  'lng': 31.25,
  'out_since': '2026-12-12 18:07:00',
  ...extra,
};

Future<void> _pumpPanel(
  WidgetTester tester,
  CourierPosition courier, {
  String lang = 'en',
}) async {
  tester.view.physicalSize = const Size(400, 900);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    MaterialApp(
      locale: Locale(lang),
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      home: Scaffold(
        body: CourierDetailPanel(
          courier: courier,
          now: _now,
          route: null,
          onClose: () {},
        ),
      ),
    ),
  );
  await tester.pump();
}

void main() {
  group('parsing', () {
    test('reads route fields per order and the courier summary', () {
      final c = _courier(
        [
          _order('A', {
            'route_position': 2,
            'eta': '2026-12-12T19:18:00',
            'eta_minutes': 13,
            'late_by_s': 600,
          }),
        ],
        routeSummary: {
          'total_duration_s': 2520.0,
          'finish_at': '2026-12-12T19:47:00',
          'engine': 'haversine',
          'saving_s': 580,
        },
      );
      final o = c.orders.single;
      expect(o.routePosition, 2);
      expect(o.eta, DateTime(2026, 12, 12, 19, 18));
      expect(o.etaMinutes, 13);
      expect(o.lateBySeconds, 600);
      expect(o.isLate, isTrue);
      final s = c.routeSummary!;
      expect(s.totalDuration, const Duration(seconds: 2520));
      expect(s.finishAt, DateTime(2026, 12, 12, 19, 47));
      expect(s.isApproximate, isTrue);
      expect(s.saving, const Duration(seconds: 580));
    });

    test('absent and null fields are tolerated', () {
      final c = _courier([
        _order('A', {'route_position': null, 'eta': null, 'late_by_s': null}),
      ], routeSummary: null);
      final o = c.orders.single;
      expect(o.routePosition, isNull);
      expect(o.hasEta, isFalse);
      expect(o.lateBySeconds, 0);
      expect(c.routeSummary, isNull);
      expect(CourierRouteSummary.tryParse('junk'), isNull);
      expect(CourierRouteSummary.tryParse(<String, dynamic>{}), isNull);
    });

    test('ordersInRouteOrder sorts by position, null last, stable', () {
      final c = _courier([
        _order('X', {}),
        _order('C', {'route_position': 3}),
        _order('Y', {}),
        _order('A', {'route_position': 1}),
      ]);
      expect(c.ordersInRouteOrder.map((o) => o.invoice), ['A', 'C', 'X', 'Y']);
      final plain = _courier([_order('Q', {}), _order('P', {})]);
      expect(plain.ordersInRouteOrder.map((o) => o.invoice), ['Q', 'P']);
    });
  });

  group('labels', () {
    test('eta and late text', () {
      final en = CourierTrackingLabels.forLanguage('en');
      expect(en.eta(DateTime(2026, 12, 12, 19, 18), 13), contains('13 min'));
      expect(en.eta(null, 7), 'ETA 7 min');
      expect(en.lateBy(600), 'Late 10 min');
      expect(en.lateBy(20), 'Late 1 min');
    });
  });

  group('panel', () {
    testWidgets('shows ETA chip, route badge order and summary', (t) async {
      await _pumpPanel(
        t,
        _courier(
          [
            _order('B', {
              'route_position': 2,
              'eta': '2026-12-12T19:30:00',
              'eta_minutes': 25,
            }),
            _order('A', {
              'route_position': 1,
              'eta': '2026-12-12T19:18:00',
              'eta_minutes': 13,
            }),
          ],
          routeSummary: {
            'total_duration_s': 2520,
            'finish_at': '2026-12-12T19:47:00',
            'engine': 'haversine',
          },
        ),
      );
      expect(find.byKey(const ValueKey('order-eta-A')), findsOneWidget);
      expect(find.textContaining('13 min'), findsOneWidget);
      expect(find.textContaining('Late'), findsNothing);
      expect(find.textContaining('Out 58m'), findsNWidgets(2));
      final summary = t.widget<Text>(
        find.byKey(const ValueKey('courier-route-summary')),
      );
      expect(summary.data, contains('42m'));
      expect(summary.data, contains('(approx.)'));
      // Row A (position 1) is listed above row B.
      expect(
        t.getTopLeft(find.text('Cust A')).dy,
        lessThan(t.getTopLeft(find.text('Cust B')).dy),
      );
    });

    testWidgets('late order gets the late style', (t) async {
      await _pumpPanel(
        t,
        _courier([
          _order('A', {
            'route_position': 1,
            'eta': '2026-12-12T19:18:00',
            'eta_minutes': 13,
            'late_by_s': 600,
          }),
        ]),
      );
      expect(find.textContaining('Late 10 min'), findsOneWidget);
    });

    testWidgets('no chip or summary when fields are null', (t) async {
      await _pumpPanel(t, _courier([_order('A', {})]));
      expect(find.byKey(const ValueKey('order-eta-A')), findsNothing);
      expect(find.byKey(const ValueKey('courier-route-summary')), findsNothing);
      expect(find.text('On the way'), findsOneWidget);
    });

    testWidgets('Arabic renders late chip without overflow', (t) async {
      await _pumpPanel(
        t,
        _courier(
          [
            _order('A', {
              'route_position': 1,
              'eta': '2026-12-12T19:18:00',
              'eta_minutes': 13,
              'late_by_s': 600,
            }),
          ],
          routeSummary: {
            'total_duration_s': 2520,
            'finish_at': '2026-12-12T19:47:00',
            'engine': 'haversine',
          },
        ),
        lang: 'ar',
      );
      expect(find.textContaining('متأخر 10 د'), findsOneWidget);
      expect(t.takeException(), isNull);
    });
  });
}
