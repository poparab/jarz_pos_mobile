import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../data/models/courier_tracking_models.dart';

/// Arabic + English strings for the courier-tracking screens.
///
/// Kept in Dart on purpose instead of the `.arb` files: an `.arb` edit
/// regenerates the localisation classes, which forces a full APK release to
/// every staff phone, while this file ships as a Shorebird patch.
class CourierTrackingLabels {
  const CourierTrackingLabels._(this.isArabic, this.localeName);

  /// Chooses the language from the surrounding [Localizations].
  factory CourierTrackingLabels.of(BuildContext context) {
    final locale = Localizations.maybeLocaleOf(context);
    final code = locale?.languageCode ?? 'en';
    return CourierTrackingLabels._(code == 'ar', locale?.toString() ?? 'en');
  }

  /// For tests and non-widget callers.
  factory CourierTrackingLabels.forLanguage(String languageCode) =>
      CourierTrackingLabels._(languageCode == 'ar', languageCode);

  final bool isArabic;
  final String localeName;

  String _t(String en, String ar) => isArabic ? ar : en;

  // ── formatting ────────────────────────────────────────────────────────────

  /// "1h 20m" / "1 س 20 د"; minutes only under an hour.
  String duration(Duration value) {
    final total = value.isNegative ? 0 : value.inMinutes;
    final h = total ~/ 60, m = total % 60;
    if (h == 0) return _t('${m}m', '$m د');
    if (m == 0) return _t('${h}h', '$h س');
    return _t('${h}h ${m}m', '$h س $m د');
  }

  String km(double meters) {
    final km = meters / 1000;
    final text = km >= 100 ? km.toStringAsFixed(0) : km.toStringAsFixed(1);
    return _t('$text km', '$text كم');
  }

  /// Formats with the screen's locale, then swaps the invisible spacing and
  /// direction marks some locales put around "AM/PM" (U+202F, U+200F, ...)
  /// for a plain space: not every bundled font has those glyphs, and a
  /// missing one renders as a box after the time.
  String _format(String pattern, DateTime value) {
    String raw;
    try {
      raw = DateFormat(pattern, localeName).format(value);
    } catch (_) {
      raw = DateFormat(pattern).format(value);
    }
    return cleanDateText(raw);
  }

  String clock(DateTime time) => _format('h:mm a', time);

  String clockWithSeconds(DateTime time) => _format('h:mm:ss a', time);

  String day(DateTime date) => _format('EEE d MMM yyyy', date);

  /// Without the year, for tight headers.
  String dayShort(DateTime date) => _format('EEE d MMM', date);

  /// Date and time for a detail row: "3 Dec 2026, 10:05 AM" /
  /// "3 ديسمبر 2026، 10:05 ص". Day-first in both, so the Arabic line has no
  /// Latin comma stranded between right-to-left words.
  String dateTime(DateTime value) => isArabic
      ? _format("d MMMM y، h:mm a", value)
      : _format('d MMM y, h:mm a', value);

  // ── live status ───────────────────────────────────────────────────────────

  /// Status chip text, with how long it has lasted when known.
  String status(CourierLiveStatus status, {Duration? since}) {
    final suffix = since == null ? '' : ' ${duration(since)}';
    return switch (status) {
      CourierLiveStatus.moving => _t('Moving', 'يتحرك'),
      CourierLiveStatus.stopped => _t('Stopped$suffix', 'متوقف$suffix'),
      CourierLiveStatus.atBranch => _t('At branch', 'في الفرع'),
      CourierLiveStatus.atCustomer => _t('At customer', 'عند العميل'),
      CourierLiveStatus.offline => _t('Offline$suffix', 'غير متصل$suffix'),
    };
  }

