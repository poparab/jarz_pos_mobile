import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/network/studio_api.dart';
import '../../data/models/studio_enums.dart';
import '../../data/models/studio_models.dart';
import '../../shared/hide_stories.dart';
import '../review/data/review_repository.dart' show reviewRepositoryProvider;
import 'library_query.dart';

/// The loaded part of the Library: rows, the chip counts, the next cursor.
class LibraryState {
  const LibraryState({
    this.items = const [],
    this.next,
    required this.counts,
    this.loadingMore = false,
    this.fromFallback = false,
    this.adsGroups,
  });

  final List<LibraryRow> items;

  /// "For ads" from `pieces.paid_view`: the server's groups. Null for every
  /// other list (and for a server or role without `paid_view`).
  final List<AdsGroup>? adsGroups;
  final String? next;
  final LibraryCounts counts;
  final bool loadingMore;

  /// True when the server has no `pieces.library` yet and the rows were put
  /// together from `pieces.list`, `pieces.ready` and `pieces.paid_view`.
  final bool fromFallback;

  bool get hasMore => next != null;

  LibraryState copyWith({
    List<LibraryRow>? items,
    String? next,
    bool clearNext = false,
    bool? loadingMore,
  }) => LibraryState(
    items: items ?? this.items,
    next: clearNext ? null : (next ?? this.next),
    counts: counts,
    loadingMore: loadingMore ?? this.loadingMore,
    fromFallback: fromFallback,
    adsGroups: adsGroups,
  );
}

/// `pieces.library`, with the older endpoints as a fallback on a server that
/// does not have it yet.
class LibraryRepository {
  LibraryRepository(this._api, {this.excludeFormat});

  final StudioApi _api;

  /// `story` while the Stories chip is off.
  final String? excludeFormat;

  Future<LibraryPage> page(LibraryQuery q, {String? after, int? limit}) async {
    try {
      return await _api.piecesLibrary(
        // "For ads" reads every finished piece and groups them here; its
        // Refused for ads chip asks the server for the refused ones.
        flag: q.view == LibraryView.ads && q.flag != LibraryFlag.refused
            ? null
            : q.flag.wire,
        use: q.view == LibraryView.ads ? null : q.use?.wire,
        format: q.format?.wire,
        flavourId: q.flavourId,
        q: q.q.isEmpty ? null : q.q,
        after: after,
        limit: limit,
        excludeFormat: excludeFormat,
      );
    } on StudioNotFound {
      return _fallback(q);
    }
  }

  /// A server without `pieces.library`: the finished stages from
  /// `pieces.list`, "ready" from `pieces.ready`, "in ads" and "ran before"
  /// from `pieces.paid_view` (founder and lead only). "Not used" cannot be
  /// told apart there, so it stays zero. One page of each stage, no paging.
  Future<LibraryPage> _fallback(LibraryQuery q) async {
    const stages = ['In review', 'Approved', 'Scheduled', 'Posted', 'Read'];
    final pages = await Future.wait([
      for (final s in stages)
        _api.piecesList(
          stage: s,
          format: q.format?.wire,
          q: q.q.isEmpty ? null : q.q,
          excludeFormat: excludeFormat,
        ),
    ]);
    final readyIds = <String>{};
    final inAdsIds = <String>{};
    final ranIds = <String>{};
    try {
      final r = await _api.piecesReady(excludeFormat: excludeFormat);
      readyIds.addAll(r.ready.items.map((p) => p.id));
    } on StudioError {
      // Not allowed or not there: no "ready" flags.
    }
    try {
      final v = await _api.piecesPaidView(excludeFormat: excludeFormat);
      readyIds.addAll(v.ready.items.map((i) => i.piece.id));
      inAdsIds.addAll(v.inAds.items.map((i) => i.piece.id));
      ranIds.addAll(v.ranBefore.items.map((i) => i.piece.id));
    } on StudioError {
      // A role without Paid: no ad flags.
    }
    final rows = <LibraryRow>[];
    for (final page in pages) {
      for (final p in page.items) {
        if (p.rejected != null || p.stage == PieceStage.rejected) continue;
        if (q.use != null && p.use != q.use) continue;
        if (q.flavourId != null &&
            !p.flavours.any((f) => f.id == q.flavourId)) {
          continue;
        }
        final inAds = inAdsIds.contains(p.id);
        final posted =
            p.stage == PieceStage.posted || p.stage == PieceStage.read;
        final scheduled = p.stage == PieceStage.scheduled;
        rows.add(
          LibraryRow(
            piece: p,
            usageFlags: UsageFlags(
              posted: posted,
              scheduled: scheduled,
              inAds: inAds,
              ranBefore: !inAds && ranIds.contains(p.id),
              ready: !posted && !scheduled && !inAds && readyIds.contains(p.id),
              notUsed: false,
            ),
          ),
        );
      }
    }
    rows.sort((a, b) => b.piece.modified.compareTo(a.piece.modified));
    int n(bool Function(UsageFlags) t) =>
        rows.where((r) => t(r.usageFlags)).length;
    final counts = LibraryCounts(
      all: rows.length,
      posted: n((f) => f.posted),
      scheduled: n((f) => f.scheduled),
      inAds: n((f) => f.inAds),
      ranBefore: n((f) => f.ranBefore),
      ready: n((f) => f.ready),
      notUsed: 0,
    );
    final kept = [
      for (final r in rows)
        if ((q.view == LibraryView.ads && q.flag != LibraryFlag.refused) ||
            q.flag.matches(r.usageFlags))
          r,
    ];
    return LibraryPage(items: kept, counts: counts);
  }

