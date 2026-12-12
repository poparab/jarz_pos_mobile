import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:uuid/uuid.dart';

import '../../core/network/studio_api.dart';
import '../../data/models/studio_enums.dart';
import '../../data/models/studio_models.dart';
import '../../shared/hide_stories.dart';
import '../calendar/data/calendar_repository.dart';
import '../review/data/review_repository.dart';
import '../review/state/action_outcome.dart';

/// Data and writes of the Review workspace (restructure C, spec 3.2).
///
/// Reads go to `review.queue` and `review.item` (contract 1.14). A server that
/// does not know them yet answers NOT_FOUND once; the workspace then reads the
/// existing inbox endpoints instead and says nothing (see
/// [reviewApiSupportedProvider]).

/// What one queue request asks for.
class ReviewQueueArgs {
  const ReviewQueueArgs(
    this.queue, {
    this.sort,
    this.parked = false,
    this.ratedByMe = false,
  });

  final ReviewQueueKey queue;

  /// approve: `slot` (default) or `wait`; rate: `newest`, `oldest`,
  /// `lowest_rated_first`; blank is the server's default.
  final String? sort;

  /// Rate: the parked backlog (older than the 60 day rule).
  final bool parked;

  /// Rate: what I already rated.
  final bool ratedByMe;

  ReviewQueueArgs copyWith({
    String? sort,
    bool clearSort = false,
    bool? parked,
    bool? ratedByMe,
  }) => ReviewQueueArgs(
    queue,
    sort: clearSort ? null : (sort ?? this.sort),
    parked: parked ?? this.parked,
    ratedByMe: ratedByMe ?? this.ratedByMe,
  );

  bool get filtered => sort != null || parked || ratedByMe;

  @override
  bool operator ==(Object other) =>
      other is ReviewQueueArgs &&
      other.queue == queue &&
      other.sort == sort &&
      other.parked == parked &&
      other.ratedByMe == ratedByMe;

  @override
  int get hashCode => Object.hash(queue, sort, parked, ratedByMe);
}

/// False once the server has shown it does not know `review.*` (an older
/// server): everything then reads the inbox endpoints.
final reviewApiSupportedProvider = StateProvider<bool>((ref) => true);

class ReviewWsRepository {
  ReviewWsRepository(this._ref);
  final Ref _ref;

  StudioApi get _api => _ref.read(studioApiProvider);
  String? get _exclude => _ref.read(excludeFormatProvider);

  bool get _supported => _ref.read(reviewApiSupportedProvider);

  void _markUnsupported() =>
      _ref.read(reviewApiSupportedProvider.notifier).state = false;

  Future<ReviewQueue> queue(ReviewQueueArgs a, {int limit = 200}) async {
    if (_supported) {
      try {
        return await _api.reviewQueue(
          queue: a.queue.wire,
          limit: limit,
          sort: a.sort,
          ratedByMe: a.ratedByMe ? true : null,
          parked: a.parked ? true : null,
          excludeFormat: _exclude,
        );
      } on StudioNotFound {
        // `review.queue` has no contract NOT_FOUND: this server predates 1.14.
        _markUnsupported();
      }
    }
    return _fallbackQueue(a, limit);
  }

  /// The old reads, shaped as the new rows.
  Future<ReviewQueue> _fallbackQueue(ReviewQueueArgs a, int limit) async {
    final c = await _api.inboxCounts(excludeFormat: _exclude);
    final counts = ReviewCounts(
      approve: c.toApprove,
      decisions: c.decisions,
      ideas: c.ideas,
      rate: c.rateOpen ?? c.toRate,
      rateParked: 0,
      waitingForMe: c.waitingForMe ?? (c.toApprove + c.decisions + c.ideas),
    );
    final rows = <ReviewRow>[];
    String? next;
    switch (a.queue) {
      case ReviewQueueKey.approve:
        final page = await _api.inboxToApprove(
          limit: limit,
          excludeFormat: _exclude,
        );
        next = page.next;
        for (final card in page.items) {
          rows.add(_approveRow(card));
        }
      case ReviewQueueKey.rate:
        final page = await _api.inboxToRate(
          limit: limit,
          excludeFormat: _exclude,
        );
        next = page.next;
        for (final card in page.items) {
          final r = _rateRow(card);
          if (r != null) rows.add(r);
        }
      case ReviewQueueKey.decisions:
        final page = await _api.decisionsList(status: 'Open', limit: limit);
        next = page.next;
        for (final d in page.items) {
          rows.add(
            ReviewRow(
              queue: ReviewQueueKey.decisions,
              kind: ReviewKind.decision,
              id: d.id,
              title: d.question,
              waitingFor: WaitingFor.founder,
              waitingSince: d.waitingSince,
              forAds: false,
            ),
          );
        }
      case ReviewQueueKey.ideas:
        final page = await _api.ideasList(status: 'Open', limit: limit);
        next = page.next;
        for (final i in page.items) {
          rows.add(
            ReviewRow(
              queue: ReviewQueueKey.ideas,
              kind: ReviewKind.idea,
              id: i.id,
              title: i.title,
              waitingFor: WaitingFor.founder,
              waitingSince: i.created,
              forAds: false,
            ),
          );
        }
      case ReviewQueueKey.unknown:
        break;
    }
    return ReviewQueue(queue: a.queue, items: rows, next: next, counts: counts);
  }