  String get couriers => _t('Couriers', 'المندوبون');
  String couriersCount(int n) => _t('$n couriers', '$n مندوب');
  String delivered(int n) => _t('$n delivered', '$n تم تسليمه');
  String failed(int n) => _t('$n failed', '$n فشل');
  String ordersInHandCount(int n) =>
      _t(n == 1 ? '1 order in hand' : '$n orders in hand', '$n طلب معه');
  String get ordersInHand => _t('Orders in hand', 'الطلبات معه');
  String get noOrdersInHand => _t('No orders in hand', 'لا توجد طلبات معه');
  String get noCouriers =>
      _t('No couriers on duty', 'لا يوجد مندوبون في الخدمة');
  String get todayRoute => _t("Today's route", 'مسار اليوم');
  String get routeLoading =>
      _t("Loading today's route…", 'جارٍ تحميل مسار اليوم…');
  String get routeFailed =>
      _t("Couldn't load today's route", 'تعذر تحميل مسار اليوم');
  String get routeEmpty =>
      _t('No route recorded yet today', 'لم يُسجَّل مسار اليوم بعد');
  String get routeUnavailable =>
      _t('Route needs a newer server', 'المسار يحتاج تحديث الخادم');
  String outFor(Duration d) =>
      _t('Out ${duration(d)}', 'خرج منذ ${duration(d)}');
  String arrivedAt(DateTime t) => _t('Arrived ${clock(t)}', 'وصل ${clock(t)}');
  // Route optimisation + arrival times (courier-route-eta).
  /// "ETA 7:18 PM · 13 min"; the minutes part is dropped when unknown.
  String eta(DateTime? at, int? minutes) {
    final parts = <String>[
      if (at != null) clock(at),
      if (minutes != null) _t('$minutes min', '$minutes د'),
    ];
    return _t('ETA ${parts.join(' · ')}', 'الوصول ${parts.join(' · ')}');
  }

  /// "Late 10 min"; sub-minute lateness still reads as 1 min.
  String lateBy(int seconds) {
    final m = (seconds / 60).ceil().clamp(1, 100000);
    return _t('Late $m min', 'متأخر $m د');
  }

  /// "Route 42m · done ≈ 7:47 PM (approx.)".
  String routeSummary(
    Duration? total,
    DateTime? finish, {
    bool approximate = false,
  }) {
    final parts = <String>[
      if (total != null) duration(total),
      if (finish != null) _t('done ${clock(finish)}', 'ينتهي ${clock(finish)}'),
    ];
    final line = '${_t('Route', 'المسار')} ${parts.join(' · ')}';
    return approximate ? '$line ${_t('(approx.)', '(تقريبي)')}' : line;
  }

  String get onTheWay => _t('On the way', 'في الطريق');
  String get noAddress => _t('No address', 'بدون عنوان');
  String get replayDay => _t('Replay day', 'إعادة عرض اليوم');
  String get showOnMap => _t('Show on map', 'عرض على الخريطة');
  String get backToList => _t('All couriers', 'كل المندوبين');
  String get unpinned => _t('No pin', 'بدون موقع');

  // ── replay ────────────────────────────────────────────────────────────────

  String get replayTitle => _t('Courier day replay', 'إعادة عرض يوم المندوب');
  String get chooseCourier => _t('Choose courier', 'اختر المندوب');
  String get chooseCourierPrompt => _t(
    'Choose a courier to replay their day.',
    'اختر مندوبًا لإعادة عرض يومه.',
  );
  String get noCouriersForDay =>
      _t('No courier worked on this day', 'لم يعمل أي مندوب في هذا اليوم');
  String get pickDate => _t('Pick date', 'اختر التاريخ');
  String get previousDay => _t('Previous day', 'اليوم السابق');
  String get nextDay => _t('Next day', 'اليوم التالي');
  String get distance => _t('Distance', 'المسافة');
  String get moving => _t('Moving', 'حركة');
  String get stopped => _t('Stopped', 'توقف');
  String get deliveredLabel => _t('Delivered', 'تم التسليم');
  String get failedLabel => _t('Failed', 'فشل');
  String get outLabel => _t('Out', 'بالخارج');
  String get firstPing => _t('First ping', 'أول إشارة');
  String get lastPing => _t('Last ping', 'آخر إشارة');
  String get pingSpan => _t('First – last ping', 'أول – آخر إشارة');
  String get play => _t('Play', 'تشغيل');
  String get pause => _t('Pause', 'إيقاف مؤقت');
  String get speed => _t('Playback speed', 'سرعة العرض');
  String get timeline => _t('Day timeline', 'أحداث اليوم');
  String get noTrackingTitle =>
      _t('No tracking for this day', 'لا يوجد تتبع لهذا اليوم');
  String get noTrackingBody => _t(
    'The courier sent no location on this day.',
    'لم يرسل المندوب أي موقع في هذا اليوم.',
  );
  String get loadDayFailed => _t("Couldn't load the day", 'تعذر تحميل اليوم');
  String get stillThere => _t('still there', 'ما زال هناك');

