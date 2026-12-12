import 'package:flutter_test/flutter_test.dart';
import 'package:jarz_pos/src/studio/features/calendar/state/cairo_time.dart';

void main() {
  test('summer date: Cairo is UTC+3, so 22:30 UTC on 15 Jul is 01:30 on 16 Jul',
      () {
    final cairo = CairoTime.fromUtc(DateTime.utc(2026, 7, 15, 22, 30));
    expect(cairo, DateTime(2026, 7, 16, 1, 30));
    expect(CairoTime.date(cairo), '2026-07-16');
  });

  test('winter date: Cairo is UTC+2, so 22:30 UTC on 15 Jan is 00:30 on 16 Jan',
      () {
    final cairo = CairoTime.fromUtc(DateTime.utc(2026, 1, 15, 22, 30));
    expect(cairo, DateTime(2026, 1, 16, 0, 30));
    expect(CairoTime.date(cairo), '2026-01-16');
  });
}
