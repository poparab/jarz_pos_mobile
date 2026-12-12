import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/roles/studio_role.dart';
import '../../../core/router/studio_screen.dart';
import '../../../core/theme/studio_tokens.dart';
import '../../../shared/layout/studio_layout.dart';
import '../../../shared/layout/tab_workspace.dart';
import '../../../data/models/studio_models.dart';
import '../../../shared/studio_async_view.dart';
import '../../../shared/studio_toast.dart';
import '../../../shared/view_edit_scaffold.dart';
import '../../paid_cycle/paid_cycle_strings.dart';
import '../../paid_cycle/presentation/winning_pane.dart';
import '../../pieces/presentation/piece_panel.dart';
import '../../session/state/studio_session_notifier.dart';
import '../library_data.dart';
import '../library_query.dart';
import '../library_strings.dart';
import 'library_card.dart';
import 'library_toolbar.dart';

/// The Library tab (spec 3.5): every finished piece with its usage chips, and
/// "For ads" (`/library?view=ads`), the one list of creatives that can go to
/// ads. [params] are the address's query parameters: the list on screen is
/// always the list in the link. The lead (Ali) lands on "For ads".
class LibraryScreen extends ConsumerWidget {
  const LibraryScreen({super.key, required this.params, this.selectedId});

  final Map<String, String> params;

  /// The piece open in the panel (`/library/piece/:id`).
  final String? selectedId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = LibraryStrings.of(context);
    final role = ref.watch(studioSessionProvider).valueOrNull?.primaryRole;
    final query = LibraryQuery.fromParams(
      params,
      defaultAds: role == StudioRole.lead,
    );
    final host = PanelHost(
      closePath: query.toLocation(),
      addVersionPath: (id) => '/make/piece/$id/add-version',
      versionPath: (id) => '/library/v/$id',
      onChanged: () => ref.invalidate(libraryListProvider),
    );
    final width = MediaQuery.sizeOf(context).width;

    final workspace = TabWorkspace(
      selectedId: selectedId,
      detailPath: (id) => query.toLocation(pieceId: id),
      detailWidth: width >= 1440 ? 600 : (width >= 1200 ? 520 : 440),
      listBuilder: (context, selected, open) =>
          LibraryList(query: query, selectedId: selected, onOpen: open),
      detailBuilder: (context, id) => PiecePanel(pieceId: id, host: host),
    );

    // A phone with a piece open: the piece is the whole page.
    if (!context.isWideScreen && selectedId != null) {
      return Scaffold(body: SafeArea(child: workspace));
    }

    final winning = query.view == LibraryView.winning;
    final loaded = winning
        ? null
        : ref.watch(libraryListProvider(query)).valueOrNull;
    final counts = loaded?.counts;
    return ViewEditScaffold(
      contentWidth: StudioContentWidth.full,
      title: t.title,
      rootTab: true,
      screen: StudioScreen.pieces,
      showLanguageSwitch: true,
      actions: [
        IconButton(
          key: const ValueKey('library-copy-link'),
          tooltip: t.copyLink,
          icon: const Icon(Icons.copy),
          onPressed: () async {
            final url = libraryShareUrl(query.toLocation(pieceId: selectedId));
            await Clipboard.setData(ClipboardData(text: url));
            showStudioToast(t.linkCopied);
          },
        ),
      ],
      body: Column(
        children: [
          LibraryToolbar(query: query, selectedId: selectedId, counts: counts),
          Expanded(child: workspace),
        ],
      ),
    );
  }
}

/// Cards a column should hold: one on a phone-width list (under 600 px), else
/// as many as fit at about 230 px each, never fewer than 2 or more than 6.
int libraryGridColumns(double width) {
  if (width < 600 - 2 * StudioSpacing.gutter) return 1;
  const gap = StudioSpacing.md;
  return ((width + gap) / (230 + gap)).floor().clamp(2, 6);
}

/// Cards laid out in equal-height rows of [columns].
class LibraryCardGrid extends StatelessWidget {
  const LibraryCardGrid({
    super.key,
    required this.columns,
    required this.children,
  });

  final int columns;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    const gap = StudioSpacing.md;
    final rows = <Widget>[];
    for (var i = 0; i < children.length; i += columns) {
      rows.add(
        Padding(
          padding: const EdgeInsets.only(bottom: gap),
          child: IntrinsicHeight(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (var j = 0; j < columns; j++) ...[
                  if (j > 0) const SizedBox(width: gap),
                  Expanded(
                    child: i + j < children.length
                        ? children[i + j]
                        : const SizedBox.shrink(),
                  ),
                ],
              ],
            ),
          ),
        ),
      );
    }
    return Column(children: rows);
  }
}

