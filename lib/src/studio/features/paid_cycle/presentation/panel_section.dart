import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../../core/theme/studio_tokens.dart';
import '../../../data/models/studio_models.dart';
import '../paid_cycle_data.dart';
import '../paid_cycle_strings.dart';
import 'ad_decision_widgets.dart';
import 'paid_result_strip.dart';
import 'variation_widgets.dart';

/// The paid cycle on a piece's panel (contract 1.15): the "Ali asked for an
/// edit" note, what it did in paid ("ran in N ads"), Ali's call and its three
/// buttons, where it came from, Make a variation and the variations made from
/// it. Draws nothing for a piece with none of these.
class PaidCyclePanelSection extends StatelessWidget {
  const PaidCyclePanelSection({
    super.key,
    required this.piece,
    this.onChanged,
    this.openPiece,
  });

  final StudioPiece piece;

  /// Called after Ali's call went through (the tab reads its lists again).
  final VoidCallback? onChanged;

  /// The address of another piece in the same tab.
  final String Function(String id)? openPiece;

  @override
  Widget build(BuildContext context) {
    final t = PaidCycleStrings.of(context);
    final p = PaidPiece.fromPiece(piece);
    final variations = piece.variations ?? const <VariationBrief>[];
    return Padding(
      key: ValueKey('paid-cycle-${piece.id}'),
      padding: const EdgeInsets.only(top: StudioSpacing.md),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          AliEditBadge(piece: p, compact: false, keyPrefix: 'panel-'),
          if (piece.paidResult != null)
            Padding(
              padding: const EdgeInsets.only(top: StudioSpacing.xs),
              child: PaidResultStrip(
                pieceId: piece.id,
                result: piece.paidResult,
                panel: true,
                keyPrefix: 'panel-',
              ),
            ),
          if (piece.adDecision != null)
            Padding(
              padding: const EdgeInsets.only(top: StudioSpacing.xs),
              child: AdDecisionLine(piece: p, keyPrefix: 'panel-'),
            ),
          PieceOriginLines(piece: p),
          Padding(
            padding: const EdgeInsets.only(top: StudioSpacing.sm),
            child: Wrap(
              spacing: StudioSpacing.sm,
              runSpacing: StudioSpacing.sm,
              children: [
                AdDecisionBar(piece: p, onDone: onChanged, keyPrefix: 'panel-'),
                MakeVariationButton(piece: p, highlight: p.isWinner),
              ],
            ),
          ),
          if (variations.isNotEmpty) ...[
            const SizedBox(height: StudioSpacing.sm),
            Text(
              t.variationsTitle,
              style: Theme.of(context).textTheme.titleSmall,
            ),
            for (final v in variations)
              InkWell(
                key: ValueKey('variation-${v.id}'),
                onTap: openPiece == null
                    ? null
                    : () => context.go(openPiece!(v.id)),
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    vertical: StudioSpacing.xs,
                  ),
                  child: Text(
                    '${v.id}  ${v.title}',
                    style: Theme.of(context).textTheme.bodyMedium,
                  ),
                ),
              ),
          ],
        ],
      ),
    );
  }
}
