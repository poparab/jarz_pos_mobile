/// What goes on a 40 x 12 mm expiry label, worked out from the production
/// date alone.
///
/// Nobody types a date: the operator picks the production day and the
/// product type, and the expiry date — including its year — is computed here.
/// Twice a label went out reading `Exp: 5/3/2026` for a December 2026
/// production because the year was typed by hand; computing it is the fix.
library;

/// A product family with its own shelf life. Only the fridge life differs
/// today (mango keeps 3 days instead of 7); the freezer life is shared.
enum ExpiryProduct {
  standard(fridgeDays: 7, freezerMonths: 3),
  mango(fridgeDays: 3, freezerMonths: 3);

  const ExpiryProduct({required this.fridgeDays, required this.freezerMonths});

  final int fridgeDays;
  final int freezerMonths;
}

/// The four printed lines of one label.
class ExpiryLabelContent {
  const ExpiryLabelContent({
    required this.product,
    required this.productionDate,
    required this.expiryDate,
  });

  factory ExpiryLabelContent.forProduct(
    ExpiryProduct product,
    DateTime productionDate,
  ) {
    final prod = dateOnly(productionDate);
    return ExpiryLabelContent(
      product: product,
      productionDate: prod,
      expiryDate: expiryFor(prod, product),
    );
  }

  final ExpiryProduct product;
  final DateTime productionDate;
  final DateTime expiryDate;

  String get prodLine => 'Prod: ${formatLabelDate(productionDate)}';
  String get expLine => 'Exp: ${formatLabelDate(expiryDate)}';
  String get fridgeLine => 'Valid ${product.fridgeDays} days in fridge';
  String get freezerLine => 'Valid ${product.freezerMonths} months in freezer';

  List<String> get lines => [prodLine, expLine, fridgeLine, freezerLine];
}

DateTime dateOnly(DateTime d) => DateTime(d.year, d.month, d.day);

/// Expiry = production + freezer months, minus one day — the rule the labels
/// already follow (6/12/2026 -> 5/3/2027).
///
/// A production day that does not exist in the target month is clamped to
/// that month's last day first (30 Nov + 3 months -> 28 Feb, then 27 Feb), so
/// the label never claims more shelf life than the rule allows.
DateTime expiryFor(DateTime productionDate, ExpiryProduct product) {
  final prod = dateOnly(productionDate);
  return dateOnly(
    addMonthsClamped(
      prod,
      product.freezerMonths,
    ).subtract(const Duration(days: 1)),
  );
}

DateTime addMonthsClamped(DateTime d, int months) {
  final totalMonths = d.year * 12 + (d.month - 1) + months;
  final year = totalMonths ~/ 12;
  final month = totalMonths % 12 + 1;
  final lastDay = DateTime(year, month + 1, 0).day;
  final day = d.day > lastDay ? lastDay : d.day;
  // Noon avoids any DST edge turning the subtraction above into the wrong day.
  return DateTime(year, month, day, 12);
}

/// Day/month/year without leading zeros, as the labels have always read.
String formatLabelDate(DateTime d) => '${d.day}/${d.month}/${d.year}';
