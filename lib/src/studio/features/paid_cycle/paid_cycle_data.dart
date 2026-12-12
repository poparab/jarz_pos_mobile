import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:uuid/uuid.dart';

import '../../core/network/studio_api.dart';
import '../../core/roles/studio_role.dart';
import '../../data/models/studio_enums.dart';
import '../../data/models/studio_models.dart';
import '../calendar/state/cairo_format.dart';
import '../calendar/state/cairo_time.dart';
import '../session/state/studio_session_notifier.dart';

/// The paid cycle's calls (contract 1.15): Ali's call on a creative, a
/// variation from a winner, a remake from a reference, What's winning and the
/// link-health read.
class PaidCycleRepository {
  PaidCycleRepository(this._api);
  final StudioApi _api;

  Future<StudioPiece> decide(
    String pieceId,
    AdDecision kind, {
    String? reason,
  }) => _api.paidCreativeDecide(
    pieceId: pieceId,
    decision: switch (kind) {
      AdDecision.taken => 'take',
      AdDecision.refused => 'refuse',
      AdDecision.editAsked => 'ask_edit',
      AdDecision.unknown => 'take',
    },
    reason: reason,
    requestId: const Uuid().v4(),
  );

  Future<StudioPiece> variationFrom(
    String pieceId,
    String brief, {
    String? use,
  }) => _api.piecesVariationFrom(
    pieceId: pieceId,
    brief: brief,
    use: use,
    requestId: const Uuid().v4(),
  );

  Future<StudioPiece> remake(
    String referenceId,
    String whyItWon, {
    String? brief,
    String? use,
  }) => _api.referencesRemake(
    referenceId: referenceId,
    whyItWon: whyItWon,
    brief: brief,
    use: use,
    requestId: const Uuid().v4(),
  );

  Future<Winning> winning({int? days, WinningBy? by}) =>
      _api.resultsWinning(days: days, by: by?.wire);

  Future<LinkHealth> linkHealth() => _api.resultsLinkHealth();
}

final paidCycleRepositoryProvider = Provider<PaidCycleRepository>(
  (ref) => PaidCycleRepository(ref.watch(studioApiProvider)),
);

/// The founder and the marketing lead make Ali's call and read What's
/// winning; nobody else sees those buttons (the bot never uses the app).
final canDecideAdsProvider = Provider<bool>((ref) {
  final role = ref.watch(studioSessionProvider).valueOrNull?.primaryRole;
  return role == StudioRole.founder || role == StudioRole.lead;
});

/// The days the What's winning view can look back.
const winningDays = [30, 60, 90];

typedef WinningQuery = ({int days, WinningBy by});

final winningProvider = FutureProvider.autoDispose
    .family<Winning, WinningQuery>(
      (ref, q) => ref
          .watch(paidCycleRepositoryProvider)
          .winning(days: q.days, by: q.by),
    );

final linkHealthProvider = FutureProvider.autoDispose<LinkHealth>(
  (ref) => ref.watch(paidCycleRepositoryProvider).linkHealth(),
);

// ------------------------------------------------------------------ logic

/// The few piece fields the paid cycle reads, from a list row
/// ([PieceSummary]) or from the piece itself ([StudioPiece]): the same widgets
/// serve a card and the panel.
class PaidPiece {
  const PaidPiece({
    required this.id,
    required this.stage,
    this.use,
    this.useLane,
    this.rejected,
    this.adDecision,
    this.paidResult,
    this.origin,
    this.parentPiece,
    this.whyItWon,
    this.waitingFor,
  });

  factory PaidPiece.fromSummary(PieceSummary p) => PaidPiece(
    id: p.id,
    stage: p.stage,
    use: p.use,
    useLane: p.useLane,
    rejected: p.rejected,
    adDecision: p.adDecision,
    paidResult: p.paidResult,
    origin: p.origin,
    parentPiece: p.parentPiece,
    whyItWon: p.whyItWon,
    waitingFor: p.waitingFor,
  );

  factory PaidPiece.fromPiece(StudioPiece p) => PaidPiece(
    id: p.id,
    stage: p.stage,
    use: p.use,
    useLane: p.useLane,
    rejected: p.rejected,
    adDecision: p.adDecision,
    paidResult: p.paidResult,
    origin: p.origin,
    parentPiece: p.parentPiece,
    whyItWon: p.whyItWon,
    waitingFor: p.waitingFor,
  );

  final String id;
  final PieceStage stage;
  final PieceUse? use;
  final UseLane? useLane;
  final String? rejected;
  final AdDecisionInfo? adDecision;
  final PaidResult? paidResult;
  final PieceOrigin? origin;
  final String? parentPiece;
  final String? whyItWon;
  final WaitingFor? waitingFor;

  bool get isWinner => paidResult?.verdict == PaidVerdict.winner;
}

bool _isPaidUse(PaidPiece p) {
  final lane = p.useLane;
  if (lane == UseLane.paid || lane == UseLane.both) return true;
  // An older server sends no lane: read it from the use.
  if (lane == null || lane == UseLane.unknown) {
    return p.use == PieceUse.paidOnly ||
        p.use == PieceUse.feedPaid ||
        p.use == PieceUse.trialPaid;
  }
  return false;
}

/// Whether Ali has refused this piece for ads, or asked for an edit.
bool leftForAds(PaidPiece p) {
  final d = p.adDecision?.decision;
  return d == AdDecision.refused || d == AdDecision.editAsked;
}

/// Pieces that may go to ads: their use includes paid, they are Approved,
/// Scheduled, Posted or Read (Read: it posted and its results were read, so it
/// is still usable), they are not Rejected, and Ali has not refused them or
/// asked for an edit ("For ads" leaves those out).
bool paidPieceCanGoToAds(PaidPiece p) {
  if (p.rejected != null || p.stage == PieceStage.rejected) return false;
  if (p.stage != PieceStage.approved &&
      p.stage != PieceStage.scheduled &&
      p.stage != PieceStage.posted &&
      p.stage != PieceStage.read) {
    return false;
  }
  if (leftForAds(p)) return false;
  return _isPaidUse(p);
}

bool pieceCanGoToAds(PieceSummary p) =>
    paidPieceCanGoToAds(PaidPiece.fromSummary(p));

/// Who made the call, as a name.
String? adDecisionBy(AdDecisionInfo d) => d.by?.fullName;

/// A whole-number amount of money, "4120".
String egp(num v) => v.round().toString();

/// "11 Dec" in the reader's language, or null for no date.
String? dayText(String? iso, bool ar) {
  final d = CairoTime.parse(iso);
  return d == null ? null : CairoFormat.dayMonth(d, ar);
}
