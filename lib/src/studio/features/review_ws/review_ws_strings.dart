import 'package:flutter/widgets.dart';

import '../../data/models/studio_enums.dart';

/// Texts of the Review workspace (restructure C, spec 3.2), English and Arabic
/// in the same `tr(en, ar)` pattern as `StudioLabels`. Arabic is short Egyptian;
/// the tab name and the "waiting for" line are the gate-passed wordings of spec
/// section 11.
class ReviewWsStrings {
  const ReviewWsStrings._(this.ar);

  static const en = ReviewWsStrings._(false);
  static const arabic = ReviewWsStrings._(true);

  static ReviewWsStrings of(BuildContext context) =>
      Localizations.localeOf(context).languageCode == 'ar' ? arabic : en;

  final bool ar;

  String tr(String e, String a) => ar ? a : e;

  // ---- Queue chips and the top bar -------------------------------------
  String get title => tr('Review', 'المراجعة');
  String get qApprove => tr('To approve', 'للموافقة');
  String get qDecisions => tr('Decisions', 'قرارات');
  String get qIdeas => tr('Ideas', 'أفكار');
  String get qRate => tr('Rate', 'تقييم');
  String queueName(ReviewQueueKey q) => switch (q) {
    ReviewQueueKey.approve => qApprove,
    ReviewQueueKey.decisions => qDecisions,
    ReviewQueueKey.ideas => qIdeas,
    ReviewQueueKey.rate => qRate,
    ReviewQueueKey.unknown => '',
  };
  String get queueTitle => tr('Queue', 'الطابور');
  String get shortcuts => tr('Shortcuts', 'الاختصارات');
  String position(int n, int total) => tr('$n of $total', '$n من $total');
  String get forAds => tr('For ads', 'للإعلانات');
  String get forAdsGroup => tr('For ads (no date)', 'للإعلانات (بدون ميعاد)');

  // ---- Empty states ----------------------------------------------------
  String get emptyApprove =>
      tr('Nothing is waiting for you.', 'مفيش حاجة مستنياك.');
  String nextPost(String slot) => tr('Next post: $slot', 'البوست الجاي: $slot');
  String get openPlan => tr('Open the Plan', 'افتح الخطة');
  String get emptyDecisions => tr('No open decisions.', 'مفيش قرارات مفتوحة.');
  String get emptyIdeas => tr('No ideas to decide.', 'مفيش أفكار مستنية.');
  String get emptyRate =>
      tr('Nothing to rate. Good.', 'مفيش حاجة للتقييم. حلو.');
  String get noMatch => tr('No items match', 'مفيش حاجة مطابقة');
  String get clearFilters => tr('Clear filters', 'امسح الفلاتر');
  String get pickAnItem =>
      tr('Pick an item from the queue.', 'اختار حاجة من الطابور.');
  String get itemGone =>
      tr('This item is no longer there.', 'الحاجة دي مبقتش موجودة.');
  String get loadFailed =>
      tr('Could not load the queue.', 'مقدرناش نحمّل الطابور.');
  String get retry => tr('Try again', 'جرّب تاني');
  String get capNote => tr(
    'Showing the first 200. The rest load as you go.',
    'ظاهر أول 200. الباقي بيتحمّل وانت ماشي.',
  );

  // ---- Queue rows ------------------------------------------------------
  String waited(String how) => tr('waiting $how', 'مستني من $how');
  String sell(String score) => tr('Sell $score', 'بيع $score');
  String versionShort(int n) => 'v$n';
  String get thumbMissing => tr('No picture', 'مفيش صورة');

