import 'package:flutter/widgets.dart';

import '../../data/models/studio_enums.dart';

/// Texts of the paid cycle (contract 1.15): Ali's call on a ready creative,
/// the results on the creative, a variation from a winner, a remake from a
/// reference, What's winning and the link-health line. English and Arabic side
/// by side; product words people say in English stay English.
class PaidCycleStrings {
  const PaidCycleStrings._(this.ar);
  final bool ar;

  static const en = PaidCycleStrings._(false);
  static const arabic = PaidCycleStrings._(true);

  static PaidCycleStrings of(BuildContext context) =>
      Localizations.localeOf(context).languageCode == 'ar' ? arabic : en;

  String tr(String en, String ar) => this.ar ? ar : en;

  // ------------------------------------------------------- Ali's call
  String get take => tr('Take into ads', 'خدها في الإعلانات');
  String get refuse => tr('Refuse', 'ارفض');
  String get askEdit => tr('Ask for an edit', 'اطلب تعديل');
  String get cancel => tr('Cancel', 'إلغاء');

  String get refuseTitle => tr('Refuse for ads', 'رفض للإعلانات');
  String get refuseExplain => tr(
    'It leaves For ads and shows under Refused for ads. Say why, so the maker knows.',
    'هتخرج من «للإعلانات» وتظهر في «مرفوضة للإعلانات». قول ليه عشان اللي عملها يعرف.',
  );
  String get refuseLabel => tr('Reason', 'السبب');
  String get refuseConfirm => tr('Refuse', 'ارفض');

  String get editTitle => tr('Ask for an edit', 'اطلب تعديل');
  String get editExplain => tr(
    'It goes back to To edit with your note, and returns to Ready when a new version is approved.',
    'هترجع لـ «يتعدّل» بملاحظتك، وترجع جاهزة لما نسخة جديدة تتوافق عليها.',
  );
  String get editLabel => tr('What to change', 'إيه اللي يتغيّر');
  String get editConfirm => tr('Ask for the edit', 'اطلب التعديل');

  String get reasonShort =>
      tr('Write at least 5 characters.', 'اكتب 5 حروف على الأقل.');

  String get takenDone => tr('Taken into ads.', 'اتاخدت في الإعلانات.');
  String get refusedDone =>
      tr('Refused. It left For ads.', 'اترفضت. خرجت من «للإعلانات».');
  String get editAskedDone => tr(
    'Edit asked. It is back in To edit.',
    'اتطلب التعديل. رجعت لـ «يتعدّل».',
  );

  /// The decision line on a card and in the panel.
  String decisionLine(AdDecision kind, String? reason, String? who) {
    final by = who == null || who.isEmpty ? '' : ' · $who';
    final why = reason == null || reason.isEmpty ? '' : ': $reason';
    return switch (kind) {
      AdDecision.taken =>
        who == null || who.isEmpty
            ? tr('Taken into ads', 'اتاخدت في الإعلانات')
            : tr('Taken by $who', 'اتاخدت بواسطة $who'),
      AdDecision.refused =>
        tr('Refused for ads', 'مرفوضة للإعلانات') + by + why,
      AdDecision.editAsked => tr('Edit asked', 'اتطلب تعديل') + by + why,
      AdDecision.unknown => '',
    };
  }

  String get refusedFilter => tr('Refused for ads', 'مرفوضة للإعلانات');
  String get refusedEmpty =>
      tr('Nothing refused for ads.', 'مفيش حاجة مرفوضة للإعلانات.');
  String get waitingForMaker => tr('Waiting for: maker', 'مستني: اللي عمله');
  String get aliAskedEdit =>
      tr('The marketing lead asked for an edit', 'مسؤول التسويق طلب تعديل');

  // ------------------------------------------------------- results strip
  String purchases(int n) =>
      ar ? '$n أوردر' : (n == 1 ? '1 purchase' : '$n purchases');
  String costPer(String egp) =>
      tr('$egp EGP per purchase', '$egp جنيه للأوردر');
  String get noPurchases => tr('No purchases yet', 'لسه مفيش أوردرات');
  String lastRan(String day) => tr('Last ran $day', 'آخر تشغيل $day');
  String ranIn(int n) => ar
      ? (n == 1 ? 'اشتغلت في إعلان واحد' : 'اشتغلت في $n إعلان')
      : (n == 1 ? 'Ran in 1 ad' : 'Ran in $n ads');
  String spent(String egp) => tr('Spent $egp EGP', 'صرفنا $egp جنيه');
  String get inAdsNow => tr('In ads now', 'في الإعلانات دلوقتي');

  String verdict(PaidVerdict v) => switch (v) {
    PaidVerdict.winner => tr('Winner', 'رابحة'),
    PaidVerdict.oneMore => tr('One more round', 'جولة كمان'),
    PaidVerdict.off => tr('Off', 'موقوفة'),
    PaidVerdict.tooEarly => tr('Too early', 'لسه بدري'),
    PaidVerdict.unknown => '',
  };

