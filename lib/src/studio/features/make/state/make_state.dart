import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/network/studio_api.dart';
import '../../../data/models/studio_enums.dart';
import '../../../data/models/studio_models.dart';
import '../../../data/paging.dart';
import '../../../shared/hide_stories.dart';
import '../../pieces/data/pieces_repository.dart';
import '../../pieces/state/piece_filters.dart';

/// The four stages Make shows, in pipeline order. Later stages belong to
/// Review and Library.
const makeStages = [
  PieceStage.idea,
  PieceStage.script,
  PieceStage.toShoot,
  PieceStage.toEdit,
];

bool isMakeStage(PieceStage s) => makeStages.contains(s);

/// The Board or the List (Shoots and My ideas are their own routes).
enum MakeView { board, list }

final makeViewProvider = StateProvider<MakeView>((ref) => MakeView.board);

/// The Use filter chip. "Ads only" keeps pieces used in ads, "Feed only"
/// keeps pieces used on the feed; "Feed + paid" is in both.
enum MakeUse { all, ads, feed }

final makeUseProvider = StateProvider<MakeUse>((ref) => MakeUse.all);

bool _hasAds(PieceUse u) =>
    u == PieceUse.feedPaid || u == PieceUse.trialPaid || u == PieceUse.paidOnly;

bool _hasFeed(PieceUse u) =>
    u == PieceUse.feedOnly ||
    u == PieceUse.feedPaid ||
    u == PieceUse.trialOnly ||
    u == PieceUse.trialPaid ||
    u == PieceUse.storiesOnly;

/// Whether a piece passes the Use filter. A piece with no use set shows only
/// under All.
bool matchesUse(PieceUse? use, MakeUse filter) {
  if (filter == MakeUse.all) return true;
  if (use == null || use == PieceUse.unknown) return false;
  return filter == MakeUse.ads ? _hasAds(use) : _hasFeed(use);
}

/// Make shows every piece, paid-only ones included: no Organic / Paid mode is
/// sent, so the server leaves nothing out by use.
final makeRepositoryProvider = Provider<PiecesRepository>(
  (ref) => PiecesRepository(
    ref.watch(studioApiProvider),
    excludeFormat: ref.watch(excludeFormatProvider),
  ),
);

/// The board, read with the shared filters (owner, flavour, format, text).
/// The server returns every stage; Make keeps the four making stages.
final makeBoardProvider = FutureProvider.autoDispose<PieceBoard>((ref) async {
  final f = ref.watch(pieceFiltersProvider);
  final b = await ref
      .watch(makeRepositoryProvider)
      .board(
        assignee: f.assignee,
        format: f.format,
        persona: f.persona,
        situation: f.situation,
        flavourId: f.flavourId,
        q: f.q.isEmpty ? null : f.q,
        batch: f.batch,
        week: f.week,
        verdict: f.verdict,
        route: f.route,
        readyForAds: f.readyForAds,
        needsVerdict: f.needsVerdict,
        sort: f.sort,
      );
  return PieceBoard(
    columns: [
      for (final s in makeStages) ...b.columns.where((c) => c.stage == s),
    ],
    total: b.columns
        .where((c) => isMakeStage(c.stage))
        .fold<int>(0, (n, c) => n + c.count),
    parkedCount: b.parkedCount,
    rejectedCount: b.rejectedCount,
  );
});

/// The List's stage chip: null is "All" (the first page of each making stage).
final makeListStageProvider = StateProvider<PieceStage?>((ref) => null);

final makeListProvider =
    AsyncNotifierProvider<MakeListNotifier, PagedState<PieceSummary>>(
      MakeListNotifier.new,
    );

class MakeListNotifier extends PagedNotifier<PieceSummary> {
  PieceFilters _f = const PieceFilters();
  PieceStage? _stage;

  @override
  Future<PagedState<PieceSummary>> build() {
    _f = ref.watch(pieceFiltersProvider);
    _stage = ref.watch(makeListStageProvider);
    ref.watch(excludeFormatProvider);
    return super.build();
  }

  Future<PieceListPage> _page(PieceStage stage, String? after) {
    final f = _f;
    return ref
        .read(makeRepositoryProvider)
        .list(
          stage: stage.wire,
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
          after: after,
        );
  }

  @override
  Future<PieceListPage> fetchPage(String? after) async {
    final stage = _stage;
    final List<PieceSummary> raw;
    String? next;
    if (stage != null) {
      final page = await _page(stage, after);
      raw = page.items;
      next = page.next;
    } else {
      // All: the first page of each making stage, one after the other in
      // pipeline order. Pick a stage chip to page through it.
      final pages = await Future.wait([
        for (final s in makeStages) _page(s, null),
      ]);
      raw = [for (final p in pages) ...p.items];
    }
    final items = [
      for (final p in raw)
        if ((_f.persona == null || p.persona?.wire == _f.persona) &&
            (_f.flavourId == null ||
                p.flavours.any((x) => x.id == _f.flavourId)))
          p,
    ];
    return PieceListPage(items: items, next: next, rejectedCount: 0);
  }
}
