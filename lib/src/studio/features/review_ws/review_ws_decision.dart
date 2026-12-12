import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/theme/studio_tokens.dart';
import '../../data/models/studio_enums.dart';
import '../../data/models/studio_models.dart';
import '../../shared/person_text.dart';
import '../../shared/stage_chip.dart';
import '../inbox/presentation/inbox_strings.dart';
import '../inbox/presentation/ui_helpers.dart';
import '../paid_cycle/paid_cycle_data.dart' show PaidPiece;
import '../paid_cycle/presentation/ad_decision_widgets.dart'
    show AdDecisionLine;
import '../paid_cycle/presentation/paid_result_strip.dart';
import '../paid_cycle/presentation/variation_widgets.dart'
    show PieceOriginLines;
import '../pieces/pieces_strings.dart';
import '../review/presentation/review_helpers.dart';
import '../review/presentation/version_sections.dart';
import '../review/state/version_review_state.dart';
import 'review_ws_creative.dart' show LangMode;
import 'review_ws_data.dart';
import 'review_ws_strings.dart';

/// A caption in its two languages.
class CaptionParts {
  const CaptionParts({this.ar, this.en, this.joined});
  final String? ar;
  final String? en;

  /// The caption as one text, when it could not be told apart by language.
  final String? joined;

  bool get hasBoth => (ar ?? '').isNotEmpty && (en ?? '').isNotEmpty;
  bool get isEmpty =>
      (ar ?? '').isEmpty && (en ?? '').isEmpty && (joined ?? '').isEmpty;
}

bool _hasArabic(String s) => s.runes.any((r) => r >= 0x0600 && r <= 0x06FF);
bool _hasLatin(String s) =>
    s.runes.any((r) => (r >= 0x41 && r <= 0x5A) || (r >= 0x61 && r <= 0x7A));

/// The post's own `caption_ar` / `caption_en` when the server sends them
/// (language data); otherwise the one caption cut at its blank line when that
/// gives an Arabic block and an English block.
CaptionParts captionParts(ReviewItemData d) {
  for (final p in d.posts) {
    if ((p.captionAr ?? '').isNotEmpty || (p.captionEn ?? '').isNotEmpty) {
      return CaptionParts(ar: p.captionAr, en: p.captionEn, joined: d.caption);
    }
  }
  final text = (d.caption ?? '').trim();
  if (text.isEmpty) return const CaptionParts();
  final blocks = text.split(RegExp(r'\n\s*\n'));
  if (blocks.length == 2 &&
      _hasArabic(blocks[0]) &&
      !_hasLatin(blocks[0].replaceAll(RegExp(r'#\S+'), '')) &&
      _hasLatin(blocks[1]) &&
      !_hasArabic(blocks[1])) {
    return CaptionParts(ar: blocks[0], en: blocks[1], joined: text);
  }
  return CaptionParts(joined: text);
}

/// The scrolling body of the decision column (and of the phone page below the
/// creative): identity, use and slot, caption, sell verdict, gate problems and
/// comments.
class ReviewDecisionBody extends ConsumerStatefulWidget {
  const ReviewDecisionBody({
    super.key,
    required this.data,
    required this.versionNo,
    required this.versionTotal,
    required this.commentFocus,
    this.captionLang,
    this.onCaptionLang,
    this.embedded = false,
  });

  /// Phone: the body sits inside the page's own scroll, with the caption and
  /// the sell judge as collapsible rows.
  final bool embedded;

  final ReviewItemData data;
  final int versionNo;
  final int versionTotal;
  final FocusNode commentFocus;
  final LangMode? captionLang;
  final ValueChanged<LangMode>? onCaptionLang;

  @override
  ConsumerState<ReviewDecisionBody> createState() => _ReviewDecisionBodyState();
}

class _ReviewDecisionBodyState extends ConsumerState<ReviewDecisionBody> {
  final _comment = TextEditingController();
  bool _sending = false;
  LangMode _cap = LangMode.both;

  @override
  void dispose() {
    _comment.dispose();
    super.dispose();
  }