  ReviewRow _approveRow(ApproveCard c) {
    final slot = c.posts
        .map((p) => p.slotTime)
        .whereType<String>()
        .fold<String?>(null, (m, s) => m == null || s.compareTo(m) < 0 ? s : m);
    return ReviewRow(
      queue: ReviewQueueKey.approve,
      kind: ReviewKind.version,
      id: c.version.id,
      title: c.piece.title,
      piece: c.piece,
      version: VersionBrief(
        id: c.version.id,
        versionNo: c.version.versionNo,
        kind: c.version.kind,
        reviewOutcome: c.version.reviewOutcome,
        awaitingReview: c.version.awaitingReview,
        isCurrent: c.version.isCurrent,
        thumb: c.piece.picture,
      ),
      waitingFor: WaitingFor.founder,
      sell: c.piece.verdict?.sell,
      verdict: c.piece.verdict?.label,
      nextSlot: slot,
      waitingSince: c.waitingSince,
      forAds: c.forAds ?? false,
    );
  }

  ReviewRow? _rateRow(RateCard c) {
    final v = c.version;
    if (v != null) {
      return ReviewRow(
        queue: ReviewQueueKey.rate,
        kind: ReviewKind.version,
        id: v.id,
        title: c.piece?.title ?? v.piece.title,
        piece: c.piece,
        version: VersionBrief(
          id: v.id,
          versionNo: v.versionNo,
          kind: v.kind,
          reviewOutcome: v.reviewOutcome,
          awaitingReview: v.awaitingReview,
          isCurrent: v.isCurrent,
          thumb: c.piece?.picture,
        ),
        sell: c.piece?.verdict?.sell,
        verdict: c.piece?.verdict?.label,
        forAds: false,
      );
    }
    final a = c.asset;
    if (a == null) return null;
    return ReviewRow(
      queue: ReviewQueueKey.rate,
      kind: ReviewKind.asset,
      id: a.id,
      title: a.title,
      asset: AssetBrief(id: a.id, title: a.title, kind: a.kind, media: a.media),
      forAds: false,
    );
  }

  /// One version with what the Review columns need.
  Future<ReviewItemData> item(
    String versionId,
    ReviewQueueKey queue, {
    ReviewRow? row,
  }) async {
    if (_supported) {
      try {
        final r = await _api.reviewItem(
          versionId: versionId,
          queue: queue == ReviewQueueKey.rate ? 'rate' : 'approve',
          excludeFormat: _exclude,
        );
        return ReviewItemData.fromItem(r);
      } on StudioNotFound {
        // Either the version is gone (the fallback says so too) or the server
        // predates 1.14: the plain version read answers both.
      }
    }
    final v = await _api.versionsGet(versionId: versionId);
    return ReviewItemData.fromVersion(v, row?.piece);
  }

  Future<PieceVersion> version(String id) => _api.versionsGet(versionId: id);

  Future<RateDeferred> rateDefer(String versionId, {bool undo = false}) =>
      _api.versionsRateDefer(versionId: versionId, undo: undo ? true : null);
}

final reviewWsRepositoryProvider = Provider<ReviewWsRepository>(
  (ref) => ReviewWsRepository(ref),
);

/// One queue, first page (up to 200 rows). Counts of all four queues ride on it.
final reviewQueueProvider = FutureProvider.autoDispose
    .family<ReviewQueue, ReviewQueueArgs>((ref, args) {
      ref.watch(excludeFormatProvider);
      return ref.watch(reviewWsRepositoryProvider).queue(args);
    });

/// Rows the person already dealt with in this visit (approved, sent back,
/// rated, left out): they leave the list at once, before the refetch. Key
/// `queue:id`.
final reviewHiddenProvider = StateProvider<Set<String>>((ref) => const {});

String reviewRowKey(ReviewRow r) => '${r.queue.wire}:${r.id}';

class ReviewItemArgs {
  const ReviewItemArgs(this.versionId, this.queue);
  final String versionId;
  final ReviewQueueKey queue;

  @override
  bool operator ==(Object other) =>
      other is ReviewItemArgs &&
      other.versionId == versionId &&
      other.queue == queue;

  @override
  int get hashCode => Object.hash(versionId, queue);
}

final reviewItemProvider = FutureProvider.autoDispose
    .family<ReviewItemData, ReviewItemArgs>(
      (ref, a) =>
          ref.watch(reviewWsRepositoryProvider).item(a.versionId, a.queue),
    );

