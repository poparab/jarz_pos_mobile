import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'review_ws_test_utils.dart';

Future<void> _keyA(WidgetTester t) async {
  await t.sendKeyEvent(LogicalKeyboardKey.keyA);
  await t.pumpAndSettle(const Duration(milliseconds: 50));
}

Rect _card(WidgetTester t) => t.getRect(
  find
      .descendant(of: find.byType(SnackBar), matching: find.byType(Material))
      .first,
);

void main() {
  const decisionKeys = ['rv-approve', 'rv-fix', 'rv-reject', 'rv-skip'];

  for (final w in [1920.0, 1536.0]) {
    testWidgets('$w wide: the undo toast leaves the decision buttons free', (
      t,
    ) async {
      final api = ReviewTestApi();
      await pumpReview(t, api: api, width: w, height: 1000);
      await _keyA(t);
      final bar = find.byType(SnackBar);
      expect(bar, findsOneWidget);
      final toast = _card(t);
      expect(toast.width, lessThanOrEqualTo(420));
      expect(toast.left, lessThan(w / 2));
      for (final k in decisionKeys) {
        final f = find.byKey(ValueKey(k));
        expect(f, findsOneWidget, reason: k);
        expect(f.hitTestable(), findsOneWidget, reason: '$k hit-testable');
        expect(
          toast.overlaps(t.getRect(f)),
          isFalse,
          reason: '$k overlaps the toast',
        );
      }
      // A second approve replaces the toast; the keys still work with it up.
      await _keyA(t);
      expect(find.byType(SnackBar), findsOneWidget);
      expect(api.of('versions.approve'), hasLength(2));
      // Undo still works.
      await t.tap(find.text('Undo'));
      await t.pumpAndSettle();
      expect(api.of('versions.clear_review'), hasLength(1));
    });
  }

  testWidgets('390 phone: the toast floats above the sticky bar', (t) async {
    final api = ReviewTestApi();
    await pumpReview(t, api: api, width: 390, height: 844);
    await t.tap(find.byKey(const ValueKey('rq-PC-00163-v2')));
    await t.pumpAndSettle();
    final barH = t.getSize(find.byKey(const ValueKey('rv-approve'))).height;
    expect(barH, greaterThan(0));
    await t.tap(find.byKey(const ValueKey('rv-approve')));
    await t.pumpAndSettle(const Duration(milliseconds: 50));
    final bar = find.byType(SnackBar);
    expect(bar, findsOneWidget);
    final toast = _card(t);
    for (final k in ['rv-approve', 'rv-fix']) {
      final f = find.byKey(ValueKey(k));
      expect(f, findsOneWidget, reason: k);
      expect(f.hitTestable(), findsOneWidget, reason: '$k hit-testable');
      expect(toast.overlaps(t.getRect(f)), isFalse, reason: '$k overlaps');
    }
    await t.tap(find.text('Undo'));
    await t.pumpAndSettle();
    expect(api.of('versions.clear_review'), hasLength(1));
  });
}
