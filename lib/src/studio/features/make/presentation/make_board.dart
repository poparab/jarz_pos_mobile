import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/l10n/studio_strings.dart';
import '../../../core/router/studio_screen.dart';
import '../../../core/theme/studio_tokens.dart';
import '../../../data/models/studio_enums.dart';
import '../../../data/models/studio_models.dart';
import '../../../shared/layout/studio_layout.dart';
import '../../../shared/studio_async_view.dart';
import '../../../shared/studio_chips.dart';
import '../../pieces/pieces_strings.dart';
import '../../../core/theme/studio_theme.dart';
import '../../../shared/media/studio_media_widgets.dart';
import '../../paid_cycle/paid_cycle_data.dart' show PaidPiece;
import '../../paid_cycle/presentation/ad_decision_widgets.dart'
    show AliEditBadge;
import '../../pieces/presentation/piece_panel_parts.dart' show UseChip;
import '../../pieces/presentation/piece_widgets.dart';
import '../../pieces/state/piece_filters.dart';
import '../make_strings.dart';
import '../state/make_state.dart';

const double _minColumnWidth = 250;

/// A piece as a card of the Board or the List: the shared card plus its Use
/// chip, outlined when its panel is open.
class MakePieceCard extends StatelessWidget {
  const MakePieceCard({
    super.key,
    required this.piece,
    required this.selected,
    required this.onOpen,
    this.compact = false,
  });

  final PieceSummary piece;
  final bool selected;
  final VoidCallback onOpen;

  /// The kanban card of a wide board column: small thumbnail, title, id and
  /// format, the Use chip, the edit badge and the waiting text.
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final card = compact
        ? _CompactPieceCard(piece: piece, onOpen: onOpen)
        : PieceCard(
      piece: piece,
      onTap: onOpen,
      extra: piece.use == null || piece.use == PieceUse.unknown
          ? null
          : Align(
              alignment: AlignmentDirectional.centerStart,
              child: UseChip(use: piece.use!),
            ),
    );
    return DecoratedBox(
      key: ValueKey('make-card-${piece.id}'),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(StudioRadii.md),
        border: selected
            ? Border.all(color: StudioColors.berryPink, width: 2)
            : null,
      ),
      child: card,
    );
  }
}

class _CompactPieceCard extends StatelessWidget {
  const _CompactPieceCard({required this.piece, required this.onOpen});

