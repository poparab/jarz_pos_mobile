import 'package:flutter/material.dart';

/// Labels of the new frame (rail, bottom bar, "waiting for you").
///
/// Arabic wording passed the Arabic naturalness gate (11 Dec 2026). In
/// Arabic a tab shows the Arabic label with the English word small under it.
abstract class FrameStrings {
  const FrameStrings();

  static FrameStrings of(BuildContext context) =>
      Localizations.localeOf(context).languageCode == 'ar'
      ? const FrameStringsAr()
      : const FrameStringsEn();

  bool get isArabic;

  String get today;
  String get review;
  String get plan;
  String get make;
  String get library;
  String get more;
  String get raw;

  /// The label of the Review badge: what waits for this person.
  String get waitingForYou;

  /// The English word shown small under an Arabic label; null in English.
  String? get todayEn => null;
  String? get reviewEn => null;
  String? get planEn => null;
  String? get makeEn => null;
  String? get libraryEn => null;
  String? get moreEn => null;

  List<String> get labels => [today, review, plan, make, library, more];
  List<String?> get smallEn => [
    todayEn,
    reviewEn,
    planEn,
    makeEn,
    libraryEn,
    moreEn,
  ];
}

class FrameStringsEn extends FrameStrings {
  const FrameStringsEn();
  @override
  bool get isArabic => false;
  @override
  String get today => 'Today';
  @override
  String get review => 'Review';
  @override
  String get plan => 'Plan';
  @override
  String get make => 'Make';
  @override
  String get library => 'Library';
  @override
  String get more => 'More';
  @override
  String get raw => 'Raw';
  @override
  String get waitingForYou => 'Waiting for you';
}

class FrameStringsAr extends FrameStrings {
  const FrameStringsAr();
  @override
  bool get isArabic => true;
  @override
  String get today => 'النهارده';
  @override
  String get review => 'المراجعة';
  @override
  String get plan => 'الخطة';
  @override
  String get make => 'الشغل';
  @override
  String get library => 'المكتبة';
  @override
  String get more => 'المزيد';
  @override
  String get raw => 'الخام';
  @override
  String get waitingForYou => 'مستني قرارك';

  @override
  String? get todayEn => 'Today';
  @override
  String? get reviewEn => 'Review';
  @override
  String? get planEn => 'Plan';
  @override
  String? get makeEn => 'Make';
  @override
  String? get libraryEn => 'Library';
  @override
  String? get moreEn => 'More';
}
