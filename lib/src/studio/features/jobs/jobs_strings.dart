import 'package:flutter/widgets.dart';

import '../../core/l10n/plural.dart';
import '../../shared/studio_tr.dart';
import 'jobs_data.dart';

/// Words of the Jobs screen and the Today line, English and Arabic. "job"
/// stays English inside Arabic, like verdict and scorecard (GLOSSARY.md).
class JobsStrings {
  const JobsStrings(this.c);
  final BuildContext c;

  static JobsStrings of(BuildContext context) => JobsStrings(context);

  String get title => c.tr('Jobs', 'الـ Jobs');
  String get moreEntry => title;
  String get empty => c.tr(
    'No jobs yet. When Claude runs a data change, its preview shows here.',
    'لسه مفيش jobs. لما Claude يجهّز تغيير في الداتا، الـ preview بتاعه هيظهر هنا.',
  );
  String get emptyFirstStep =>
      c.tr('Ask Claude to run a preview.', 'اطلب من Claude يجهّز preview.');

  String waitingGroup(bool founder) => founder
      ? c.tr('Waiting for your OK', 'مستنية موافقتك')
      : c.tr("Waiting for the founder's OK", 'مستنية موافقة المؤسس');
  String get recentGroup => c.tr('Recent runs', 'آخر التشغيلات');

  String todayLine(int n) => c.count(
    n,
    one: 'job waiting for your OK',
    many: 'jobs waiting for your OK',
    ar: const ArNoun(
      one: 'job واحد مستني موافقتك',
      two: 'jobين مستنيين موافقتك',
      few: 'jobs مستنيين موافقتك',
      many: 'job مستني موافقتك',
    ),
  );

  String changes(int n) => c.count(
    n,
    one: 'change',
    many: 'changes',
    ar: const ArNoun(
      one: 'تغيير واحد',
      two: 'تغييرين',
      few: 'تغييرات',
      many: 'تغيير',
    ),
  );

  String jobName(String key, String fallback) {
    final names = _jobs[key];
    return names == null ? fallback : c.tr(names.$1, names.$2);
  }

  static const _jobs = <String, (String, String)>{
    'label_angle_hook': (
      'Set angle and hook labels on pieces',
      'تسمية الـ angle والـ hook على القطع',
    ),
    'restructure_c_language': (
      'Set the language of versions and posts',
      'ضبط لغة النسخ والبوستات',
    ),
    'restore_archived': ('Restore from archive', 'رجوع من الأرشيف'),
    'paid_only_restage': (
      'Move Paid only pieces to In review',
      'نقل قطع Paid only للريفيو',
    ),
  };

  String mode(bool apply) =>
      apply ? c.tr('Applied', 'اتطبّق') : c.tr('Preview', 'Preview');

  String state(RunState s) => switch (s) {
    RunState.waiting => c.tr('Waiting for OK', 'مستني الموافقة'),
    RunState.applied => c.tr('Applied', 'اتطبّق'),
    RunState.expired => c.tr('Expired', 'انتهى'),
    RunState.previewed => c.tr('Preview only', 'preview بس'),
    RunState.done => c.tr('Done', 'خلص'),
    RunState.failed => c.tr('Failed', 'فشل'),
  };

  String ranBy(String who, String when) => c.tr('$who, $when', '$who، $when');

  String usableUntil(String time) =>
      c.tr('Usable until $time', 'صالح لحد $time');
  String expiredAt(String time) =>
      c.tr('Expired at $time', 'انتهى الساعة $time');
  String get expiredHelp => c.tr(
    'This preview expired. Ask Claude to run it again.',
    'الـ preview ده انتهى. اطلب من Claude يشغّله تاني.',
  );
  String get truncatedHelp => c.tr(
    'More changes than one apply may take. Ask Claude to split it.',
    'التغييرات أكتر من اللي ينفع يتطبّق مرة واحدة. اطلب من Claude يقسّمها.',
  );
  String get botHelp => c.tr(
    'Claude applies this one after the preview. It needs no OK from you.',
    'Claude بيطبّق ده بعد الـ preview. مش محتاج موافقتك.',
  );
  String get leadHelp => c.tr(
    'Only the founder applies a job.',
    'المؤسس بس هو اللي بيطبّق الـ job.',
  );

  String get apply => c.tr('Apply', 'طبّق');
  String get cancel => c.tr('Cancel', 'إلغاء');
  String confirmApply(int n) => c.tr(
    'Apply $n ${n == 1 ? 'change' : 'changes'}?',
    'تطبّق ${changes(n)}؟',
  );
  String get confirmBody =>
      c.tr('This changes the pieces for real.', 'ده بيغيّر القطع فعلًا.');
  String appliedResult(int n) => c.tr(
    'Applied: $n ${n == 1 ? 'change' : 'changes'} made.',
    'اتطبّق: ${changes(n)}.',
  );
  String get resultTitle => c.tr('Result', 'النتيجة');

  String get countsTitle => c.tr('Counts', 'الأرقام');
  String get itemsTitle => c.tr('Items', 'العناصر');
  String get noItems => c.tr('No items.', 'مفيش عناصر.');
  String get errorRowsTitle => c.tr("Won't be applied", 'مش هيتطبّق');
  String get notFound => c.tr(
    'This run is no longer in the list. Go back and refresh.',
    'التشغيل ده مبقاش في القايمة. ارجع وحدّث.',
  );
  String get refresh => c.tr('Refresh', 'تحديث');
  String get retry => c.tr('Retry', 'جرّب تاني');

  String get dash => '—';

  String field(String key) => switch (key) {
    'angle' => c.tr('angle', 'angle'),
    'hook' => c.tr('hook', 'hook'),
    'lang' => c.tr('language', 'اللغة'),
    'to' => c.tr('moves to', 'بيتنقل لـ'),
    _ => key.replaceAll('_', ' '),
  };
  String count(String key) => switch (key) {
    'rows' => c.tr('rows', 'الصفوف'),
    'changed' => c.tr('changed', 'اتغيّر'),
    'unchanged' => c.tr('unchanged', 'من غير تغيير'),
    'errors' => c.tr('errors', 'أخطاء'),
    'checked' => c.tr('checked', 'اتفحص'),
    'moved' => c.tr('moved', 'اتنقل'),
    _ => key.replaceAll('_', ' '),
  };
}