/// What the middle and right columns of one version need, from `review.item`
/// or, on an older server, from `versions.get`.
class ReviewItemData {
  const ReviewItemData({
    required this.version,
    this.piece,
    this.posts = const [],
    this.caption,
    this.verdict,
    this.gate,
    this.commentsCount = 0,
    this.waitingFor,
    this.waitingSince,
    this.nextSlot,
    this.forAds = false,
    this.needsHardYes = false,
    this.hardYesReason,
    this.siblings = const [],
  });

  final PieceVersion version;

  /// Null on an older server when the queue row is not at hand.
  final PieceSummary? piece;
  final List<PostSummary> posts;
  final String? caption;
  final PieceVerdict? verdict;
  final GateResult? gate;
  final int commentsCount;
  final WaitingFor? waitingFor;
  final String? waitingSince;
  final String? nextSlot;
  final bool forAds;
  final bool needsHardYes;
  final String? hardYesReason;

  /// Other versions of the same variant group (language data), ids only.
  final List<String> siblings;

  factory ReviewItemData.fromItem(ReviewItem r) => ReviewItemData(
    version: r.version,
    piece: r.piece,
    posts: r.posts,
    caption: r.caption ?? r.version.caption,
    verdict: r.verdict ?? r.version.verdict,
    gate: r.gate,
    commentsCount: r.commentsCount,
    waitingFor: r.waitingFor,
    waitingSince: r.waitingSince,
    nextSlot: r.nextSlot,
    forAds: r.forAds,
    needsHardYes: r.needsHardYes,
    hardYesReason: r.hardYesReason,
    siblings: r.version.siblings ?? const [],
  );

  factory ReviewItemData.fromVersion(PieceVersion v, PieceSummary? piece) =>
      ReviewItemData(
        version: v,
        piece: piece,
        caption: v.caption,
        verdict: v.verdict,
        commentsCount: v.commentsCount,
        waitingFor: v.waitingFor,
        siblings: v.siblings ?? const [],
        forAds: piece?.use == PieceUse.paidOnly,
      );

  String get pieceId => version.piece.id;
  String get title => piece?.title ?? version.piece.title;
  PieceFormat get format => version.piece.format;
  PieceStage get stage => version.piece.stage;

  /// The post of this version the founder's Approve also approves: waiting for
  /// its own Approve while the piece is in review.
  PostSummary? get approvablePost {
    if (stage != PieceStage.inReview || !version.isCurrent) return null;
    for (final p in posts) {
      if (p.postState == PostState.needsApproval) return p;
    }
    return null;
  }

  PostSummary? get firstPost => posts.isEmpty ? null : posts.first;
}

/// Writes of the workspace, each as an [ActionOutcome] (nothing is thrown to
/// the screen).
class ReviewWsActions {
  ReviewWsActions(this._ref);
  final Ref _ref;

  ReviewRepository get _review => _ref.read(reviewRepositoryProvider);

  Future<ActionOutcome> _run(Future<void> Function() call) async {
    try {
      await call();
      return const ActionOutcome.ok();
    } catch (e) {
      return ActionOutcome.fromError(e);
    }
  }

  /// Approve: the version (`versions.approve`); when a post of it waits for its
  /// own Approve and the piece is In review, `calendar.post_approve_all`, which
  /// approves the version and then the post in one go.
  Future<ActionOutcome> approve(ReviewItemData d) => _run(() async {
    final post = d.approvablePost;
    if (post != null) {
      await _ref
          .read(calendarRepositoryProvider)
          .approveAll(post.id, requestId: const Uuid().v4());
    } else {
      await _review.approve(d.version.id, baseModified: d.version.modified);
    }
  });

  Future<ActionOutcome> sendBack(ReviewItemData d, String reason) => _run(
    () => _review.fix(d.version.id, reason, baseModified: d.version.modified),
  );

  /// Undo of an approve or a send back.
  Future<ActionOutcome> undo(String versionId) =>
      _run(() => _review.clearReview(versionId));

  Future<ActionOutcome> rejectPiece(String pieceId, String reason) => _run(
    () => _ref
        .read(studioApiProvider)
        .piecesReject(
          pieceId: pieceId,
          reason: reason,
          requestId: const Uuid().v4(),
        ),
  );

  Future<ActionOutcome> rate(ReviewRow row, int score, {String? comment}) =>
      _run(() async {
        if (row.kind == ReviewKind.asset) {
          await _review.rateAsset(row.id, score, comment: comment);
        } else {
          try {
            await _review.rate(row.id, score, comment: comment);
          } on StudioAlreadyDone {
            // Rated already (another device): fine.
          }
        }
      });

  Future<ActionOutcome> defer(String versionId, {bool undo = false}) =>
      _run(() async {
        await _ref
            .read(reviewWsRepositoryProvider)
            .rateDefer(versionId, undo: undo);
      });

  Future<ActionOutcome> comment(String versionId, String body) =>
      _run(() async {
        await _review.comment(versionId, body, requestId: const Uuid().v4());
      });
}

final reviewWsActionsProvider = Provider<ReviewWsActions>(
  (ref) => ReviewWsActions(ref),
);
