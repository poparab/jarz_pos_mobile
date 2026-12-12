import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/theme/studio_theme.dart';
import '../../../core/theme/studio_tokens.dart';
import '../../../data/models/studio_enums.dart';
import '../../../data/studio_error.dart';
import '../../../shared/studio_error_text.dart';
import '../../../shared/studio_toast.dart';
import '../../review/presentation/review_helpers.dart' show showGateProblems;
import '../../review/review_strings.dart';
import '../paid_cycle_data.dart';
import '../paid_cycle_strings.dart';
import 'paid_cycle_ask.dart';

/// Shows a failed paid-cycle write in plain words; a gate failure lists its
/// problems in the sheet the rest of the app uses.
Future<void> showPaidCycleError(BuildContext context, Object error) async {
  if (error is StudioGateFailed) {
    // ask_edit on a version that is already published is refused this way.
    await showGateProblems(context, ReviewStrings.of(context), error.problems);
    return;
  }
  showStudioError(context, error);
}

/// Ali's decision on a piece, as a line: "Refused for ads · Ali: the hook is
/// slow". Nothing when no call was made yet.
class AdDecisionLine extends StatelessWidget {
  const AdDecisionLine({super.key, required this.piece, this.keyPrefix = ''});

  final PaidPiece piece;
  final String keyPrefix;

  @override
  Widget build(BuildContext context) {
    final d = piece.adDecision;
    if (d == null || d.decision == AdDecision.unknown) {
      return const SizedBox.shrink();
    }
    final t = PaidCycleStrings.of(context);
    final warn = d.decision != AdDecision.taken;
    return Text(
      t.decisionLine(d.decision, d.reason, adDecisionBy(d)),
      key: ValueKey('${keyPrefix}ad-decision-${piece.id}'),
      style: Theme.of(context).textTheme.bodySmall?.copyWith(
        color: warn ? StudioColors.warning : StudioColors.success,
        fontWeight: FontWeight.w600,
      ),
    );
  }
}

/// "Ali asked for an edit" with his note, on a card in Make and in the panel.
/// Nothing unless the last call on the piece was an edit request.
class AliEditBadge extends StatelessWidget {
  const AliEditBadge({
    super.key,
    required this.piece,
    this.compact = true,
    this.keyPrefix = '',
  });

  final PaidPiece piece;
  final String keyPrefix;

  /// A card: the note is cut to two lines.
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final d = piece.adDecision;
    if (d == null || d.decision != AdDecision.editAsked) {
      return const SizedBox.shrink();
    }
    final t = PaidCycleStrings.of(context);
    final note = d.reason ?? '';
    return Container(
      key: ValueKey('${keyPrefix}ali-edit-${piece.id}'),
      width: double.infinity,
      padding: const EdgeInsets.symmetric(
        horizontal: StudioSpacing.sm,
        vertical: StudioSpacing.xs,
      ),
      decoration: BoxDecoration(
        color: const Color(0xFFFFF3DA),
        borderRadius: BorderRadius.circular(StudioRadii.sm),
        border: Border.all(color: StudioColors.jarzGold),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            t.aliAskedEdit,
            key: ValueKey('${keyPrefix}ali-edit-title-${piece.id}'),
            style: StudioTextStyles.caption.copyWith(
              color: StudioColors.deepPlum,
              fontWeight: FontWeight.w700,
            ),
          ),
          if (piece.waitingFor == WaitingFor.maker)
            Text(
              t.waitingForMaker,
              key: ValueKey('${keyPrefix}ali-edit-waiting-${piece.id}'),
              style: StudioTextStyles.caption,
            ),
          if (note.isNotEmpty)
            Text(
              note,
              key: ValueKey('${keyPrefix}ali-edit-note-${piece.id}'),
              maxLines: compact ? 2 : null,
              overflow: compact ? TextOverflow.ellipsis : null,
              style: Theme.of(context).textTheme.bodySmall,
            ),
        ],
      ),
    );
  }
}

/// The three buttons of Ali's call: Take into ads, Refuse, Ask for an edit.
/// Drawn only for the founder and the lead, and only on a piece that is in
/// For ads. Refuse and Ask for an edit need a reason of 5 characters or more.
class AdDecisionBar extends ConsumerStatefulWidget {
  const AdDecisionBar({
    super.key,
    required this.piece,
    this.onDone,
    this.keyPrefix = '',
  });

  final PaidPiece piece;
  final String keyPrefix;

  /// Called after a call went through (the tab reads its lists again).
  final VoidCallback? onDone;

  @override
  ConsumerState<AdDecisionBar> createState() => _AdDecisionBarState();
}

class _AdDecisionBarState extends ConsumerState<AdDecisionBar> {
  bool _busy = false;

  Future<void> _send(
    AdDecision kind, {
    String? reason,
    required String done,
  }) async {
    setState(() => _busy = true);
    try {
      await ref
          .read(paidCycleRepositoryProvider)
          .decide(widget.piece.id, kind, reason: reason);
      showStudioToast(done);
      widget.onDone?.call();
    } catch (e) {
      if (mounted) await showPaidCycleError(context, e);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _take() =>
      _send(AdDecision.taken, done: PaidCycleStrings.of(context).takenDone);

  Future<void> _ask(AdDecision kind) async {
    final t = PaidCycleStrings.of(context);
    final refuse = kind == AdDecision.refused;
    final out = await askFields(
      context,
      title: refuse ? t.refuseTitle : t.editTitle,
      explain: refuse ? t.refuseExplain : t.editExplain,
      fields: [
        AskField(
          label: refuse ? t.refuseLabel : t.editLabel,
          minLength: 5,
          shortMessage: t.reasonShort,
        ),
      ],
      confirm: refuse ? t.refuseConfirm : t.editConfirm,
    );
    if (out == null || !mounted) return;
    await _send(
      kind,
      reason: out.first,
      done: refuse ? t.refusedDone : t.editAskedDone,
    );
  }

  @override
  Widget build(BuildContext context) {
    final p = widget.piece;
    if (!ref.watch(canDecideAdsProvider) || !paidPieceCanGoToAds(p)) {
      return const SizedBox.shrink();
    }
    final t = PaidCycleStrings.of(context);
    return Wrap(
      key: ValueKey('${widget.keyPrefix}ad-decision-bar-${p.id}'),
      spacing: StudioSpacing.sm,
      runSpacing: StudioSpacing.xs,
      children: [
        FilledButton(
          key: ValueKey('${widget.keyPrefix}ad-take-${p.id}'),
          style: FilledButton.styleFrom(
            visualDensity: VisualDensity.compact,
            backgroundColor: StudioColors.berryPink,
          ),
          onPressed: _busy ? null : _take,
          child: Text(t.take),
        ),
        OutlinedButton(
          key: ValueKey('${widget.keyPrefix}ad-refuse-${p.id}'),
          style: OutlinedButton.styleFrom(
            visualDensity: VisualDensity.compact,
            foregroundColor: StudioColors.danger,
          ),
          onPressed: _busy ? null : () => _ask(AdDecision.refused),
          child: Text(t.refuse),
        ),
        OutlinedButton(
          key: ValueKey('${widget.keyPrefix}ad-askedit-${p.id}'),
          style: OutlinedButton.styleFrom(visualDensity: VisualDensity.compact),
          onPressed: _busy ? null : () => _ask(AdDecision.editAsked),
          child: Text(t.askEdit),
        ),
      ],
    );
  }
}
