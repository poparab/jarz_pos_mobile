import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/theme/studio_theme.dart';
import '../../../core/theme/studio_tokens.dart';
import '../../../data/models/studio_enums.dart';
import '../../../data/models/studio_models.dart';
import '../../../shared/media/studio_media_widgets.dart';
import '../../../shared/share/studio_share.dart';
import '../../calendar/state/cairo_format.dart';
import '../../calendar/state/cairo_time.dart';
import '../../calendar/state/calendar_state.dart';
import '../../paid_cycle/paid_cycle_data.dart' show PaidPiece;
import '../../paid_cycle/presentation/ad_decision_widgets.dart';
import '../../paid_cycle/presentation/paid_result_strip.dart';
import '../../pieces/pieces_strings.dart';
import '../../pieces/presentation/piece_panel.dart' show UseChip;
import '../../pieces/presentation/piece_widgets.dart';
import '../library_data.dart';
import '../library_strings.dart';

/// One Library piece: thumbnail, PC id and plain title, format, the Use chip,
/// a small badge for every usage flag it carries, and the sell score.
/// [forAds] adds the flavour, the language and a Share button (the "For ads"
/// view), which read the piece's current version.
class LibraryCard extends ConsumerWidget {
  const LibraryCard({
    super.key,
    required this.row,
    required this.selected,
    required this.onOpen,
    this.forAds = false,
    this.grid = false,
  });

  final LibraryRow row;
  final bool selected;
  final VoidCallback onOpen;
  final bool forAds;

  /// One cell of the card grid: 4:5 thumbnail on top, details under it.
  final bool grid;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final piece = row.piece;
    final s = PiecesStrings.of(context);
    final t = LibraryStrings.of(context);
    final textTheme = Theme.of(context).textTheme;
    final verdict = piece.verdict;
    final sell = verdict?.sell;
    final waiting = waitingText(context, piece);
    final versionId = piece.currentVersion?.id;
    final version = forAds && versionId != null
        ? ref.watch(libraryCardVersionProvider(versionId)).valueOrNull
        : null;
    final langs = version?.langs;
    final details = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          '${piece.id}  ${pieceTitle(context, piece)}',
          key: ValueKey('library-title-${piece.id}'),
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          style: textTheme.titleSmall,
        ),
        const SizedBox(height: StudioSpacing.xs),
        Wrap(
          spacing: StudioSpacing.sm,
          runSpacing: StudioSpacing.xs,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            Text(
              s.format(piece.format),
              key: ValueKey('library-format-${piece.id}'),
              style: StudioTextStyles.caption,
            ),
            if (piece.use != null && piece.use != PieceUse.unknown)
              UseChip(use: piece.use!),
            if (forAds && piece.flavours.isNotEmpty)
              Text(
                piece.flavours.map((f) => f.name).join(', '),
                key: ValueKey('library-flavour-${piece.id}'),
                style: StudioTextStyles.caption,
              ),
            if (forAds && langs != null)
              _Badge(
                key: ValueKey('library-lang-${piece.id}'),
                label: switch (langs) {
                  'ar' => 'AR',
                  'en' => 'EN',
                  _ => 'AR + EN',
                },
              ),
          ],
        ),
        const SizedBox(height: StudioSpacing.xs),
        FlagBadges(row: row),
        if (piece.paidResult != null)
          Padding(
            padding: const EdgeInsets.only(top: StudioSpacing.xs),
            child: PaidResultStrip(pieceId: piece.id, result: piece.paidResult),
          ),
        if (piece.adDecision != null)
          Padding(
            padding: const EdgeInsets.only(top: StudioSpacing.xs),
            child: AdDecisionLine(piece: PaidPiece.fromSummary(piece)),
          ),
        if (forAds)
          Padding(
            padding: const EdgeInsets.only(top: StudioSpacing.xs),
            child: AdDecisionBar(
              piece: PaidPiece.fromSummary(piece),
              onDone: () => ref.invalidate(libraryListProvider),
            ),
          ),
        if (sell != null || verdict != null)
          Padding(
            padding: const EdgeInsets.only(top: StudioSpacing.xs),
            child: Text(
              [
                if (verdict != null && verdict.label != VerdictLabel.unknown)
                  verdict.label.wire,
                if (sell != null) t.sell(sell.toStringAsFixed(1)),
              ].join(' · '),
              key: ValueKey('library-sell-${piece.id}'),
              style: textTheme.bodySmall,
            ),
          ),
        if (waiting != null)
          Padding(
            padding: const EdgeInsets.only(top: StudioSpacing.xs),
            child: Text(
              waiting,
              style: textTheme.bodySmall?.copyWith(color: StudioColors.warning),
            ),
          ),
      ],
    );
    final shareButton = forAds && version != null
        ? StudioShareButton(
            key: ValueKey('library-share-${piece.id}'),
            items: versionShareItems(version),
            compact: true,
          )
        : null;
    final Widget body;
    if (grid) {
      body = Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          AspectRatio(
            aspectRatio: 4 / 5,
            child: StudioThumb(
              media: piece.picture ?? piece.currentVersion?.thumb,
              width: double.infinity,
              height: double.infinity,
              radius: BorderRadius.circular(StudioRadii.sm),
            ),
          ),
          const SizedBox(height: StudioSpacing.sm),
          details,
          if (shareButton != null)
            Align(
              alignment: AlignmentDirectional.centerEnd,
              child: shareButton,
            ),
        ],
      );
    } else {
      body = Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          StudioThumb(
            media: piece.picture ?? piece.currentVersion?.thumb,
            width: 56,
            height: 70,
            radius: BorderRadius.circular(StudioRadii.sm),
          ),
          const SizedBox(width: StudioSpacing.md),
          Expanded(child: details),
          if (shareButton != null)
            Padding(
              padding: const EdgeInsetsDirectional.only(
                start: StudioSpacing.sm,
              ),
              child: shareButton,
            ),
        ],
      );
    }
    return DecoratedBox(
      key: ValueKey('library-card-${piece.id}'),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(StudioRadii.md),
        border: selected
            ? Border.all(color: StudioColors.berryPink, width: 2)
            : null,
      ),
      child: Card(
        margin: grid
            ? EdgeInsets.zero
            : const EdgeInsets.only(bottom: StudioSpacing.sm),
        child: InkWell(
          key: ValueKey('library-open-${piece.id}'),
          borderRadius: BorderRadius.circular(StudioRadii.md),
          onTap: onOpen,
          child: Padding(
            padding: EdgeInsets.all(grid ? StudioSpacing.sm : StudioSpacing.md),
            child: body,
          ),
        ),
      ),
    );
  }
}

