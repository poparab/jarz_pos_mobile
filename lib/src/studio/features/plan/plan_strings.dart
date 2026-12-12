import 'package:flutter/widgets.dart';

/// Texts of the Plan tab: lanes, the paid lane and the post panel. English and
/// Arabic side by side; the Arabic is short Egyptian wording.
class PlanStrings {
  const PlanStrings._(this.ar);
  final bool ar;

  static const en = PlanStrings._(false);
  static const arabic = PlanStrings._(true);

  static PlanStrings of(BuildContext context) =>
      Localizations.localeOf(context).languageCode == 'ar' ? arabic : en;

  String tr(String en, String ar) => this.ar ? ar : en;

  // Lanes.
  String get laneOrganic => tr('Organic', 'Organic');
  String get lanePaid => tr('Paid', 'إعلانات');
  String get laneBoth => tr('Both', 'الاتنين');
  String get laneLabel => tr('Lane', 'المسار');

  // The paid lane.
  String roundLaunch(String code) => tr('$code launch', 'إطلاق $code');
  String roundDay4(String code) =>
      tr('$code day-4 look', 'مراجعة اليوم 4 لـ $code');
  String roundDay7(String code) =>
      tr('$code day-7 read', 'قراءة اليوم 7 لـ $code');
  String get budgetStep => tr('Budget step', 'تغيير الميزانية');
  String get adsDue => tr('Ad due', 'إعلان مستني');
  String get nothingPaid => tr('Nothing planned', 'مفيش حاجة');

  // The post panel.
  String get captionAr => 'AR';
  String get captionEn => 'EN';
  String get noCaptionAr => tr('No Arabic caption.', 'مفيش كابشن عربي.');
  String get noCaptionEn => tr('No English caption.', 'مفيش كابشن إنجليزي.');
  String get paneAr => 'AR';
  String get paneEn => 'EN';
  String get waitingFor => tr('Waiting for: founder', 'مستني قرارك');
  String get openInReview => tr('Open in Review', 'افتح في المراجعة');
  String get closePanel => tr('Close', 'اقفل');
  String get plan => tr('Plan', 'الخطة');
}