/// The list column: cards for "All pieces", four groups for "For ads".
class LibraryList extends ConsumerWidget {
  const LibraryList({
    super.key,
    required this.query,
    required this.selectedId,
    required this.onOpen,
  });

  final LibraryQuery query;
  final String? selectedId;
  final void Function(String id) onOpen;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = LibraryStrings.of(context);
    if (query.view == LibraryView.winning) {
      return WinningPane(
        by: query.winningBy,
        days: query.winningDays,
        onChange: (by, days) => context.go(
          query
              .copyWith(winningBy: by, winningDays: days)
              .toLocation(pieceId: selectedId),
        ),
        onOpenPiece: onOpen,
      );
    }
    final read = ref.watch(libraryListProvider(query));
    // A read again behind a list already on screen keeps that list: no bars.
    final value = read.isLoading && read.hasValue
        ? AsyncData<LibraryState>(read.requireValue)
        : read;
    final ads = query.view == LibraryView.ads;
    return StudioAsyncView<LibraryState>(
      value: value,
      onRetry: () => ref.invalidate(libraryListProvider(query)),
      isEmpty: (_) => false,
      empty: const StudioEmptyConfig(purpose: '', firstStep: ''),
      builder: (context, d) {
        final pad = const EdgeInsets.fromLTRB(
          StudioSpacing.gutter,
          StudioSpacing.sm,
          StudioSpacing.gutter,
          StudioSpacing.xl,
        );
        return LayoutBuilder(
          builder: (context, box) {
            final cols = libraryGridColumns(box.maxWidth - pad.horizontal);
            Widget card(LibraryRow r) => LibraryCard(
              row: r,
              selected: r.piece.id == selectedId,
              forAds: ads,
              grid: cols > 1,
              onOpen: () => onOpen(r.piece.id),
            );
            Widget cards(List<LibraryRow> rows) => cols > 1
                ? LibraryCardGrid(
                    columns: cols,
                    children: [for (final r in rows) card(r)],
                  )
                : Column(children: [for (final r in rows) card(r)]);
            final empty = Padding(
              padding: const EdgeInsets.all(StudioSpacing.xl),
              child: Center(
                child: Text(
                  t.emptyFor(query.flag, ads: ads, filtered: query.hasFilters),
                  key: const ValueKey('library-empty'),
                  textAlign: TextAlign.center,
                ),
              ),
            );
            if (ads && query.flag == LibraryFlag.refused) {
              final pc = PaidCycleStrings.of(context);
              return ListView(
                key: const ValueKey('library-list'),
                padding: pad,
                children: [
                  if (d.items.isEmpty)
                    Padding(
                      padding: const EdgeInsets.all(StudioSpacing.xl),
                      child: Center(
                        child: Text(
                          pc.refusedEmpty,
                          key: const ValueKey('library-refused-empty'),
                          textAlign: TextAlign.center,
                        ),
                      ),
                    ),
                  cards(d.items),
                ],
              );
            }
            if (ads) {
              final groups = d.adsGroups ?? groupForAds(d.items);
              return ListView(
                key: const ValueKey('library-list'),
                padding: pad,
                children: [
                  if (groups.isEmpty) empty,
                  if (d.adsGroups != null && query.hasFilters)
                    Padding(
                      padding: const EdgeInsets.only(top: StudioSpacing.xs),
                      child: Text(
                        t.adsFiltered,
                        key: const ValueKey('library-ads-filtered'),
                        style: Theme.of(context).textTheme.bodySmall,
                      ),
                    ),
                  for (final g in groups) ...[
                    Padding(
                      padding: const EdgeInsets.only(
                        top: StudioSpacing.md,
                        bottom: StudioSpacing.sm,
                      ),
                      child: Text(
                        d.adsGroups != null && query.hasFilters
                            ? '${t.adsGroup(g.key)} · ${t.nOfTotal(g.rows.length, g.total)}'
                            : '${t.adsGroup(g.key)} · ${d.adsGroups != null ? g.total : g.rows.length}',
                        key: ValueKey('library-group-${g.key.name}'),
                        style: Theme.of(context).textTheme.titleSmall,
                      ),
                    ),
                    cards(g.rows),
                  ],
                ],
              );
            }
            return ListView(
              key: const ValueKey('library-list'),
              padding: pad,
              children: [
                if (d.items.isEmpty) empty,
                cards(d.items),
                if (d.hasMore)
                  Center(
                    child: TextButton(
                      key: const ValueKey('library-more'),
                      onPressed: d.loadingMore
                          ? null
                          : () => ref
                                .read(libraryListProvider(query).notifier)
                                .loadMore(),
                      child: Text(t.showMore),
                    ),
                  ),
              ],
            );
          },
        );
      },
    );
  }
}
