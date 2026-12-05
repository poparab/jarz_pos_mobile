import 'package:flutter/widgets.dart';

import 'expiry_label_rules.dart';
import 'expiry_label_settings.dart';

/// English and Arabic for the expiry-label screen. Feature-local rather than
/// in the `.arb` files: an `.arb` edit forces a full APK, and this ships as a
/// Shorebird patch. The label itself is always printed in English.
class ExpiryLabelStrings {
  const ExpiryLabelStrings._(this.isAr);

  static const en = ExpiryLabelStrings._(false);
  static const ar = ExpiryLabelStrings._(true);

  static ExpiryLabelStrings of(BuildContext context) =>
      Localizations.localeOf(context).languageCode == 'ar' ? ar : en;

  final bool isAr;
  String _t(String english, String arabic) => isAr ? arabic : english;

  String get title => _t('Labels', 'الملصقات');
  String get openTooltip => _t(
    'Print labels (expiry / free text)',
    'طباعة ملصقات (صلاحية / كتابة حرة)',
  );
  String get openCardBody => _t(
    '40 x 12 mm: expiry dates worked out for you, or your own text.',
    'ملصقات ٤٠ × ١٢ مم: صلاحية بتتحسب تلقائيًا، أو كتابة حرة.',
  );

  String get modeExpiry => _t('Expiry', 'صلاحية');
  String get modeFreeText => _t('Free text', 'كتابة حرة');
  String get textHeading => _t('What to write', 'الكتابة');
  String lineHint(int n) => _t('Line $n', 'سطر $n');
  String get textHint => _t(
    'Up to 4 lines. Fewer lines print bigger.',
    'لحد ٤ سطور. كل ما السطور تقل الكتابة تكبر.',
  );
  String get addDate => _t('Add a date line', 'إضافة سطر تاريخ');
  String get dayHeading => _t('Date', 'التاريخ');
  String get recentHeading => _t('Recent labels', 'ملصقات سابقة');
  String get clearText => _t('Clear', 'مسح');
  String get emptyText =>
      _t('Write at least one line.', 'اكتب سطر واحد على الأقل.');

  String get productHeading => _t('Product', 'المنتج');
  String product(ExpiryProduct p) => switch (p) {
    ExpiryProduct.standard => _t('All products', 'كل المنتجات'),
    ExpiryProduct.mango => _t('Mango', 'مانجو'),
  };
  String productHint(ExpiryProduct p) => _t(
    '${p.fridgeDays} days fridge · ${p.freezerMonths} months freezer',
    '${p.fridgeDays} أيام ثلاجة · ${p.freezerMonths} شهور فريزر',
  );

  String get productionDayHeading => _t('Production day', 'يوم الإنتاج');
  String get yesterday => _t('Yesterday', 'أمس');
  String get today => _t('Today', 'اليوم');
  String get tomorrow => _t('Tomorrow', 'غدًا');

  String get countHeading => _t('How many labels', 'عدد الملصقات');

  String get previewHeading => _t('Label preview', 'معاينة الملصق');
  String checkLine(String prod, String exp) => _t(
    'Produced $prod  →  expires $exp',
    // No arrow: the Arabic font has no glyph for it.
    'إنتاج $prod  |  انتهاء $exp',
  );

  String get positionHeading =>
      _t('Position on the label', 'مكان الكتابة على الملصق');
  String get positionHint => _t(
    'If the writing is not centred on the label, move it here. Saved on this phone.',
    'لو الكتابة مش في نص الملصق، حرّكها من هنا. بتتحفظ على الموبايل ده.',
  );
  String get left => _t('Left', 'شمال');
  String get right => _t('Right', 'يمين');
  String get up => _t('Up', 'فوق');
  String get down => _t('Down', 'تحت');
  String get horizontal => _t('Left / right', 'شمال / يمين');
  String get vertical => _t('Up / down', 'فوق / تحت');
  String get reset => _t('Reset', 'إرجاع');
  String mm(double v) {
    final s = v == v.roundToDouble()
        ? v.toInt().toString()
        : v.toStringAsFixed(1);
    final signed = v > 0 ? '+$s' : s;
    return _t('$signed mm', '$signed مم');
  }

  String printButton(int n) =>
      _t('Print $n ${n == 1 ? 'label' : 'labels'}', 'اطبع $n ملصق');
  String get printing => _t('Printing…', 'جاري الطباعة…');
  String printed(int n) =>
      _t('Sent $n labels to the printer', 'تم إرسال $n ملصق للطابعة');
  String get notConnected => _t(
    'No printer connected. Connect the printer first.',
    'مفيش طابعة متوصلة. وصّل الطابعة الأول.',
  );
  String get connectPrinter => _t('Connect printer', 'توصيل الطابعة');
  String get printFailed =>
      _t('Printing failed. Try again.', 'فشلت الطباعة. حاول تاني.');
  String bigRunConfirm(int n) => _t('Print $n labels?', 'طباعة $n ملصق؟');
  String get cancel => _t('Cancel', 'إلغاء');
  String get confirm => _t('Print', 'اطبع');

  String get settingsTitle =>
      _t('Label printer settings', 'إعدادات طابعة الملصقات');
  String get languageHeading => _t('Printer language', 'لغة الطابعة');
  String language(LabelPrinterLanguage l) => switch (l) {
    LabelPrinterLanguage.tspl => _t(
      'Label mode (TSPL) — recommended',
      'وضع الملصقات (TSPL) — المفضّل',
    ),
    LabelPrinterLanguage.escpos => _t(
      'Receipt mode (ESC/POS)',
      'وضع الإيصالات (ESC/POS)',
    ),
  };
  String get languageHint => _t(
    'If a test label prints nothing or prints symbols, switch mode.',
    'لو ملصق التجربة طلع فاضي أو رموز غريبة، غيّر الوضع.',
  );
  String get flip => _t('Turn print upside down', 'اقلب الطباعة');
  String get flipHint => _t(
    'Use if the writing comes out upside down.',
    'استخدمها لو الكتابة طالعة مقلوبة.',
  );
  String get gapHeading => _t('Gap between labels', 'المسافة بين الملصقات');
  String get testPrint => _t('Print 1 alignment test', 'اطبع ملصق تجربة واحد');
  String get testPrintHint => _t(
    'Prints one label with a box around its edges, to check the position.',
    'بيطبع ملصق واحد عليه إطار حوالين الحواف، علشان تتأكد من المكان.',
  );
  String get done => _t('Done', 'تم');
}