  Future<void> _send() async {
    final body = _comment.text.trim();
    if (body.isEmpty || _sending) return;
    setState(() => _sending = true);
    final out = await ref
        .read(reviewWsActionsProvider)
        .comment(widget.data.version.id, body);
    if (!mounted) return;
    setState(() => _sending = false);
    if (out.ok) {
      _comment.clear();
      ref.invalidate(versionCommentsProvider(widget.data.version.id));
      ref.invalidate(reviewItemProvider);
    }
  }

  @override
  Widget build(BuildContext context) {
    final d = widget.data;
    final t = ReviewWsStrings.of(context);
    final p = PiecesStrings.of(context);
    final inbox = InboxStrings.of(context);
    final theme = Theme.of(context);
    final v = d.version;
    final use = d.piece?.use;
    final slot = d.nextSlot ?? d.firstPost?.slotTime;
    final stage = uiStage(d.stage);
    final caps = captionParts(d);
    final cap = widget.captionLang ?? _cap;
    final failing = <String>[
      ...?d.gate?.fails,
      for (final c in d.gate?.checks ?? const <GateCheckItem>[])
        if (!c.ok && !(d.gate?.fails.contains(c.label) ?? false))
          c.detail == null ? c.label : '${c.label}: ${c.detail}',
    ];

    final captionTitle = Row(
      children: [
        Expanded(child: Text(t.caption, style: theme.textTheme.titleSmall)),
        if (caps.hasBoth)
          SegmentedButton<LangMode>(
            key: const ValueKey('rv-caption-toggle'),
            showSelectedIcon: false,
            style: const ButtonStyle(visualDensity: VisualDensity.compact),
            segments: [
              ButtonSegment(value: LangMode.ar, label: Text(t.langAr)),
              ButtonSegment(value: LangMode.en, label: Text(t.langEn)),
              ButtonSegment(value: LangMode.both, label: Text(t.capBoth)),
            ],
            selected: {cap},
            onSelectionChanged: (s) {
              setState(() => _cap = s.first);
              widget.onCaptionLang?.call(s.first);
            },
          ),
      ],
    );
    final captionBody = caps.isEmpty
        ? Text(t.noCaption, key: const ValueKey('rv-no-caption'))
        : (caps.ar ?? '').isNotEmpty || (caps.en ?? '').isNotEmpty
        ? Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: _captionBlocks(caps, cap, t, theme),
          )
        : PersonText(caps.joined!, key: const ValueKey('rv-caption'));
    final verdict = v.verdict;
    final verdictLine = verdict == null
        ? t.noVerdict
        : '${verdict.sell == null ? '' : '${verdict.sell!.toStringAsFixed(1)}  '}${verdict.verdict.wire}';

