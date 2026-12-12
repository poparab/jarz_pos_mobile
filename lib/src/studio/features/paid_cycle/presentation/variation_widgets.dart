import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/theme/studio_tokens.dart';
import '../../../data/models/studio_enums.dart';
import '../../../shared/studio_toast.dart';
import '../paid_cycle_data.dart';
import '../paid_cycle_strings.dart';
import 'ad_decision_widgets.dart' show showPaidCycleError;
import 'paid_cycle_ask.dart';

/// Where the new Idea is opened.
String makePiecePath(String pieceId) => '/make/piece/$pieceId';

/// "Make a variation": asks for the brief (what changes), makes a new Idea
/// from this piece and opens it in Make. Drawn for the founder and the lead on
/// any piece; [highlight] makes it the main button (a winner).
class MakeVariationButton extends ConsumerStatefulWidget {
  const MakeVariationButton({
    super.key,
    required this.piece,
    this.highlight = false,
  });

  final PaidPiece piece;
  final bool highlight;

  @override
  ConsumerState<MakeVariationButton> createState() =>
      _MakeVariationButtonState();
}

class _MakeVariationButtonState extends ConsumerState<MakeVariationButton> {
  bool _busy = false;

  Future<void> _run() async {
    final t = PaidCycleStrings.of(context);
    final out = await askFields(
      context,
      title: t.variationTitle,
      explain: t.variationExplain,
      fields: [
        AskField(
          label: t.variationLabel,
          minLength: 5,
          shortMessage: t.briefShort,
        ),
      ],
      confirm: t.variationConfirm,
    );
    if (out == null || !mounted) return;
    setState(() => _busy = true);
    try {
      final made = await ref
          .read(paidCycleRepositoryProvider)
          .variationFrom(widget.piece.id, out.first);
      showStudioToast(t.variationDone);
      if (mounted) context.go(makePiecePath(made.id));
    } catch (e) {
      if (mounted) await showPaidCycleError(context, e);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (!ref.watch(canDecideAdsProvider)) return const SizedBox.shrink();
    final t = PaidCycleStrings.of(context);
    final key = ValueKey('make-variation-${widget.piece.id}');
    return widget.highlight
        ? FilledButton(
            key: key,
            style: FilledButton.styleFrom(
              backgroundColor: StudioColors.jarzGold,
              foregroundColor: Colors.white,
            ),
            onPressed: _busy ? null : _run,
            child: Text(t.makeVariation),
          )
        : OutlinedButton(
            key: key,
            onPressed: _busy ? null : _run,
            child: Text(t.makeVariation),
          );
  }
}

/// "Remake" on a reference: asks why the original won (15 characters or more,
/// required) and an optional brief, makes a new Idea from the competitor
/// original and opens it in Make.
class RemakeButton extends ConsumerStatefulWidget {
  const RemakeButton({
    super.key,
    required this.referenceId,
    this.use = PieceUse.paidOnly,
  });

  final String referenceId;

  /// Paid only for a static or carousel, Feed + paid for a reel.
  final PieceUse use;

  @override
  ConsumerState<RemakeButton> createState() => _RemakeButtonState();
}

class _RemakeButtonState extends ConsumerState<RemakeButton> {
  bool _busy = false;

  Future<void> _run() async {
    final t = PaidCycleStrings.of(context);
    final out = await askFields(
      context,
      title: t.remakeTitle,
      explain: t.remakeExplain,
      fields: [
        AskField(
          label: t.whyItWonLabel,
          minLength: 15,
          shortMessage: t.whyShort,
        ),
        AskField(label: t.remakeBriefLabel),
      ],
      confirm: t.remakeConfirm,
    );
    if (out == null || !mounted) return;
    setState(() => _busy = true);
    try {
      final made = await ref
          .read(paidCycleRepositoryProvider)
          .remake(
            widget.referenceId,
            out[0],
            brief: out[1].isEmpty ? null : out[1],
            use: widget.use.wire,
          );
      showStudioToast(t.remakeDone);
      if (mounted) context.go(makePiecePath(made.id));
    } catch (e) {
      if (mounted) await showPaidCycleError(context, e);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (!ref.watch(canDecideAdsProvider)) return const SizedBox.shrink();
    final t = PaidCycleStrings.of(context);
    return FilledButton.tonal(
      key: const ValueKey('ref-remake'),
      onPressed: _busy ? null : _run,
      child: Text(t.remake),
    );
  }
}

/// Where a piece came from, in one or two lines: a variation of a winner, a
/// remake with why the original won. Nothing for a new idea.
class PieceOriginLines extends StatelessWidget {
  const PieceOriginLines({super.key, required this.piece});

  final PaidPiece piece;

  @override
  Widget build(BuildContext context) {
    final t = PaidCycleStrings.of(context);
    final style = Theme.of(context).textTheme.bodySmall;
    final lines = <Widget>[
      if (piece.origin == PieceOrigin.variation && piece.parentPiece != null)
        Text(
          t.variationOf(piece.parentPiece!),
          key: ValueKey('origin-variation-${piece.id}'),
          style: style,
        ),
      if (piece.origin == PieceOrigin.remake)
        Text(
          t.remadeFromReference,
          key: ValueKey('origin-remake-${piece.id}'),
          style: style,
        ),
      if ((piece.whyItWon ?? '').isNotEmpty)
        Text(
          t.whyItWon(piece.whyItWon!),
          key: ValueKey('why-it-won-${piece.id}'),
          style: style?.copyWith(fontWeight: FontWeight.w600),
        ),
    ];
    if (lines.isEmpty) return const SizedBox.shrink();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: lines,
    );
  }
}