/// A small read-only pill.
class _Badge extends StatelessWidget {
  const _Badge({super.key, required this.label, this.strong = false});

  final String label;
  final bool strong;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(
      horizontal: StudioSpacing.sm,
      vertical: 2,
    ),
    decoration: BoxDecoration(
      color: strong ? StudioColors.berryPink : StudioColors.softBlush,
      borderRadius: BorderRadius.circular(StudioRadii.pill),
    ),
    child: Text(
      label,
      style: StudioTextStyles.caption.copyWith(
        color: strong ? Colors.white : StudioColors.deepPlum,
      ),
    ),
  );
}

/// The usage flags of one row as pills: "Posted 3 Dec", "Scheduled",
/// "In ads now", "Ran before", "Ready since 2 Dec", "Not used for 21 days".
/// A piece can carry several.
class FlagBadges extends ConsumerWidget {
  const FlagBadges({super.key, required this.row});

  final LibraryRow row;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = LibraryStrings.of(context);
    final id = row.piece.id;
    final f = row.usageFlags;
    final ar = t.ar;
    String? day(String? iso) {
      final d = CairoTime.parse(iso);
      return d == null ? null : CairoFormat.dayMonth(d, ar);
    }

    int? days() {
      final since = CairoTime.parse(row.unusedSince);
      if (since == null) return null;
      final today = ref.read(calendarTodayProvider);
      return today.difference(since).inDays.clamp(0, 100000);
    }

    Widget b(String key, String label, {bool strong = false}) => _Badge(
      key: ValueKey('library-flag-$id-$key'),
      label: label,
      strong: strong,
    );

    return Wrap(
      spacing: StudioSpacing.xs,
      runSpacing: StudioSpacing.xs,
      children: [
        if (f.posted) b('posted', t.postedOn(day(row.postedAt))),
        if (f.scheduled) b('scheduled', t.scheduledBadge),
        if (f.inAds) b('in_ads', t.inAdsNow, strong: true),
        if (f.ranBefore) b('ran_before', t.ranBeforeBadge),
        if (f.ready) b('ready', t.readySince(day(row.unusedSince))),
        if (f.notUsed) b('not_used', t.notUsedDays(days())),
      ],
    );
  }
}