  /// `pieces.paid_view`: the server's groups for "For ads". It has no cursor
  /// (each group is whole up to 200 and carries its full count) and takes
  /// only `exclude_format`; the other filters are applied to its rows.
  Future<PaidView> paidView() =>
      _api.piecesPaidView(excludeFormat: excludeFormat);

  final _versions = <String, Future<PieceVersion>>{};

  /// One version, read once (the language badge, the share files).
  Future<PieceVersion> version(String id, ReviewVersionReader read) =>
      _versions.putIfAbsent(id, () => read(id));
}

typedef ReviewVersionReader = Future<PieceVersion> Function(String id);

final libraryRepositoryProvider = Provider<LibraryRepository>(
  (ref) => LibraryRepository(
    ref.watch(studioApiProvider),
    excludeFormat: ref.watch(excludeFormatProvider),
  ),
);

/// The version a card shows (language badge, files to share).
final libraryCardVersionProvider = FutureProvider.autoDispose
    .family<PieceVersion, String>(
      (ref, id) => ref.watch(reviewRepositoryProvider).version(id),
    );

final libraryListProvider = AsyncNotifierProvider.autoDispose
    .family<LibraryNotifier, LibraryState, LibraryQuery>(LibraryNotifier.new);

class LibraryNotifier
    extends AutoDisposeFamilyAsyncNotifier<LibraryState, LibraryQuery> {
  /// "For ads" reads every page (the groups need the whole set), up to this.
  static const _adsPageCap = 12;

  LibraryRepository get _repo => ref.read(libraryRepositoryProvider);

  @override
  Future<LibraryState> build(LibraryQuery arg) async {
    ref.watch(libraryRepositoryProvider);
    // Coming back to a list already read (another tab and back, a filter
    // flipped and flipped back) shows it at once instead of the loading bars;
    // the list is read again behind it (see onResume) and replaces it.
    ref.keepAlive();
    ref.onResume(() => Future.microtask(ref.invalidateSelf));
    if (arg.view == LibraryView.ads && arg.flag != LibraryFlag.refused) {
      final fromServer = await _paidViewState();
      if (fromServer != null) return fromServer;
    }
    if (arg.view == LibraryView.ads) {
      var page = await _repo.page(arg);
      final rows = [...page.items];
      var n = 1;
      while (page.next != null && n < _adsPageCap) {
        page = await _repo.page(arg, after: page.next);
        rows.addAll(page.items);
        n++;
      }
      return LibraryState(
        items: await _byLang(arg, [
          for (final r in rows)
            if (arg.flag == LibraryFlag.refused || canGoToAds(r)) r,
        ]),
        next: null,
        counts: page.counts,
        fromFallback: false,
      );
    }
    final page = await _repo.page(arg);
    return LibraryState(
      items: await _byLang(arg, page.items),
      next: page.next,
      counts: page.counts,
    );
  }

  /// "For ads" as the server groups it. The chip counts (Refused) come from
  /// one small `pieces.library` read. Null when this role or server has no
  /// `paid_view`: the caller then groups the library rows instead.
  Future<LibraryState?> _paidViewState() async {
    final PaidView v;
    try {
      v = await _repo.paidView();
    } on StudioError {
      return null;
    }
    final counts = (await _repo.page(arg, limit: 1)).counts;
    bool sync(LibraryRow r) {
      final p = r.piece;
      if (arg.format != null && p.format != arg.format) return false;
      if (arg.flavourId != null &&
          !p.flavours.any((f) => f.id == arg.flavourId)) {
        return false;
      }
      final q = arg.q.toLowerCase();
      if (q.isNotEmpty &&
          !p.id.toLowerCase().contains(q) &&
          !p.title.toLowerCase().contains(q)) {
        return false;
      }
      return true;
    }

    final groups = adsGroupsFromPaidView(v, keep: sync);
    final all = [for (final g in groups) ...g.rows];
    final kept = (await _byLang(arg, all)).map((r) => r.piece.id).toSet();
    final byLang = [
      for (final g in groups)
        if (g.rows.any((r) => kept.contains(r.piece.id)))
          AdsGroup(g.key, [
            for (final r in g.rows)
              if (kept.contains(r.piece.id)) r,
          ], total: g.total),
    ];
    return LibraryState(
      items: [for (final g in byLang) ...g.rows],
      counts: counts,
      adsGroups: byLang,
    );
  }

  Future<void> loadMore() async {
    final cur = state.valueOrNull;
    if (cur == null || !cur.hasMore || cur.loadingMore) return;
    state = AsyncData(cur.copyWith(loadingMore: true));
    try {
      final page = await _repo.page(arg, after: cur.next);
      final more = await _byLang(arg, page.items);
      state = AsyncData(
        LibraryState(
          items: [...cur.items, ...more],
          next: page.next,
          counts: cur.counts,
          fromFallback: cur.fromFallback,
        ),
      );
    } catch (e, st) {
      state = AsyncData(cur.copyWith(loadingMore: false));
      Error.throwWithStackTrace(e, st);
    }
  }

  /// The Language filter. `pieces.library` has no language parameter, so the
  /// language of each row's current version is read (`versions.get`, once per
  /// version) and the rows are filtered here.
  Future<List<LibraryRow>> _byLang(
    LibraryQuery q,
    List<LibraryRow> rows,
  ) async {
    if (q.lang == LibraryLang.any) return rows;
    final review = ref.read(reviewRepositoryProvider);
    final langs = await Future.wait([
      for (final r in rows)
        r.piece.currentVersion == null
            ? Future<String?>.value(null)
            : _repo
                  .version(r.piece.currentVersion!.id, review.version)
                  .then<String?>((v) => v.langs)
                  .catchError((_) => null as String?),
    ]);
    return [
      for (final (i, r) in rows.indexed)
        if (q.lang.matches(langs[i])) r,
    ];
  }
}
