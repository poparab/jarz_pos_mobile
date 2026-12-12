import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/theme/studio_tokens.dart';
import '../../data/models/studio_enums.dart';
import '../../data/models/studio_models.dart';
import '../../shared/media/studio_media_widgets.dart';
import '../../shared/person_text.dart';
import '../inbox/presentation/inbox_strings.dart';
import '../inbox/presentation/ui_helpers.dart';
import '../inbox/state/inbox_state.dart';
import '../paid_cycle/presentation/paid_result_strip.dart';
import '../pieces/pieces_strings.dart';
import 'review_ws_data.dart';
import 'review_ws_strings.dart';

/// The queue chips: To approve, Decisions, Ideas, Rate, each with its count.
/// Rate is counted on its own and never feeds the "waiting for you" badge.
class ReviewQueueChips extends StatelessWidget {
  const ReviewQueueChips({
    super.key,
    required this.queues,
    required this.selected,
    required this.counts,
    required this.onSelect,
  });

  final List<ReviewQueueKey> queues;
  final ReviewQueueKey selected;
  final ReviewCounts? counts;
  final ValueChanged<ReviewQueueKey> onSelect;

  int? _count(ReviewQueueKey q) => switch (q) {
    ReviewQueueKey.approve => counts?.approve,
    ReviewQueueKey.decisions => counts?.decisions,
    ReviewQueueKey.ideas => counts?.ideas,
    ReviewQueueKey.rate => counts?.rate,
    ReviewQueueKey.unknown => null,
  };

  @override
  Widget build(BuildContext context) {
    final t = ReviewWsStrings.of(context);
    return Wrap(
      spacing: StudioSpacing.sm,
      runSpacing: StudioSpacing.xs,
      children: [
        for (final q in queues)
          ChoiceChip(
            key: ValueKey('rq-chip-${q.wire}'),
            selected: q == selected,
            visualDensity: VisualDensity.compact,
            label: Text(
              _count(q) == null
                  ? t.queueName(q)
                  : '${t.queueName(q)} ${_count(q)}',
            ),
            onSelected: (_) => onSelect(q),
          ),
      ],
    );
  }
}

/// Rate backlog controls: the Parked filter with its count, what I already
/// rated, and the order.
class RateFilters extends StatelessWidget {
  const RateFilters({
    super.key,
    required this.args,
    required this.parkedCount,
    required this.onChanged,
  });

  final ReviewQueueArgs args;
  final int? parkedCount;
  final ValueChanged<ReviewQueueArgs> onChanged;

  @override
  Widget build(BuildContext context) {
    final t = ReviewWsStrings.of(context);
    final sorts = <(String?, String)>[
      (null, t.sortDefault),
      ('newest', t.sortNewest),
      ('oldest', t.sortOldest),
      ('lowest_rated_first', t.sortLowest),
    ];
    return Wrap(
      spacing: StudioSpacing.sm,
      runSpacing: StudioSpacing.xs,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        FilterChip(
          key: const ValueKey('rate-parked'),
          visualDensity: VisualDensity.compact,
          selected: args.parked,
          label: Text(
            parkedCount == null ? t.parkedFilter : t.parkedCount(parkedCount!),
          ),
          onSelected: (v) => onChanged(args.copyWith(parked: v)),
        ),
        FilterChip(
          key: const ValueKey('rate-mine'),
          visualDensity: VisualDensity.compact,
          selected: args.ratedByMe,
          label: Text(t.ratedByMe),
          onSelected: (v) => onChanged(args.copyWith(ratedByMe: v)),
        ),
        DropdownButton<String?>(
          key: const ValueKey('rate-sort'),
          value: args.sort,
          isDense: true,
          underline: const SizedBox.shrink(),
          items: [
            for (final s in sorts)
              DropdownMenuItem(value: s.$1, child: Text(s.$2)),
          ],
          onChanged: (v) => onChanged(
            v == null ? args.copyWith(clearSort: true) : args.copyWith(sort: v),
          ),
        ),
      ],
    );
  }
}

/// A Paid only piece: the server flags it (`for_ads`); the piece's own `use`
/// is the fallback, so the group never depends on one of the two being sent.
bool reviewRowForAds(ReviewRow r) =>
    r.forAds || r.piece?.use == PieceUse.paidOnly;

/// The queue column: rows, grouped under "For ads" when a row is paid only.
class ReviewQueueList extends ConsumerWidget {
  const ReviewQueueList({
    super.key,
    required this.rows,
    required this.selectedId,
    required this.onOpen,
    required this.emptyChild,
    this.capped = false,
  });

