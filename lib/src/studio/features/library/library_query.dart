import '../../data/models/studio_enums.dart';
import '../../data/models/studio_models.dart';
import '../paid_cycle/paid_cycle_data.dart' show pieceCanGoToAds;

/// The usage chips of the Library (spec 3.5). `wire` is what `pieces.library`
/// takes as `flag` and what `/library?f=` carries.
enum LibraryFlag {
  all,
  posted,
  scheduled,
  inAds,
  ranBefore,
  ready,
  notUsed,

  /// Ali refused the creative for ads (contract 1.15): `flag=refused`.
  refused;

  String? get wire => switch (this) {
    LibraryFlag.all => null,
    LibraryFlag.posted => 'posted',
    LibraryFlag.scheduled => 'scheduled',
    LibraryFlag.inAds => 'in_ads',
    LibraryFlag.ranBefore => 'ran_before',
    LibraryFlag.ready => 'ready',
    LibraryFlag.notUsed => 'not_used',
    LibraryFlag.refused => 'refused',
  };

  static LibraryFlag parse(String? s) => LibraryFlag.values.firstWhere(
    (f) => f.wire == s,
    orElse: () => LibraryFlag.all,
  );

  /// The count of this chip.
  int count(LibraryCounts c) => switch (this) {
    LibraryFlag.all => c.all,
    LibraryFlag.posted => c.posted,
    LibraryFlag.scheduled => c.scheduled,
    LibraryFlag.inAds => c.inAds,
    LibraryFlag.ranBefore => c.ranBefore,
    LibraryFlag.ready => c.ready,
    LibraryFlag.notUsed => c.notUsed,
    LibraryFlag.refused => c.refused ?? 0,
  };

  bool matches(UsageFlags f) => switch (this) {
    LibraryFlag.all => true,
    LibraryFlag.posted => f.posted,
    LibraryFlag.scheduled => f.scheduled,
    LibraryFlag.inAds => f.inAds,
    LibraryFlag.ranBefore => f.ranBefore,
    LibraryFlag.ready => f.ready,
    LibraryFlag.notUsed => f.notUsed,
    LibraryFlag.refused => f.refused ?? false,
  };
}

/// The language of the creative: Arabic, English or both on one version.
enum LibraryLang {
  any,
  ar,
  en,
  both;

  String? get wire => this == LibraryLang.any ? null : name;

  static LibraryLang parse(String? s) => LibraryLang.values.firstWhere(
    (l) => l.wire == s,
    orElse: () => LibraryLang.any,
  );

  /// Whether a version's `langs` (`ar`, `en`, `ar+en`, null) passes.
  bool matches(String? langs) => switch (this) {
    LibraryLang.any => true,
    LibraryLang.ar => langs == 'ar',
    LibraryLang.en => langs == 'en',
    LibraryLang.both => langs == 'ar+en',
  };
}

/// The views of the Library: every finished piece, only what can go to ads
/// ("For ads", `/library?view=ads`), or what is winning
/// (`/library?view=winning`, founder and lead).
enum LibraryView { all, ads, winning }

/// Everything that decides what the Library shows. It lives in the address,
/// so any filtered list can be copied and sent: `/library?view=ads`,
/// `/library?f=ready&format=reel&q=PC-0038`. Equal queries read the same list.
class LibraryQuery {
  const LibraryQuery({
    this.view = LibraryView.all,
    this.flag = LibraryFlag.all,
    this.use,
    this.format,
    this.flavourId,
    this.lang = LibraryLang.any,
    this.q = '',
    this.winningBy = WinningBy.angle,
    this.winningDays = 60,
    this.defaultAds = false,
  });

  final LibraryView view;
  final LibraryFlag flag;
  final PieceUse? use;
  final PieceFormat? format;
  final String? flavourId;
  final LibraryLang lang;
  final String q;

  /// What's winning: what the groups are made by, and how many days back.
  final WinningBy winningBy;
  final int winningDays;

  /// True for the marketing lead: with no `view` in the address Library opens
  /// on "For ads". Not part of the address, only how a bare `/library` reads.
  final bool defaultAds;

  /// The address parameters (only what is set).
  Map<String, String> get params => {
    if (view == LibraryView.ads)
      'view': 'ads'
    else if (view == LibraryView.winning)
      'view': 'winning'
    else if (defaultAds)
      'view': 'all',
    if (view == LibraryView.winning && winningBy != WinningBy.angle)
      'by': winningBy.wire,
    if (view == LibraryView.winning && winningDays != 60)
      'days': '$winningDays',
    if (flag != LibraryFlag.all) 'f': flag.wire!,
    if (use != null) 'use': use!.wire,
    if (format != null) 'format': format!.wire,
    if (flavourId != null) 'flavour': flavourId!,
    if (lang != LibraryLang.any) 'lang': lang.wire!,
    if (q.isNotEmpty) 'q': q,
  };

