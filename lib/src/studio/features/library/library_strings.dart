import 'package:flutter/widgets.dart';

import 'library_query.dart';

/// Texts of the Library tab. English and Arabic side by side; the Arabic is
/// short Egyptian wording. Product words people say in English stay English.
class LibraryStrings {
  const LibraryStrings._(this.ar);
  final bool ar;

  static const en = LibraryStrings._(false);
  static const arabic = LibraryStrings._(true);

  static LibraryStrings of(BuildContext context) =>
      Localizations.localeOf(context).languageCode == 'ar' ? arabic : en;

  String tr(String en, String ar) => this.ar ? ar : en;

  String get title => tr('Library', 'المكتبة');

  // The two views.
  String get viewAll => tr('All pieces', 'كل القطع');
  String get viewAds => tr('For ads', 'للإعلانات');

  String flag(LibraryFlag f) => switch (f) {
    LibraryFlag.all => tr('All', 'الكل'),
    LibraryFlag.posted => tr('Posted', 'اتنشر'),
    LibraryFlag.scheduled => tr('Scheduled', 'متجدول'),
    LibraryFlag.inAds => tr('In ads', 'في الإعلانات دلوقتي'),
    LibraryFlag.ranBefore => tr('Ran before', 'اتعمل إعلان قبل كده'),
    LibraryFlag.ready => tr('Ready', 'جاهز'),
    LibraryFlag.notUsed => tr('Not used', 'متستخدمش'),
    LibraryFlag.refused => tr('Refused for ads', 'مرفوضة للإعلانات'),
  };

  // Badges on a card.
  String postedOn(String? day) =>
      day == null ? tr('Posted', 'اتنشر') : tr('Posted $day', 'اتنشر $day');
  String get scheduledBadge => tr('Scheduled', 'متجدول');
  String get inAdsNow => tr('In ads now', 'في الإعلانات دلوقتي');
  String get ranBeforeBadge => tr('Ran before', 'اتعمل إعلان قبل كده');
  String readySince(String? day) => day == null
      ? tr('Ready', 'جاهز')
      : tr('Ready since $day', 'جاهز من $day');
  String notUsedDays(int? days) => days == null
      ? tr('Not used', 'متستخدمش')
      : tr('Not used for $days days', 'متستخدمش بقاله $days يوم');
  String sell(String score) => tr('Sell $score', 'تقييم البيع $score');

  // Filters.
  String get useLabel => tr('Use', 'الاستخدام');
  String get formatLabel => tr('Format', 'النوع');
  String get flavourLabel => tr('Flavour', 'الـ flavor');
  String get langLabel => tr('Language', 'اللغة');
  String get anyOption => tr('Any', 'أي حاجة');
  String lang(LibraryLang l) => switch (l) {
    LibraryLang.any => anyOption,
    LibraryLang.ar => 'AR',
    LibraryLang.en => 'EN',
    LibraryLang.both => 'AR + EN',
  };
  String get stories => tr('Stories', 'Stories');
  String get searchHint =>
      tr('Search by name or PC id', 'دوّر بالاسم أو الكود');
  String get searchClear => tr('Clear search', 'امسح البحث');
  String get clearFilters => tr('Clear filters', 'شيل الفلاتر');

  // Copy link.
  String get copyLink => tr('Copy link', 'انسخ اللينك');
  String get linkCopied => tr(
    'Link copied. It opens this same list.',
    'اللينك اتنسخ. بيفتح نفس القايمة.',
  );

  String get adsFiltered => tr(
    'Filtered: only the pieces that match are shown.',
    'متفلتر: بنعرض بس القطع اللي مطابقة.',
  );
  String nOfTotal(int n, int total) => tr('$n of $total', '$n من $total');

  // Groups of "For ads".
  String adsGroup(AdsGroupKey k) => switch (k) {
    AdsGroupKey.readyNeverUsed => tr('Ready, never used', 'جاهز ولسه متستخدمش'),
    AdsGroupKey.postedNeverRan => tr(
      'On the feed, never ran as an ad',
      'على الـ feed ومعملش إعلان',
    ),
    AdsGroupKey.ranBefore => tr(
      'Ran before, can run again',
      'اتعمل إعلان قبل كده، ينفع يتعاد',
    ),
    AdsGroupKey.inAdsNow => tr('In ads now', 'في الإعلانات دلوقتي'),
    AdsGroupKey.needsFix => tr('Needs a fix', 'محتاج تعديل'),
  };
  String get adsIntro => tr(
    'Every finished creative that can go to ads.',
    'كل الـ creatives الجاهزة اللي ينفع تروح إعلانات.',
  );

  // Empty states.
  String get emptyAll => tr('Nothing here yet.', 'مفيش حاجة هنا لسه.');
  String get emptyNotUsed =>
      tr('Every approved piece has been used.', 'كل القطع المعتمدة اتستخدمت.');
  String get emptyReady =>
      tr('Nothing is waiting to go out.', 'مفيش حاجة مستنية تنزل.');
  String get emptyAds =>
      tr('Nothing is ready for ads yet.', 'مفيش حاجة جاهزة للإعلانات لسه.');
  String get emptyFiltered =>
      tr('No piece matches these filters.', 'مفيش قطعة بتطابق الفلاتر دي.');
  String emptyFor(LibraryFlag f, {required bool ads, required bool filtered}) {
    if (ads) return filtered ? emptyFiltered : emptyAds;
    if (filtered && f == LibraryFlag.all) return emptyFiltered;
    return switch (f) {
      LibraryFlag.notUsed => emptyNotUsed,
      LibraryFlag.ready => emptyReady,
      _ => filtered ? emptyFiltered : emptyAll,
    };
  }

  String get panelEmpty =>
      tr('Pick a piece to see it here.', 'اختار قطعة تشوفها هنا.');
  String get showMore => tr('Show more', 'اعرض أكتر');
  String get langPending => tr('Checking languages…', 'بنشوف اللغات…');
}
