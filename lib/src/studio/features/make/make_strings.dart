import 'package:flutter/widgets.dart';

/// Texts of the Make tab. English and Arabic side by side; the Arabic is
/// short Egyptian wording. Product words people say in English stay English.
class MakeStrings {
  const MakeStrings._(this.ar);
  final bool ar;

  static const en = MakeStrings._(false);
  static const arabic = MakeStrings._(true);

  static MakeStrings of(BuildContext context) =>
      Localizations.localeOf(context).languageCode == 'ar' ? arabic : en;

  String tr(String en, String ar) => this.ar ? ar : en;

  // Sub-views.
  String get board => tr('Board', 'اللوحة');
  String get list => tr('List', 'القايمة');
  String get shoots => tr('Shoots', 'التصوير');
  String get myIdeas => tr('My ideas', 'أفكاري');

  // Use filter.
  String get useAll => tr('All', 'الكل');
  String get useAds => tr('Ads only', 'إعلانات بس');
  String get useFeed => tr('Feed only', 'Feed بس');
  String get useLabel => tr('Use', 'الاستخدام');

  // Search and empty states.
  String get searchHint =>
      tr('Search by name or PC id', 'دوّر بالاسم أو الكود');
  String get searchClear => tr('Clear search', 'امسح البحث');
  String get nothingHere => tr('Nothing here', 'مفيش حاجة هنا');
  String get emptyPurpose => tr(
    'Pieces are made here: Idea, Script, To shoot, To edit.',
    'القطع بتتعمل هنا: فكرة، سكريبت، للتصوير، للمونتاج.',
  );
  String get emptyFirstStep => tr('Add an idea to start.', 'ضيف فكرة وابدأ.');
  String get allStages => tr('All', 'الكل');
  String get panelEmpty =>
      tr('Pick a piece to see it here.', 'اختار قطعة تشوفها هنا.');
  String get showMore => tr('Show more', 'اعرض أكتر');
}