  /// The address of this list, with a piece open when [pieceId] is given.
  String toLocation({String? pieceId}) {
    final path = pieceId == null ? '/library' : '/library/piece/$pieceId';
    final p = params;
    if (p.isEmpty) return path;
    return Uri(path: path, queryParameters: p).toString();
  }

  /// Reads an address. A bare `/library` is "For ads" for the lead
  /// ([defaultAds]) and the plain list for everyone else.
  factory LibraryQuery.fromParams(
    Map<String, String> p, {
    bool defaultAds = false,
  }) {
    final view = switch (p['view']) {
      'ads' => LibraryView.ads,
      'winning' => LibraryView.winning,
      'all' => LibraryView.all,
      _ => defaultAds ? LibraryView.ads : LibraryView.all,
    };
    PieceUse? use = p['use'] == null ? null : PieceUse.parse(p['use']);
    if (use == PieceUse.unknown) use = null;
    PieceFormat? format = p['format'] == null
        ? null
        : PieceFormat.parse(p['format']);
    if (format == PieceFormat.unknown) format = null;
    final flavour = p['flavour'];
    final by = p['by'] == null ? WinningBy.angle : WinningBy.parse(p['by']);
    final days = int.tryParse(p['days'] ?? '');
    return LibraryQuery(
      view: view,
      flag: LibraryFlag.parse(p['f']),
      use: use,
      format: format,
      flavourId: flavour == null || flavour.isEmpty ? null : flavour,
      lang: LibraryLang.parse(p['lang']),
      q: (p['q'] ?? '').trim(),
      winningBy: by == WinningBy.unknown ? WinningBy.angle : by,
      winningDays: days != null && const [30, 60, 90].contains(days)
          ? days
          : 60,
      defaultAds: defaultAds,
    );
  }

  factory LibraryQuery.fromUri(Uri uri, {bool defaultAds = false}) =>
      LibraryQuery.fromParams(uri.queryParameters, defaultAds: defaultAds);

  LibraryQuery copyWith({
    LibraryView? view,
    LibraryFlag? flag,
    Object? use = _keep,
    Object? format = _keep,
    Object? flavourId = _keep,
    LibraryLang? lang,
    String? q,
    WinningBy? winningBy,
    int? winningDays,
  }) => LibraryQuery(
    view: view ?? this.view,
    flag: flag ?? this.flag,
    use: identical(use, _keep) ? this.use : use as PieceUse?,
    format: identical(format, _keep) ? this.format : format as PieceFormat?,
    flavourId: identical(flavourId, _keep)
        ? this.flavourId
        : flavourId as String?,
    lang: lang ?? this.lang,
    q: q ?? this.q,
    winningBy: winningBy ?? this.winningBy,
    winningDays: winningDays ?? this.winningDays,
    defaultAds: defaultAds,
  );

  /// Filters other than the view (the Clear row shows when any is on).
  bool get hasFilters =>
      flag != LibraryFlag.all ||
      use != null ||
      format != null ||
      flavourId != null ||
      lang != LibraryLang.any ||
      q.isNotEmpty;

  @override
  bool operator ==(Object other) =>
      other is LibraryQuery &&
      other.view == view &&
      other.flag == flag &&
      other.use == use &&
      other.format == format &&
      other.flavourId == flavourId &&
      other.lang == lang &&
      other.q == q &&
      other.winningBy == winningBy &&
      other.winningDays == winningDays &&
      other.defaultAds == defaultAds;

  @override
  int get hashCode => Object.hash(
    view,
    flag,
    use,
    format,
    flavourId,
    lang,
    q,
    winningBy,
    winningDays,
    defaultAds,
  );

  static const _keep = Object();
}

// ------------------------------------------------------------------ For ads

/// The groups of "For ads", in the order they are shown. Every piece that can
/// go to ads is in exactly one: in ads now, ran before, needs a fix (sell
/// verdict FIX, DROP or BLOCKED), on the feed and never ran as an ad, else
/// ready and never used.
enum AdsGroupKey {
  readyNeverUsed,
  postedNeverRan,
  ranBefore,
  inAdsNow,
  needsFix,
}

class AdsGroup {
  const AdsGroup(this.key, this.rows, {int? total}) : _total = total;
  final AdsGroupKey key;
  final List<LibraryRow> rows;
  final int? _total;

  /// The server's count of this group (what the header shows with no filter).
  int get total => _total ?? rows.length;
}