  final List<ReviewRow> rows;
  final String? selectedId;
  final ValueChanged<ReviewRow> onOpen;
  final Widget emptyChild;
  final bool capped;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (rows.isEmpty) return emptyChild;
    final t = ReviewWsStrings.of(context);
    final now = ref.watch(studioNowProvider)();
    final children = <Widget>[];
    // Dated rows first, then one "For ads (no date)" group: a paid only piece
    // has no post, so it never belongs between two posting days.
    final dated = [
      for (final r in rows)
        if (!reviewRowForAds(r)) r,
    ];
    final ads = [
      for (final r in rows)
        if (reviewRowForAds(r)) r,
    ];
    Widget row(ReviewRow r) => ReviewQueueRow(
      row: r,
      selected: r.id == selectedId,
      now: now,
      onTap: () => onOpen(r),
    );
    children.addAll(dated.map(row));
    if (ads.isNotEmpty) {
      children.add(
        Padding(
          key: const ValueKey('rq-group-ads'),
          padding: const EdgeInsets.fromLTRB(
            StudioSpacing.md,
            StudioSpacing.md,
            StudioSpacing.md,
            StudioSpacing.xs,
          ),
          child: Text(
            t.forAdsGroup,
            style: Theme.of(context).textTheme.titleSmall,
          ),
        ),
      );
      children.addAll(ads.map(row));
    }
    if (capped) {
      children.add(
        Padding(
          padding: const EdgeInsets.all(StudioSpacing.md),
          child: Text(t.capNote, style: Theme.of(context).textTheme.bodySmall),
        ),
      );
    }
    return ListView(
      key: const ValueKey('rq-list'),
      padding: const EdgeInsets.only(bottom: StudioSpacing.lg),
      children: children,
    );
  }
}

class ReviewQueueRow extends StatelessWidget {
  const ReviewQueueRow({
    super.key,
    required this.row,
    required this.selected,
    required this.now,
    required this.onTap,
  });

  final ReviewRow row;
  final bool selected;
  final DateTime now;
  final VoidCallback onTap;

  StudioMedia? get _thumb =>
      row.version?.thumb ?? row.piece?.picture ?? row.asset?.media;

  @override
  Widget build(BuildContext context) {
    final t = ReviewWsStrings.of(context);
    final p = PiecesStrings.of(context);
    final theme = Theme.of(context);
    final piece = row.piece;
    final version = row.version;
    final wait = waitedText(InboxStrings.of(context), row.waitingSince, now);
    final meta = [
      if (version != null) t.versionShort(version.versionNo),
      if (piece != null && piece.format != PieceFormat.unknown)
        p.format(piece.format),
      if (piece != null && piece.flavours.isNotEmpty) piece.flavours.first.name,
    ].join(' · ');
    final use = piece?.use;
    final lane = piece?.useLane;
    return Material(
      color: selected ? StudioColors.blushPale : Colors.transparent,
      child: InkWell(
        key: ValueKey('rq-${row.id}'),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(
            horizontal: StudioSpacing.md,
            vertical: StudioSpacing.sm,
          ),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (row.kind == ReviewKind.version ||
                  row.kind == ReviewKind.asset) ...[
                SizedBox(
                  width: 48,
                  height: 60,
                  child: StudioThumb(media: _thumb),
                ),
                const SizedBox(width: StudioSpacing.md),
              ],
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    PersonText(
                      '${piece?.id ?? ''}${piece == null ? '' : '  '}${row.title}',
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.titleSmall,
                    ),
                    if (meta.isNotEmpty)
                      Text(meta, style: theme.textTheme.bodySmall),
                    const SizedBox(height: 2),
                    Wrap(
                      spacing: StudioSpacing.xs,
                      runSpacing: 2,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        if (row.sell != null)
                          Text(
                            t.sell(row.sell!.toStringAsFixed(1)),
                            style: theme.textTheme.labelSmall,
                          ),
                        if (use != null && use != PieceUse.unknown)
                          _UseChip(
                            label: reviewRowForAds(row) || lane == UseLane.paid
                                ? t.forAds
                                : p.use(use),
                            paid:
                                reviewRowForAds(row) || lane != UseLane.organic,
                          ),
                        if (wait.isNotEmpty)
                          Text(
                            t.waited(wait),
                            style: theme.textTheme.labelSmall,
                          ),
                      ],
                    ),
                    if (piece?.paidResult != null)
                      Padding(
                        padding: const EdgeInsets.only(top: 2),
                        child: PaidResultStrip(
                          pieceId: piece!.id,
                          result: piece.paidResult,
                        ),
                      ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _UseChip extends StatelessWidget {
  const _UseChip({required this.label, required this.paid});
  final String label;
  final bool paid;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
    decoration: BoxDecoration(
      color: paid ? StudioColors.blushPale : const Color(0xFFEFEDF3),
      borderRadius: BorderRadius.circular(6),
    ),
    child: Text(label, style: Theme.of(context).textTheme.labelSmall),
  );
}