    final kids = <Widget>[
      PersonText(
        '${d.pieceId}  ${d.title}',
        key: const ValueKey('rv-title'),
        style: theme.textTheme.titleMedium,
      ),
      const SizedBox(height: StudioSpacing.xs),
      Wrap(
        spacing: StudioSpacing.sm,
        runSpacing: StudioSpacing.xs,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          Text(
            '${p.format(d.format)} · ${t.versionShort(widget.versionNo)} / ${widget.versionTotal}',
            style: theme.textTheme.bodySmall,
          ),
          if (stage != null) StageChip(stage: stage),
          if (d.forAds)
            Chip(label: Text(t.forAds), visualDensity: VisualDensity.compact),
        ],
      ),
      const SizedBox(height: StudioSpacing.md),
      _InfoRow(
        label: t.use,
        value: use == null || use == PieceUse.unknown ? t.noUse : p.use(use),
        tooltip: t.editUse,
        rowKey: 'rv-use',
        onEdit: () => context.push('/library/piece/${d.pieceId}'),
      ),
      _InfoRow(
        label: t.slot,
        value: slot == null ? t.noSlot : slotText(inbox, slot),
        tooltip: t.editSlot,
        rowKey: 'rv-slot',
        onEdit: () {
          final post = d.firstPost;
          context.push(
            post == null
                ? '/library/piece/${d.pieceId}'
                : '/plan/post/${post.id}',
          );
        },
      ),
      if (d.needsHardYes) ...[
        const SizedBox(height: StudioSpacing.sm),
        Text(
          d.hardYesReason == null || d.hardYesReason!.isEmpty
              ? t.hardYes
              : '${t.hardYes}: ${d.hardYesReason}',
          key: const ValueKey('rv-hard-yes'),
          style: theme.textTheme.bodySmall?.copyWith(
            color: StudioColors.warning,
            fontWeight: FontWeight.w600,
          ),
        ),
      ],
      if (d.piece?.paidResult != null) ...[
        const SizedBox(height: StudioSpacing.sm),
        PaidResultStrip(
          pieceId: d.pieceId,
          result: d.piece!.paidResult,
          panel: true,
        ),
      ],
      if (d.piece?.adDecision != null) ...[
        const SizedBox(height: StudioSpacing.xs),
        AdDecisionLine(piece: PaidPiece.fromSummary(d.piece!)),
      ],
      if (d.piece != null) ...[
        const SizedBox(height: StudioSpacing.xs),
        PieceOriginLines(piece: PaidPiece.fromSummary(d.piece!)),
      ],
      const Divider(height: StudioSpacing.xl),
      if (widget.embedded)
        ExpansionTile(
          key: const ValueKey('rv-caption-row'),
          initiallyExpanded: true,
          tilePadding: EdgeInsets.zero,
          title: Text(t.caption, style: theme.textTheme.titleSmall),
          childrenPadding: const EdgeInsets.only(bottom: StudioSpacing.md),
          expandedCrossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (caps.hasBoth) captionTitle,
            const SizedBox(height: StudioSpacing.xs),
            captionBody,
          ],
        )
      else ...[
        captionTitle,
        const SizedBox(height: StudioSpacing.sm),
        captionBody,
      ],
      const Divider(height: StudioSpacing.xl),
      if (widget.embedded)
        ExpansionTile(
          key: const ValueKey('rv-verdict-row'),
          tilePadding: EdgeInsets.zero,
          title: Text(
            '${t.sellJudge}  $verdictLine',
            style: theme.textTheme.titleSmall,
          ),
          children: [VerdictSection(version: v)],
        )
      else
        VerdictSection(version: v),
      if (failing.isNotEmpty) ...[
        const SizedBox(height: StudioSpacing.md),
        Container(
          key: const ValueKey('rv-gate'),
          padding: const EdgeInsets.all(StudioSpacing.md),
          decoration: BoxDecoration(
            color: const Color(0xFFFBE3E0),
            borderRadius: BorderRadius.circular(StudioRadii.md),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                t.gateTitle,
                style: theme.textTheme.labelLarge?.copyWith(
                  color: StudioColors.danger,
                ),
              ),
              for (final f in failing)
                Padding(
                  padding: const EdgeInsets.only(top: StudioSpacing.xs),
                  child: Text(
                    f,
                    style: theme.textTheme.bodyMedium?.copyWith(
                      color: StudioColors.danger,
                    ),
                  ),
                ),
            ],
          ),
        ),
      ],
      const SizedBox(height: StudioSpacing.lg),
      CommentsSection(version: v),
      const SizedBox(height: StudioSpacing.sm),
      Row(
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          Expanded(
            child: TextField(
              key: const ValueKey('rv-comment-field'),
              controller: _comment,
              focusNode: widget.commentFocus,
              minLines: 1,
              maxLines: 4,
              decoration: InputDecoration(hintText: t.addComment),
              onSubmitted: (_) => _send(),
            ),
          ),
          const SizedBox(width: StudioSpacing.sm),
          IconButton.filledTonal(
            key: const ValueKey('rv-comment-send'),
            tooltip: t.commentSend,
            onPressed: _sending ? null : _send,
            icon: const Icon(Icons.send, size: 18),
          ),
        ],
      ),
      const SizedBox(height: StudioSpacing.xl),
    ];
    return widget.embedded
        ? Padding(
            padding: const EdgeInsets.all(StudioSpacing.lg),
            child: Column(
              key: const ValueKey('rv-decision'),
              crossAxisAlignment: CrossAxisAlignment.start,
              children: kids,
            ),
          )
        : ListView(
            key: const ValueKey('rv-decision'),
            padding: const EdgeInsets.all(StudioSpacing.lg),
            children: kids,
          );
  }

  List<Widget> _captionBlocks(
    CaptionParts caps,
    LangMode cap,
    ReviewWsStrings t,
    ThemeData theme,
  ) {
    Widget block(String label, String text, String key) => Padding(
      padding: const EdgeInsets.only(bottom: StudioSpacing.sm),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(label, style: theme.textTheme.labelSmall),
          PersonText(text, key: ValueKey(key)),
        ],
      ),
    );
    return [
      if ((caps.ar ?? '').isNotEmpty && cap != LangMode.en)
        block(t.langAr, caps.ar!, 'rv-caption-ar'),
      if ((caps.en ?? '').isNotEmpty && cap != LangMode.ar)
        block(t.langEn, caps.en!, 'rv-caption-en'),
    ];
  }
}