  // ---- Rate backlog ----------------------------------------------------
  String get parkedFilter => tr('Parked backlog', 'القديم المركون');
  String parkedCount(int n) => tr('Parked $n', 'مركون $n');
  String get ratedByMe => tr('Rated by me', 'اللي قيّمته');
  String get sortLabel => tr('Order', 'الترتيب');
  String get sortDefault => tr('Ready first', 'الجاهز الأول');
  String get sortNewest => tr('Newest', 'الأحدث');
  String get sortOldest => tr('Oldest', 'الأقدم');
  String get sortLowest => tr('Lowest rated', 'الأقل تقييم');
  String get sortSlot => tr('By slot', 'بالميعاد');
  String get sortWait => tr('By wait', 'بالانتظار');
  String get notNow => tr('Not now', 'مش دلوقتي');
  String get notNowDone =>
      tr('Left out of your Rate list.', 'اتشال من قايمة التقييم.');
  String get previous => tr('Previous', 'اللي قبله');
  String get rateThis => tr('Rate this', 'قيّم ده');
  String get yourRating => tr('Your rating', 'تقييمك');
  String stars(int n) => tr('$n of 5', '$n من 5');
  String get commentHint => tr('A comment (optional)', 'تعليق (اختياري)');
  String rated(int n) => tr('Rated $n of 5', 'اتقيّم $n من 5');
  String get ratingsTitle => tr('Team ratings', 'تقييم الفريق');
  String ratingSummary(String avg, int n) =>
      tr('$avg average from $n', 'متوسط $avg من $n');
  String get noRatingsYet => tr('No ratings yet', 'لسه محدش قيّم');

  // ---- Creative --------------------------------------------------------
  String get langAr => 'AR';
  String get langEn => 'EN';
  String get langBoth => 'AR + EN';
  String get arOnly => tr('AR only', 'عربي بس');
  String get enOnly => tr('EN only', 'إنجليزي بس');
  String get noMedia =>
      tr('No file on this version yet.', 'مفيش ملف على النسخة دي لسه.');
  String get play => tr('Play', 'شغّل');
  String get pause => tr('Pause', 'وقّف');
  String get versions => tr('Versions', 'النسخ');
  String get olderVersion => tr('Older version', 'نسخة أقدم');

  // ---- The decision column --------------------------------------------
  String get stage => tr('Stage', 'المرحلة');
  String get use => tr('Use', 'الاستخدام');
  String get slot => tr('Slot', 'الميعاد');
  String get noUse => tr('Not set', 'مش متحدد');
  String get noSlot => tr('No slot yet', 'مفيش ميعاد لسه');
  String get editUse => tr('Edit use', 'عدّل الاستخدام');
  String get editSlot => tr('Edit slot', 'عدّل الميعاد');
  String get caption => tr('Caption', 'الكابشن');
  String get capBoth => tr('Both', 'الاتنين');
  String get noCaption => tr('No caption yet.', 'مفيش كابشن لسه.');
  String get sellJudge => tr('Sell judge', 'حكم البيع');
  String get noVerdict => tr('No verdict yet', 'مفيش حكم لسه');
  String get whySells => tr('Why it sells', 'ليه هيبيع');
  String get whatStops => tr('What stops it', 'إيه اللي بيمنعه');
  String get fixes => tr('Fixes', 'التصليحات');
  String get verdictOutdated =>
      tr('The cut changed since this verdict.', 'القطعة اتغيرت بعد الحكم ده.');
  String get gateTitle => tr('Blocks approval', 'بيمنع الموافقة');
  String get gateOk => tr('Checks pass', 'الفحوصات تمام');
  String get hardYes => tr('Needs your hard yes', 'محتاج موافقتك الصريحة');
  String comments(int n) => tr('Comments ($n)', 'التعليقات ($n)');
  String get addComment => tr('Add a comment', 'ضيف تعليق');
  String get commentSend => tr('Send', 'ابعت');
  String get noComments => tr('No comments yet.', 'مفيش تعليقات لسه.');
  String get commentAdded => tr('Comment added', 'التعليق اتضاف');

