import 'package:flutter/material.dart';

import '../../../core/theme/studio_theme.dart';
import '../../../core/theme/studio_tokens.dart';
import '../../../data/models/studio_enums.dart';
import '../../../data/models/studio_models.dart';
import '../paid_cycle_data.dart';
import '../paid_cycle_strings.dart';

/// The verdict of a creative in paid as a chip. Winner is gold (#C4A265).
class PaidVerdictChip extends StatelessWidget {
  const PaidVerdictChip({super.key, required this.verdict});

  final PaidVerdict verdict;

  @override
  Widget build(BuildContext context) {
    final t = PaidCycleStrings.of(context);
    final winner = verdict == PaidVerdict.winner;
    final (bg, fg) = switch (verdict) {
      PaidVerdict.winner => (StudioColors.jarzGold, Colors.white),
      PaidVerdict.oneMore => (StudioColors.softBlush, StudioColors.deepPlum),
      PaidVerdict.off => (const Color(0xFFFBE3E0), StudioColors.danger),
      _ => (StudioColors.blushPale, StudioColors.plumMuted),
    };
    return Container(
      padding: const EdgeInsets.symmetric(
        horizontal: StudioSpacing.sm,
        vertical: 2,
      ),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(StudioRadii.pill),
        border: winner ? null : Border.all(color: StudioColors.border),
      ),
      child: Text(
        t.verdict(verdict),
        style: StudioTextStyles.caption.copyWith(
          color: fg,
          fontWeight: winner ? FontWeight.w700 : null,
        ),
      ),
    );
  }
}

/// What a creative did in paid, on one line: the verdict chip, purchases, cost
/// per purchase and when it last ran. [panel] adds "ran in N ads" and the
/// spend. A piece that never ran (null) draws nothing.
class PaidResultStrip extends StatelessWidget {
  const PaidResultStrip({
    super.key,
    required this.pieceId,
    required this.result,
    this.panel = false,
    this.keyPrefix = '',
  });

  final String pieceId;
  final PaidResult? result;
  final bool panel;

  /// Put before every key (the panel and a card can be on screen together).
  final String keyPrefix;

  @override
  Widget build(BuildContext context) {
    final r = result;
    if (r == null) return const SizedBox.shrink();
    final t = PaidCycleStrings.of(context);
    final style = Theme.of(context).textTheme.bodySmall;
    final last = dayText(r.lastRan, t.ar);
    return Wrap(
      key: ValueKey('${keyPrefix}result-strip-$pieceId'),
      spacing: StudioSpacing.sm,
      runSpacing: StudioSpacing.xs,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        KeyedSubtree(
          key: ValueKey('${keyPrefix}result-chip-$pieceId'),
          child: PaidVerdictChip(verdict: r.verdict),
        ),
        Text(
          t.purchases(r.purchases),
          key: ValueKey('${keyPrefix}result-purchases-$pieceId'),
          style: style,
        ),
        if (r.costPerPurchase != null)
          Text(
            t.costPer(egp(r.costPerPurchase!)),
            key: ValueKey('${keyPrefix}result-cost-$pieceId'),
            style: style,
          ),
        if (last != null)
          Text(
            t.lastRan(last),
            key: ValueKey('${keyPrefix}result-last-$pieceId'),
            style: style,
          ),
        if (panel) ...[
          Text(
            t.ranIn(r.adsCount),
            key: ValueKey('${keyPrefix}result-ads-$pieceId'),
            style: style,
          ),
          Text(
            t.spent(egp(r.spend)),
            key: ValueKey('${keyPrefix}result-spend-$pieceId'),
            style: style,
          ),
          if (r.verdictLine.isNotEmpty)
            Text(
              r.verdictLine,
              key: ValueKey('${keyPrefix}result-line-$pieceId'),
              style: style?.copyWith(color: StudioColors.plumMuted),
            ),
        ],
      ],
    );
  }
}