  String stopKind(RouteStopKind kind) => switch (kind) {
    RouteStopKind.branch => _t('at the branch', 'في الفرع'),
    RouteStopKind.customer => _t('at a customer', 'عند عميل'),
    RouteStopKind.other => _t('elsewhere', 'في مكان آخر'),
  };

  String stopKindShort(RouteStopKind kind) => switch (kind) {
    RouteStopKind.branch => _t('Branch', 'فرع'),
    RouteStopKind.customer => _t('Customer', 'عميل'),
    RouteStopKind.other => _t('Other stop', 'توقف آخر'),
  };

  String stopTitle(RouteStop stop) {
    final minutes = stop.durationMinutes;
    final length = minutes == null
        ? ''
        : ' ${duration(Duration(seconds: (minutes * 60).round()))}';
    return _t(
      'Stopped$length ${stopKind(stop.kind)}',
      'توقف$length ${stopKind(stop.kind)}',
    );
  }

  String stage(OrderStage stage) => switch (stage) {
    OrderStage.out => _t('Out for delivery', 'خرج للتوصيل'),
    OrderStage.arrived => _t('Arrived', 'وصل'),
    OrderStage.delivered => _t('Delivered', 'تم التسليم'),
    OrderStage.failed => _t('Failed', 'فشل التسليم'),
  };

  /// A raw event type from the server, made readable ("arrived_branch" →
  /// "Arrived branch"). Arabic gets the same cleaned text: the type is a
  /// server code, not prose.
  String eventType(String raw) {
    final text = raw.replaceAll(RegExp(r'[_\-]+'), ' ').trim();
    if (text.isEmpty) return _t('Stop event', 'حدث توقف');
    return text[0].toUpperCase() + text.substring(1);
  }

  // ── report ────────────────────────────────────────────────────────────────

  String get reportMenu => _t('Couriers today', 'المندوبون اليوم');
  String get reportTitle => _t('Courier day report', 'تقرير يوم المندوبين');
  String get sortedByDelivered =>
      _t('Most delivered first', 'الأكثر تسليمًا أولًا');
  String get alerts => _t('Alerts', 'تنبيهات');
  String get noAlerts => _t('No alerts', 'لا تنبيهات');
  String movingVsStopped(Duration moving, Duration stopped) => _t(
    'Moving ${duration(moving)} · Stopped ${duration(stopped)}',
    'حركة ${duration(moving)} · توقف ${duration(stopped)}',
  );
  String pingRange(DateTime? first, DateTime? last) {
    final a = first == null ? '—' : clock(first);
    final b = last == null ? '—' : clock(last);
    return '$a – $b';
  }
}

/// Plain spaces instead of the narrow / no-break spaces and bidi marks intl
/// can emit, so every glyph exists in the app's fonts.
String cleanDateText(String text) => text
    .replaceAll(RegExp('[\u202F\u00A0\u2009]'), ' ')
    .replaceAll(RegExp('[\u200E\u200F\u061C]'), '');