  final PieceSummary piece;
  final VoidCallback onOpen;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    final s = PiecesStrings.of(context);
    final waiting = waitingText(context, piece);
    return Card(
      margin: const EdgeInsets.only(bottom: StudioSpacing.sm),
      child: InkWell(
        key: ValueKey('piece-card-${piece.id}'),
        borderRadius: BorderRadius.circular(StudioRadii.md),
        onTap: onOpen,
        child: Padding(
          padding: const EdgeInsets.all(StudioSpacing.sm),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              StudioThumb(
                media: piece.picture ?? piece.currentVersion?.thumb,
                width: 40,
                height: 50,
                radius: BorderRadius.circular(StudioRadii.sm),
              ),
              const SizedBox(width: StudioSpacing.sm),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      pieceTitle(context, piece),
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: textTheme.titleSmall,
                    ),
                    const SizedBox(height: StudioSpacing.xs),
                    Text(
                      '${piece.legacyId ?? piece.id} \u00b7 ${s.format(piece.format)}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: StudioTextStyles.caption,
                    ),
                    if (piece.use != null && piece.use != PieceUse.unknown)
                      Padding(
                        padding: const EdgeInsets.only(top: StudioSpacing.xs),
                        child: UseChip(use: piece.use!),
                      ),
                    if (waiting != null)
                      Padding(
                        padding: const EdgeInsets.only(top: StudioSpacing.xs),
                        child: Text(
                          waiting,
                          key: ValueKey('piece-waiting-${piece.id}'),
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: textTheme.bodySmall?.copyWith(
                            color: StudioColors.warning,
                          ),
                        ),
                      ),
                    if (piece.adDecision?.decision == AdDecision.editAsked)
                      Padding(
                        padding: const EdgeInsets.only(top: StudioSpacing.xs),
                        child: AliEditBadge(
                          piece: PaidPiece.fromSummary(piece),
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

/// The Board: Idea, Script, To shoot, To edit. Four columns on a wide window
/// (sideways scroll when they would get too narrow), one stage at a time with
/// chips on a phone. A card opens the piece panel.
class MakeBoard extends ConsumerStatefulWidget {
  const MakeBoard({super.key, required this.selectedId, required this.onOpen});

  final String? selectedId;
  final void Function(String id) onOpen;

  @override
  ConsumerState<MakeBoard> createState() => _MakeBoardState();
}

class _MakeBoardState extends ConsumerState<MakeBoard> {
  int _current = 0;

  @override
  Widget build(BuildContext context) {
    final t = StudioStrings.of(context);
    final copy = t.screen(StudioScreen.pieces);
    final board = ref.watch(makeBoardProvider);
    final use = ref.watch(makeUseProvider);

    return StudioAsyncView<PieceBoard>(
      value: board,
      onRetry: () => ref.invalidate(makeBoardProvider),
      isEmpty: (b) => b.total == 0,
      empty: StudioEmptyConfig(
        purpose: copy.purpose,
        firstStep: copy.firstStep,
      ),
      builder: (context, b) {
        final cols = [
          for (final s in makeStages)
            b.columns.firstWhere(
              (c) => c.stage == s,
              orElse: () => BoardColumn(stage: s, count: 0, items: const []),
            ),
        ];
        Widget column(BoardColumn c, {required bool header}) => _MakeColumn(
          key: ValueKey('make-column-${c.stage.wire}'),
          column: c,
          use: use,
          showHeader: header,
          selectedId: widget.selectedId,
          onOpen: widget.onOpen,
          compact: context.isWideScreen,
        );

        if (context.isWideScreen) {
          return LayoutBuilder(
            builder: (context, box) {
              final inner = box.maxWidth - 2 * StudioSpacing.gutter;
              final gaps = StudioSpacing.md * (cols.length - 1);
              final fits = (inner - gaps) / cols.length >= _minColumnWidth;
              if (fits) {
                return Padding(
                  key: const ValueKey('make-board-wide'),
                  padding: const EdgeInsets.all(StudioSpacing.gutter),
                  child: Row(
                    children: [
                      for (final (i, c) in cols.indexed) ...[
                        if (i > 0) const SizedBox(width: StudioSpacing.md),
                        Expanded(child: column(c, header: true)),
                      ],
                    ],
                  ),
                );
              }
              return ListView(
                key: const ValueKey('make-board-wide'),
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.all(StudioSpacing.gutter),
                children: [
                  for (final c in cols)
                    SizedBox(
                      width: _minColumnWidth,
                      child: Padding(
                        padding: const EdgeInsetsDirectional.only(
                          end: StudioSpacing.md,
                        ),
                        child: column(c, header: true),
                      ),
                    ),
                ],
              );
            },
          );
        }

        final i = _current.clamp(0, cols.length - 1);
        return Column(
          children: [
            SizedBox(
              height: 48,
              child: SingleChildScrollView(
                key: const ValueKey('make-board-tabs'),
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.symmetric(
                  horizontal: StudioSpacing.gutter,
                ),
                child: Row(
                  children: [
                    for (final (n, c) in cols.indexed)
                      Padding(
                        padding: const EdgeInsetsDirectional.only(
                          end: StudioSpacing.sm,
                        ),
                        child: StudioChoiceChip(
                          key: ValueKey('make-tab-${c.stage.wire}'),
                          label: Text(
                            '${stageName(context, c.stage)} ${_countOf(c, use)}',
                          ),
                          selected: n == i,
                          onSelected: (_) => setState(() => _current = n),
                        ),
                      ),
                  ],
                ),
              ),
            ),
            Expanded(child: column(cols[i], header: false)),
          ],
        );
      },
    );
  }
}

/// The count a column shows: the server's, or while Use narrows the column,
/// what is loaded and passes (with a plus when more can load).
String _countOf(BoardColumn c, MakeUse use) {
  if (use == MakeUse.all) return '${c.count}';
  final n = c.items.where((p) => matchesUse(p.use, use)).length;
  return c.next != null ? '$n+' : '$n';
}

class _MakeColumn extends ConsumerStatefulWidget {
  const _MakeColumn({
    super.key,
    required this.column,
    required this.use,
    required this.showHeader,
    required this.selectedId,
    required this.onOpen,
    this.compact = false,
  });

  final bool compact;
  final BoardColumn column;
  final MakeUse use;
  final bool showHeader;
  final String? selectedId;
  final void Function(String id) onOpen;

  @override
  ConsumerState<_MakeColumn> createState() => _MakeColumnState();
}

class _MakeColumnState extends ConsumerState<_MakeColumn> {
  final _more = <PieceSummary>[];
  String? _next;
  bool _usedNext = false;
  bool _loading = false;

  String? get _cursor => _usedNext ? _next : widget.column.next;

  @override
  void didUpdateWidget(_MakeColumn old) {
    super.didUpdateWidget(old);
    // The board was read again: forget the extra pages fetched on top of it.
    if (!identical(old.column.items, widget.column.items)) {
      _more.clear();
      _usedNext = false;
      _next = null;
    }
  }

  Future<void> _loadMore() async {
    final cursor = _cursor;
    if (cursor == null || _loading) return;
    setState(() => _loading = true);
    try {
      final f = ref.read(pieceFiltersProvider);
      final page = await ref
          .read(makeRepositoryProvider)
          .list(
            stage: widget.column.stage.wire,
            assignee: f.assignee,
            format: f.format,
            q: f.q.isEmpty ? null : f.q,
            situation: f.situation,
            batch: f.batch,
            week: f.week,
            verdict: f.verdict,
            route: f.route,
            readyForAds: f.readyForAds,
            needsVerdict: f.needsVerdict,
            sort: f.sort,
            after: cursor,
          );
      if (!mounted) return;
      setState(() {
        _more.addAll(page.items);
        _next = page.next;
        _usedNext = true;
      });
    } catch (e) {
      if (mounted) showSnack(context, PiecesStrings.of(context).error(e));
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = MakeStrings.of(context);
    final c = widget.column;
    final shown = [
      for (final p in [
        ...c.items,
        ..._more.where((m) => !c.items.any((x) => x.id == m.id)),
      ])
        if (matchesUse(p.use, widget.use)) p,
    ];
    final textTheme = Theme.of(context).textTheme;
    final label = stageName(context, c.stage);
    final count = widget.use == MakeUse.all
        ? '${c.count}'
        : (_cursor != null ? '${shown.length}+' : '${shown.length}');
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (widget.showHeader)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: StudioSpacing.sm),
            child: Text(
              '$label  $count',
              key: ValueKey('make-header-${c.stage.wire}'),
              style: textTheme.titleSmall,
            ),
          ),
        Expanded(
          child: shown.isEmpty && _cursor == null
              ? Center(
                  child: Text(
                    t.nothingHere,
                    key: ValueKey('make-empty-${c.stage.wire}'),
                    style: textTheme.bodySmall,
                  ),
                )
              : ListView(
                  padding: const EdgeInsets.fromLTRB(
                    StudioSpacing.xs,
                    StudioSpacing.sm,
                    StudioSpacing.xs,
                    StudioSpacing.xl,
                  ),
                  children: [
                    for (final p in shown)
                      MakePieceCard(
                        piece: p,
                        selected: p.id == widget.selectedId,
                        compact: widget.compact,
                        onOpen: () => widget.onOpen(p.id),
                      ),
                    if (_cursor != null)
                      Center(
                        child: TextButton(
                          key: ValueKey('make-more-${c.stage.wire}'),
                          onPressed: _loading ? null : _loadMore,
                          child: Text(t.showMore),
                        ),
                      ),
                  ],
                ),
        ),
      ],
    );
  }
}