class _InfoRow extends StatelessWidget {
  const _InfoRow({
    required this.label,
    required this.value,
    required this.tooltip,
    required this.rowKey,
    required this.onEdit,
  });

  final String label;
  final String value;
  final String tooltip;
  final String rowKey;
  final VoidCallback onEdit;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Row(
      key: ValueKey(rowKey),
      children: [
        SizedBox(
          width: 64,
          child: Text(label, style: theme.textTheme.bodySmall),
        ),
        Expanded(child: Text(value, style: theme.textTheme.bodyMedium)),
        IconButton(
          key: ValueKey('$rowKey-edit'),
          tooltip: tooltip,
          visualDensity: VisualDensity.compact,
          icon: const Icon(Icons.edit_outlined, size: 18),
          onPressed: onEdit,
        ),
      ],
    );
  }
}

/// Approve, Send back, Reject and Skip. Each shows only when the server listed
/// the action on the version (Reject also needs the founder); the letter on
/// each is its key.
class ReviewActionBar extends StatelessWidget {
  const ReviewActionBar({
    super.key,
    required this.version,
    required this.busy,
    required this.canReject,
    required this.onApprove,
    required this.onSendBack,
    required this.onReject,
    required this.onSkip,
    this.sticky = false,
  });

  final PieceVersion version;
  final bool busy;
  final bool canReject;
  final VoidCallback onApprove;
  final VoidCallback onSendBack;
  final VoidCallback onReject;
  final VoidCallback onSkip;

  /// Phone: only Approve and Send back, on a bar fixed under the page.
  final bool sticky;

  @override
  Widget build(BuildContext context) {
    final t = ReviewWsStrings.of(context);
    final canApprove = can(version, 'approve');
    final canFix = can(version, 'fix');
    final buttons = <Widget>[
      if (canApprove)
        FilledButton.icon(
          key: const ValueKey('rv-approve'),
          onPressed: busy ? null : onApprove,
          icon: const Icon(Icons.check),
          label: Text(sticky ? t.approve : '${t.approve}  A'),
        ),
      if (canFix)
        OutlinedButton.icon(
          key: const ValueKey('rv-fix'),
          onPressed: busy ? null : onSendBack,
          icon: const Icon(Icons.undo),
          label: Text(sticky ? t.sendBack : '${t.sendBack}  F'),
        ),
      if (!sticky && canReject)
        OutlinedButton.icon(
          key: const ValueKey('rv-reject'),
          onPressed: busy ? null : onReject,
          style: OutlinedButton.styleFrom(foregroundColor: StudioColors.danger),
          icon: const Icon(Icons.block, size: 18),
          label: Text('${t.reject}  X'),
        ),
      if (!sticky)
        TextButton(
          key: const ValueKey('rv-skip'),
          onPressed: busy ? null : onSkip,
          child: Text('${t.skip}  S'),
        ),
    ];
    return Container(
      decoration: const BoxDecoration(
        color: Colors.white,
        border: Border(top: BorderSide(color: StudioColors.border)),
      ),
      padding: const EdgeInsets.symmetric(
        horizontal: StudioSpacing.lg,
        vertical: StudioSpacing.md,
      ),
      child: SafeArea(
        top: false,
        child: Wrap(
          key: const ValueKey('rv-actions'),
          spacing: StudioSpacing.sm,
          runSpacing: StudioSpacing.sm,
          children: buttons,
        ),
      ),
    );
  }
}