  // ---- Actions ---------------------------------------------------------
  String get approve => tr('Approve', 'وافق');
  String get sendBack => tr('Send back', 'رجّع');
  String get reject => tr('Reject', 'ارفض');
  String get skip => tr('Skip', 'عدّي');
  String get undo => tr('Undo', 'تراجع');
  String get approved => tr('Approved', 'اتوافق عليه');
  String get sentBack => tr('Sent back', 'اتّرجع');
  String get rejected => tr('Rejected', 'اترفض');
  String get undone => tr('Back in the queue', 'رجع للطابور');
  String get rejectTitle => tr('Reject this piece?', 'ترفض القطعة دي؟');
  String get rejectBody => tr(
    'The whole piece is rejected, not just this version. Give the reason.',
    'القطعة كلها بتترفض، مش النسخة دي بس. اكتب السبب.',
  );
  String get reasonLabel => tr('Reason', 'السبب');
  String get cancel => tr('Cancel', 'إلغاء');
  String get confirm => tr('Confirm', 'تأكيد');
  String get answerSaved => tr('Answer saved', 'الإجابة اتسجلت');
  String get ideaDone => tr('Done', 'تمام');

  // ---- Waiting for (replaces Approve outside Review) --------------------
  /// The line that replaces an Approve button: "Waiting for: founder" (Arabic
  /// «مستني قرارك» for the founder himself, «مستني الموافقة» for anyone else).
  String waitingFor({required bool founder}) =>
      tr('Waiting for: founder', founder ? 'مستني قرارك' : 'مستني الموافقة');
  String get openInReview => tr('Open in Review', 'افتح في المراجعة');

  // ---- Shortcut sheet --------------------------------------------------
  String get shortcutsTitle => tr('Keyboard shortcuts', 'اختصارات الكيبورد');
  String get shortcutsRateTitle => tr('Rate mode', 'وضع التقييم');
  List<(String, String)> get shortcutRows => [
    ('J / K  ↓ / ↑', tr('Next / previous item', 'الجاي / اللي قبله')),
    ('A', tr('Approve', 'وافق')),
    ('F', tr('Send back (reason box)', 'رجّع (مع سبب)')),
    ('X', tr('Reject (asks to confirm)', 'ارفض (بيطلب تأكيد)')),
    ('S', tr('Skip', 'عدّي')),
    ('1  2  3', tr('AR, EN, AR + EN', 'عربي، إنجليزي، الاتنين')),
    ('← →', tr('Slide of a carousel', 'سلايد الكاروسيل')),
    (
      'Shift + ← →  [  ]',
      tr('Previous / next version', 'النسخة اللي قبلها / بعدها'),
    ),
    ('Space', tr('Play / pause', 'شغّل / وقّف')),
    ('C', tr('Write a comment', 'اكتب تعليق')),
    ('E', tr('Edit use and slot', 'عدّل الاستخدام والميعاد')),
    ('?', tr('This sheet', 'الورقة دي')),
  ];
  List<(String, String)> get shortcutRateRows => [
    ('1 – 5', tr('Stars', 'النجوم')),
    ('Z  K', tr('Previous', 'اللي قبله')),
    ('J', tr('Next', 'الجاي')),
  ];
  String get close => tr('Close', 'اقفل');

  // ---- Phone page ------------------------------------------------------
  String get back => tr('Back to the queue', 'ارجع للطابور');
  String get details => tr('Details', 'التفاصيل');
  String get queueDrawerOpen => tr('Open the queue', 'افتح الطابور');

  // ---- Decisions and ideas context ------------------------------------
  String get context => tr('Context', 'السياق');
  String get openReport => tr('Open the report', 'افتح التقرير');
  String raisedBy(String who) => tr('Raised by $who', 'من $who');
  String get ideaFromRef => tr('Came from this reference', 'جت من المرجع ده');
  String get ideaAngle => tr('Angle', 'الزاوية');
  String get ideaHook => tr('Hook', 'الهوك');
  String get noReference => tr('No reference attached.', 'مفيش مرجع مرفق.');
}