/// Pieces that may go to ads (see [pieceCanGoToAds]): paid use, Approved,
/// Scheduled, Posted or Read, not Rejected, and not refused by Ali or waiting for an
/// edit he asked for.
bool canGoToAds(LibraryRow r) => pieceCanGoToAds(r.piece);

AdsGroupKey adsGroupOf(LibraryRow r) {
  final f = r.usageFlags;
  if (f.inAds) return AdsGroupKey.inAdsNow;
  if (f.ranBefore) return AdsGroupKey.ranBefore;
  final label = r.piece.verdict?.label;
  if (!f.ready &&
      (label == VerdictLabel.fIX ||
          label == VerdictLabel.dROP ||
          label == VerdictLabel.bLOCKED)) {
    return AdsGroupKey.needsFix;
  }
  final stage = r.piece.stage;
  if (f.posted ||
      f.scheduled ||
      stage == PieceStage.posted ||
      stage == PieceStage.scheduled ||
      stage == PieceStage.read) {
    return AdsGroupKey.postedNeverRan;
  }
  return AdsGroupKey.readyNeverUsed;
}

/// "For ads": the rows that can go to ads, in groups. Inside Ready,
/// never used, Not used comes before Ready. Empty groups are left out.
List<AdsGroup> groupForAds(Iterable<LibraryRow> rows) {
  final by = {for (final k in AdsGroupKey.values) k: <LibraryRow>[]};
  for (final r in rows) {
    if (canGoToAds(r)) by[adsGroupOf(r)]!.add(r);
  }
  final first = by[AdsGroupKey.readyNeverUsed]!;
  by[AdsGroupKey.readyNeverUsed] = [
    ...first.where((r) => r.usageFlags.notUsed),
    ...first.where((r) => !r.usageFlags.notUsed),
  ];
  return [
    for (final k in AdsGroupKey.values)
      if (by[k]!.isNotEmpty) AdsGroup(k, by[k]!),
  ];
}

/// "For ads" from `pieces.paid_view`: the server's groups, never regrouped
/// from a paged list. Server key to group: `ready` splits by stage into
/// "on the feed, never ran" (Posted, Scheduled, Read) and "ready, never
/// used" (the rest); `ran_before`, `in_ads` and `needs_fix` map one to one.
/// Nothing is dropped: each item lands in exactly one group, so the group
/// totals add up to the server's counts.
///
/// [keep] filters the rows (format, flavour, search, language); a group left
/// empty is left out.
List<AdsGroup> adsGroupsFromPaidView(
  PaidView v, {
  bool Function(LibraryRow row)? keep,
}) {
  LibraryRow row(PaidViewItem i, UsageFlags f) =>
      LibraryRow(piece: i.piece, usageFlags: f);
  const none = UsageFlags(
    posted: false,
    scheduled: false,
    inAds: false,
    ranBefore: false,
    ready: false,
    notUsed: false,
  );
  bool onFeed(PieceStage s) =>
      s == PieceStage.posted ||
      s == PieceStage.scheduled ||
      s == PieceStage.read;
  final feed = <LibraryRow>[];
  final fresh = <LibraryRow>[];
  for (final i in v.ready.items) {
    final s = i.piece.stage;
    if (onFeed(s)) {
      feed.add(
        row(
          i,
          UsageFlags(
            posted: s != PieceStage.scheduled,
            scheduled: s == PieceStage.scheduled,
            inAds: false,
            ranBefore: false,
            ready: false,
            notUsed: false,
          ),
        ),
      );
    } else {
      fresh.add(row(i, none.copyWith(ready: true)));
    }
  }
  // A capped list (the server holds back past 200) keeps its full count.
  final freshTotal = v.ready.count - feed.length;
  final by = <AdsGroupKey, (List<LibraryRow>, int)>{
    AdsGroupKey.readyNeverUsed: (fresh, freshTotal),
    AdsGroupKey.postedNeverRan: (feed, feed.length),
    AdsGroupKey.ranBefore: (
      [
        for (final i in v.ranBefore.items)
          row(i, none.copyWith(ranBefore: true)),
      ],
      v.ranBefore.count,
    ),
    AdsGroupKey.inAdsNow: (
      [for (final i in v.inAds.items) row(i, none.copyWith(inAds: true))],
      v.inAds.count,
    ),
    AdsGroupKey.needsFix: (
      [for (final i in v.needsFix.items) row(i, none)],
      v.needsFix.count,
    ),
  };
  return [
    for (final k in AdsGroupKey.values)
      if (by[k]!.$1.where((r) => keep?.call(r) ?? true).isNotEmpty)
        AdsGroup(k, [
          for (final r in by[k]!.$1)
            if (keep?.call(r) ?? true) r,
        ], total: by[k]!.$2),
  ];
}