  // ------------------------------------------------------- origin / variations
  String get makeVariation => tr('Make a variation', 'اعمل نسخة مختلفة');
  String get variationTitle => tr('Make a variation', 'نسخة مختلفة');
  String get variationExplain => tr(
    'A new Idea with this piece\'s format, flavour and angle. Say what changes.',
    'فكرة جديدة بنفس الـ format والـ flavor والـ angle. قول إيه اللي يتغيّر.',
  );
  String get variationLabel => tr(
    'What changes (hook, flavour or format)',
    'إيه اللي يتغيّر (الـ hook أو الـ flavor أو الـ format)',
  );
  String get variationConfirm => tr('Make the idea', 'اعمل الفكرة');
  String get briefShort =>
      tr('Write at least 5 characters.', 'اكتب 5 حروف على الأقل.');
  String get variationDone => tr(
    'New Idea made. Opening it in Make.',
    'الفكرة الجديدة اتعملت. بنفتحها في Make.',
  );

  String get remake => tr('Remake', 'اعمله من جديد');
  String get remakeTitle =>
      tr('Remake this reference', 'اعمل الـ reference ده من جديد');
  String get remakeExplain => tr(
    'A new Idea from the competitor original. What made it win is carried into the remake.',
    'فكرة جديدة من أصل المنافس. السبب اللي خلّاه ينجح بيتنقل للنسخة.',
  );
  String get whyItWonLabel => tr('Why it won', 'ليه نجح');
  String get remakeBriefLabel => tr('Brief (optional)', 'الـ brief (اختياري)');
  String get whyShort =>
      tr('Write at least 15 characters.', 'اكتب 15 حرف على الأقل.');
  String get remakeConfirm => tr('Make the idea', 'اعمل الفكرة');
  String get remakeDone => tr(
    'New Idea made. Opening it in Make.',
    'الفكرة الجديدة اتعملت. بنفتحها في Make.',
  );
  String whyItWon(String why) =>
      tr('Why the original won: $why', 'ليه الأصل نجح: $why');
  String get variationsTitle => tr('Variations', 'النسخ المختلفة');
  String variationOf(String id) => tr('Variation of $id', 'نسخة مختلفة من $id');
  String get remadeFromReference =>
      tr('Remade from a reference', 'معمولة من reference');

  String origin(PieceOrigin o) => switch (o) {
    PieceOrigin.newValue => tr('New idea', 'فكرة جديدة'),
    PieceOrigin.variation => tr('Variation', 'نسخة مختلفة'),
    PieceOrigin.remake => tr('Remake', 'معمولة من جديد'),
    PieceOrigin.unknown => '',
  };

  // ------------------------------------------------------- What's winning
  String get viewWinning => tr('What is winning', 'إيه اللي بيكسب');
  String get winningIntro => tr(
    'Creatives grouped by what they share, best cost per purchase first.',
    'القطع متجمّعة بحسب المشترك بينها، الأرخص في الأوردر الأول.',
  );
  String by(WinningBy b) => switch (b) {
    WinningBy.angle => tr('Angle', 'الـ angle'),
    WinningBy.hook => tr('Hook', 'الـ hook'),
    WinningBy.format => tr('Format', 'الـ format'),
    WinningBy.flavour => tr('Flavour', 'الـ flavor'),
    WinningBy.persona => tr('Persona', 'الـ persona'),
    WinningBy.origin => tr('Origin', 'الأصل'),
    WinningBy.unknown => '',
  };
  String get groupBy => tr('Group by', 'جمّع بـ');
  String get daysLabel => tr('Days', 'الأيام');
  String days(int n) => ar ? '$n يوم' : '$n days';
  String get winningEmpty =>
      tr('Nothing ran in these days.', 'مفيش حاجة اشتغلت في الأيام دي.');
  String piecesCount(int n) =>
      ar ? '$n قطعة' : (n == 1 ? '1 piece' : '$n pieces');
  String winners(int n) =>
      ar ? '$n رابحة' : (n == 1 ? '1 winner' : '$n winners');
  String get noCost => tr('No cost yet', 'مفيش تكلفة لسه');
  String get topPieces => tr('Top pieces', 'أحسن القطع');
  String get notSetHint => tr(
    'Label angle and hook to see this grouping.',
    'حط الـ angle والـ hook على القطع عشان تشوف التجميع ده.',
  );
  String get retry => tr('Try again', 'جرّب تاني');
  String get winningLoadFailed =>
      tr('Could not load What is winning.', 'مقدرناش نحمّل «إيه اللي بيكسب».');

  // ------------------------------------------------------- link health
  String linkHealth(int linked, int total) => ar
      ? '$linked من $total إعلان مربوط بقطعة'
      : '$linked of $total ads linked to a creative';
  String get unlinkedTitle => tr('Not linked yet', 'لسه مش مربوطة');
  String get unlinkedHint => tr(
    'Put the piece id (PC-00380) in the ad name to link it.',
    'حط كود القطعة (PC-00380) في اسم الإعلان عشان يتربط.',
  );
}
