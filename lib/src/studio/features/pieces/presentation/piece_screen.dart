import '../../../shared/studio_chips.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import '../../../core/l10n/studio_labels.dart';
import 'package:uuid/uuid.dart';

import '../../../core/l10n/studio_strings.dart';
import '../../../core/router/studio_screen.dart';
import '../../../core/theme/studio_status_colors.dart' as theme;
import '../../../core/theme/studio_theme.dart';
import '../../../core/theme/studio_tokens.dart';
import '../../../data/models/studio_enums.dart';
import '../../../data/models/studio_models.dart';
import '../../../data/studio_error.dart';
import '../../../shared/media_row.dart';
import '../../../shared/media/studio_media_widgets.dart';
import '../../../shared/studio_async_view.dart';
import '../../../shared/verdict_badge.dart';
import '../../../shared/view_edit_scaffold.dart';
import '../../calendar/presentation/calendar_widgets.dart';
import '../../calendar/state/cairo_format.dart';
import '../../calendar/state/cairo_time.dart';
import '../../paid_cycle/presentation/panel_section.dart';
import '../../review/presentation/review_helpers.dart' show versionMedia;
import '../data/pieces_repository.dart';
import '../pieces_strings.dart';
import '../state/piece_filters.dart';
import 'add_version_screen.dart';
import 'piece_edit_screen.dart';
import 'piece_panel_parts.dart';
import 'piece_widgets.dart';

/// The piece screen (`/pieces/:id`): where the piece is, what happens next and
/// who has it, then everything about it. Buttons come only from the piece's
/// `actions` and `next_moves`.
class PieceScreen extends ConsumerStatefulWidget {
  const PieceScreen({super.key, required this.pieceId, this.panel});

  final String pieceId;

  /// Set when the piece is drawn as a panel inside a tab (Make, Library,
  /// Plan): no app bar of its own, links stay in the tab, and a piece In
  /// review shows "Waiting for: founder" with a button to Review in place of
  /// the moves that approve.
  final PanelHost? panel;

  @override
  ConsumerState<PieceScreen> createState() => _PieceScreenState();
}

class _PieceScreenState extends ConsumerState<PieceScreen> {
  bool _busy = false;
  bool _fullHistory = false;

  PieceNotifier get _notifier =>
      ref.read(pieceProvider(widget.pieceId).notifier);

  /// Runs a write, then says what happened in plain words.
  Future<void> _run(
    Future<void> Function() op, {
    required String done,
    StudioPiece? piece,
  }) async {
    final s = PiecesStrings.of(context);
    setState(() => _busy = true);
    try {
      await op();
      widget.panel?.onChanged?.call();
      if (mounted) showSnack(context, done);
    } on StudioGateFailed catch (e) {
      if (!mounted) return;
      await showGateProblemsSheet(
        context,
        problems: e.problems,
        message: e.message,
        fixFor: piece == null ? null : (p) => _fixFor(p, piece),
      );
    } on StudioNotFound {
      if (mounted) {
        showSnack(context, s.gone);
        context.go(widget.panel?.closePath ?? '/pieces');
      }
    } on StudioNotPermitted catch (e) {
      // The actions were stale: show the message and reload.
      if (mounted) showSnack(context, s.error(e));
      await _notifier.refresh();
    } catch (e) {
      if (mounted) showSnack(context, s.error(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  /// Where a refused move can be fixed, when we can tell from the problem.
  VoidCallback? _fixFor(StudioProblem p, StudioPiece piece) {
    final code = p.code.toLowerCase();
    final version = piece.currentVersion;
    bool has(List<String> words) => words.any(code.contains);
    if (version != null &&
        has(['version', 'review', 'approv', 'file', 'caption', 'verdict'])) {
      return () => context.push(
        widget.panel?.versionPath(version.id) ?? '/versions/${version.id}',
      );
    }
    if (has(['shoot', 'shot'])) {
      final shot = piece.shots.isEmpty ? null : piece.shots.first;
      return () =>
          context.push(shot == null ? '/shoots' : '/shoots/${shot.shootId}');
    }
    if (piece.actions.contains('edit') &&
        has(['script', 'label', 'voice', 'title', 'copy', 'flavour', 'line'])) {
      return () => _edit(piece);
    }
    return null;
  }

  Future<void> _edit(StudioPiece piece) async {
    await Navigator.of(context, rootNavigator: true).push<void>(
      MaterialPageRoute(builder: (_) => PieceEditScreen(pieceId: piece.id)),
    );
  }

  Future<void> _move(StudioPiece piece, Move m) async {
    final s = PiecesStrings.of(context);
    String? reason;
    String? skip;
    if (m.needs == MoveNeeds.reason) {
      reason = await askText(context, title: m.label, label: s.reasonLabel);
      if (reason == null) return;
    } else if (m.needs == MoveNeeds.skipShootReason) {
      skip = await askText(
        context,
        title: m.label,
        label: s.skipShootReasonLabel,
      );
      if (skip == null) return;
    }
    if (!mounted) return;
    final target = stageName(context, m.to);
    await _run(
      () => _notifier.move(
        m.to.wire,
        reason: reason,
        skipShootReason: skip,
        requestId: const Uuid().v4(),
      ),
      done: s.movedTo(target),
      piece: piece,
    );
  }

  Future<void> _park(StudioPiece piece) async {
    final s = PiecesStrings.of(context);
    final reason = await askText(
      context,
      title: s.parkTitle,
      explain: s.parkExplain,
      label: s.reasonLabel,
    );
    if (reason == null) return;
    await _run(
      () => _notifier.park(reason, requestId: const Uuid().v4()),
      done: s.parkedDone,
    );
  }

  Future<void> _unpark() async {
    final s = PiecesStrings.of(context);
    await _run(
      () => _notifier.unpark(requestId: const Uuid().v4()),
      done: s.unparkedDone,
    );
  }

  /// Rejecting or bringing a piece back moves it between the lists and the
  /// Rejected fold: every list reads again.
  void _refreshLists() {
    ref.invalidate(pieceBoardProvider);
    ref.invalidate(parkedPiecesProvider);
    ref.invalidate(rejectedPiecesProvider);
    ref.invalidate(pieceListProvider);
    ref.invalidate(readyViewProvider);
    ref.invalidate(thisWeekProvider);
  }

  Future<void> _reject(StudioPiece piece) async {
    final s = PiecesStrings.of(context);
    final reason = await askText(
      context,
      title: s.rejectTitle,
      explain: s.rejectExplain,
      label: s.reasonLabel,
      requiredMessage: s.reasonNeeded,
      confirmLabel: s.reject,
      cancelLabel: s.cancel,
    );
    if (reason == null) return;
    await _run(
      () => _notifier.reject(reason, requestId: const Uuid().v4()),
      done: s.rejectedDone,
    );
    // The board, the list and the folds read again without it.
    _refreshLists();
  }

  Future<void> _unreject(StudioPiece piece) async {
    final s = PiecesStrings.of(context);
    final reason = await askText(
      context,
      title: s.unrejectTitle,
      explain: s.unrejectExplain,
      label: s.reasonLabel,
      requiredMessage: s.reasonNeeded,
      confirmLabel: s.unreject,
      cancelLabel: s.cancel,
    );
    if (reason == null) return;
    await _run(
      () => _notifier.unreject(reason, requestId: const Uuid().v4()),
      done: s.unrejectedDone,
    );
    _refreshLists();
  }

  @override
  Widget build(BuildContext context) {
    final t = StudioStrings.of(context);
    final value = ref.watch(pieceProvider(widget.pieceId));
    final copy = t.screen(StudioScreen.piece);
    final piece = value.valueOrNull;
    final canEdit =
        piece != null &&
        (piece.actions.contains('edit') || piece.actions.contains('assign'));

    final host = widget.panel;
    final body = StudioAsyncView<StudioPiece>(
      value: value,
      onRetry: () => _notifier.refresh(),
      isEmpty: (_) => false,
      empty: StudioEmptyConfig(
        purpose: copy.purpose,
        firstStep: copy.firstStep,
      ),
      builder: (context, p) => RefreshIndicator(
        onRefresh: _notifier.refresh,
        child: ListView(
          key: const ValueKey('piece-body'),
          padding: const EdgeInsets.all(StudioSpacing.gutter),
          children: [
            _Header(piece: p, showUse: host != null),
            if (host != null && p.stage == PieceStage.inReview)
              WaitingForBanner(piece: p, host: host),
            if (host == null && p.stage == PieceStage.inReview)
              _ReviewStrip(piece: p),
            PaidCyclePanelSection(
              piece: p,
              onChanged: host?.onChanged,
              openPiece: (id) {
                final base = host?.closePath ?? '/pieces';
                if (base.startsWith('/library')) return '/library/piece/$id';
                if (base.startsWith('/make')) return '/make/piece/$id';
                if (base.startsWith('/plan')) return '/library/piece/$id';
                return '/pieces/$id';
              },
            ),
            _NextCard(
              piece: p,
              busy: _busy,
              hideApproving: host != null,
              onMove: (m) => _move(p, m),
              onPark: () => _park(p),
              onUnpark: _unpark,
              onReject: () => _reject(p),
              onUnreject: () => _unreject(p),
            ),
            _Labels(piece: p),
            _ScriptBlock(piece: p),
            if (host != null)
              VersionPager(piece: p, host: host)
            else
              _Versions(piece: p),
            _Shots(piece: p),
            _Posts(piece: p),
            _Results(piece: p),
            _History(
              piece: p,
              full: _fullHistory,
              onShowFull: () => setState(() => _fullHistory = true),
            ),
            const SizedBox(height: StudioSpacing.xxl),
          ],
        ),
      ),
    );
    if (host != null) {
      return Material(
        color: Theme.of(context).scaffoldBackgroundColor,
        child: Column(
          children: [
            PanelBar(
              title: piece == null
                  ? copy.title
                  : pieceTitleText(context, piece.title, piece.titleAr),
              closePath: host.closePath,
              onEdit: canEdit ? () => _edit(piece) : null,
            ),
            Expanded(child: body),
          ],
        ),
      );
    }
    return ViewEditScaffold(
      title: piece == null
          ? copy.title
          : pieceTitleText(context, piece.title, piece.titleAr),
      screen: StudioScreen.piece,
      parentRoute: '/pieces',
      onEdit: canEdit ? () => _edit(piece) : null,
      body: body,
    );
  }
}

// ------------------------------------------------------------------ header

class _Header extends StatelessWidget {
  const _Header({required this.piece, this.showUse = false});
  final StudioPiece piece;
  final bool showUse;

  @override
  Widget build(BuildContext context) {
    final s = PiecesStrings.of(context);
    final textTheme = Theme.of(context).textTheme;
    final verdict = switch (piece.verdict?.label) {
      VerdictLabel.rUN => theme.Verdict.run,
      VerdictLabel.fIX => theme.Verdict.fix,
      VerdictLabel.dROP => theme.Verdict.drop,
      _ => null,
    };
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _HeaderThumb(piece: piece),
            const SizedBox(width: StudioSpacing.md),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    pieceTitleText(context, piece.title, piece.titleAr),
                    key: const ValueKey('piece-title'),
                    style: textTheme.titleLarge,
                  ),
                  const SizedBox(height: StudioSpacing.xs),
                  Wrap(
                    spacing: StudioSpacing.sm,
                    runSpacing: StudioSpacing.xs,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      KeyedSubtree(
                        key: const ValueKey('piece-stage'),
                        child: stageChipFor(piece.stage),
                      ),
                      if (showUse && piece.use != null)
                        UseChip(use: piece.use!),
                      if (verdict != null) VerdictBadge(verdict: verdict),
                      Text(
                        piece.legacyId ?? piece.id,
                        style: StudioTextStyles.caption,
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ],
        ),
        if (piece.stage == PieceStage.rejected)
          Padding(
            padding: const EdgeInsets.only(top: StudioSpacing.md),
            child: _RejectedBanner(piece: piece),
          ),
        if (piece.parked != null)
          Padding(
            padding: const EdgeInsets.only(top: StudioSpacing.md),
            child: Container(
              key: const ValueKey('parked-banner'),
              padding: const EdgeInsets.all(StudioSpacing.md),
              decoration: BoxDecoration(
                color: StudioColors.blushPale,
                borderRadius: BorderRadius.circular(StudioRadii.md),
                border: Border.all(color: StudioColors.border),
              ),
              child: Row(
                children: [
                  const Icon(Icons.pause_circle_outline),
                  const SizedBox(width: StudioSpacing.sm),
                  Expanded(child: Text(s.parkedWhy(piece.parked!))),
                ],
              ),
            ),
          ),
      ],
    );
  }
}

/// The version whose media the piece shows: the current one, else the newest.
PieceVersion? _shownVersion(StudioPiece piece) {
  if (piece.versions.isEmpty) return null;
  for (final v in piece.versions) {
    if (v.isCurrent) return v;
  }
  return piece.versions.reduce((a, b) => a.versionNo >= b.versionNo ? a : b);
}

/// Everything to open full screen from the piece: the shown version's files
/// or frames in order, else the piece's own picture.
List<StudioMedia> _pieceMedia(StudioPiece piece) {
  final v = _shownVersion(piece);
  final media = v == null ? const <StudioMedia>[] : versionMedia(v);
  if (media.isNotEmpty) return media;
  final own = piece.picture ?? piece.currentVersion?.thumb;
  return own == null ? const [] : [own];
}

/// The header picture. Tapping it opens every file of the shown version in the
/// full-screen viewer, so a carousel is one tap away.
class _HeaderThumb extends StatelessWidget {
  const _HeaderThumb({required this.piece});
  final StudioPiece piece;

  @override
  Widget build(BuildContext context) {
    final s = PiecesStrings.of(context);
    final all = _pieceMedia(piece);
    final canOpen = all.isNotEmpty;
    final radius = BorderRadius.circular(StudioRadii.sm);
    return Semantics(
      button: canOpen,
      label: canOpen ? s.openMedia : null,
      child: InkWell(
        key: const ValueKey('piece-thumb'),
        borderRadius: radius,
        onTap: canOpen
            ? () => openStudioMediaViewer(context, items: all)
            : null,
        child: Stack(
          children: [
            StudioThumb(
              media: piece.picture ?? piece.currentVersion?.thumb,
              width: 72,
              height: 90,
              radius: radius,
            ),
            if (all.length > 1)
              PositionedDirectional(
                top: 4,
                end: 4,
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 5,
                    vertical: 1,
                  ),
                  decoration: BoxDecoration(
                    color: const Color(0xB3000000),
                    borderRadius: BorderRadius.circular(StudioRadii.pill),
                  ),
                  child: Text(
                    '${all.length}',
                    semanticsLabel: s.mediaCount(all.length),
                    style: const TextStyle(color: Colors.white, fontSize: 11),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

/// While a piece is In review: the files being reviewed, in order, right under
/// the header. Each opens the full-screen viewer at that file.
class _ReviewStrip extends StatelessWidget {
  const _ReviewStrip({required this.piece});
  final StudioPiece piece;

  @override
  Widget build(BuildContext context) {
    final v = _shownVersion(piece);
    final media = v == null ? const <StudioMedia>[] : versionMedia(v);
    if (media.isEmpty) return const SizedBox.shrink();
    final s = PiecesStrings.of(context);
    return Padding(
      padding: const EdgeInsets.only(top: StudioSpacing.md),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            s.reviewMediaTitle,
            style: Theme.of(context).textTheme.titleSmall,
          ),
          const SizedBox(height: StudioSpacing.sm),
          SizedBox(
            height: 150,
            child: ListView.separated(
              key: const ValueKey('review-strip'),
              scrollDirection: Axis.horizontal,
              itemCount: media.length,
              separatorBuilder: (_, _) =>
                  const SizedBox(width: StudioSpacing.sm),
              itemBuilder: (context, i) {
                final radius = BorderRadius.circular(StudioRadii.sm);
                return Semantics(
                  button: true,
                  label: s.openSlide(i + 1),
                  child: InkWell(
                    key: ValueKey('review-slide-$i'),
                    borderRadius: radius,
                    onTap: () => openStudioMediaViewer(
                      context,
                      items: media,
                      initialIndex: i,
                    ),
                    child: StudioThumb(
                      media: media[i],
                      width: 120,
                      height: 150,
                      radius: radius,
                    ),
                  ),
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}

/// The terminal "Rejected" banner: the reason, who and when. Nothing on the
/// piece can be changed from here; only the founder's Un-reject (in the next
/// card) brings it back.
class _RejectedBanner extends StatelessWidget {
  const _RejectedBanner({required this.piece});
  final StudioPiece piece;

  @override
  Widget build(BuildContext context) {
    final s = PiecesStrings.of(context);
    final ar = isArabic(context);
    final textTheme = Theme.of(context).textTheme;
    final who = piece.rejectedBy;
    final when = CairoFormat.stamp(piece.rejectedAt, ar);
    return Container(
      key: const ValueKey('rejected-banner'),
      padding: const EdgeInsets.all(StudioSpacing.md),
      decoration: BoxDecoration(
        color: const Color(0xFFF3F1F4),
        borderRadius: BorderRadius.circular(StudioRadii.md),
        border: Border.all(color: StudioColors.border),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Icon(Icons.block, color: StudioColors.plumMuted),
          const SizedBox(width: StudioSpacing.sm),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(s.rejectedBanner, style: textTheme.titleSmall),
                if (piece.rejected != null && piece.rejected!.isNotEmpty)
                  Text(piece.rejected!, key: const ValueKey('rejected-reason')),
                if (who != null || when.isNotEmpty)
                  Text(
                    s.rejectedBy(who ?? '', when),
                    key: const ValueKey('rejected-by'),
                    style: textTheme.bodySmall,
                  ),
                const SizedBox(height: StudioSpacing.xs),
                Text(s.rejectedTerminal, style: textTheme.bodySmall),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

String? _slotDay(String? iso, bool ar) {
  final day = CairoTime.parse(iso);
  return day == null ? null : CairoFormat.dayMonth(day, ar);
}

class _NextCard extends StatelessWidget {
  const _NextCard({
    required this.piece,
    required this.busy,
    required this.onMove,
    required this.onPark,
    required this.onUnpark,
    required this.onReject,
    required this.onUnreject,
    this.hideApproving = false,
  });

  /// In a panel: a piece In review shows no move that approves or sends it on
  /// (Approve lives in Review only).
  final bool hideApproving;

  final StudioPiece piece;
  final bool busy;
  final ValueChanged<Move> onMove;
  final VoidCallback onPark;
  final VoidCallback onUnpark;
  final VoidCallback onReject;
  final VoidCallback onUnreject;

  @override
  Widget build(BuildContext context) {
    final s = PiecesStrings.of(context);
    final ar = isArabic(context);
    final textTheme = Theme.of(context).textTheme;
    final canMove = piece.actions.contains('move');
    final moves = !canMove
        ? const <Move>[]
        : [
            for (final m in piece.nextMoves)
              if (!(hideApproving &&
                  piece.stage == PieceStage.inReview &&
                  const {
                    PieceStage.approved,
                    PieceStage.scheduled,
                    PieceStage.posted,
                    PieceStage.read,
                  }.contains(m.to)))
                m,
          ];
    final due = CairoTime.parse(piece.dueDate);
    final who = piece.assignee != null
        ? s.withPerson(piece.assignee!.fullName)
        : (piece.assigneeTeam != null &&
              piece.assigneeTeam != OwnerTeam.unknown)
        ? s.withTeam(piece.assigneeTeam!)
        : s.withNobody;

    return Card(
      key: const ValueKey('next-card'),
      margin: const EdgeInsets.only(top: StudioSpacing.lg),
      child: Padding(
        padding: const EdgeInsets.all(StudioSpacing.lg),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(s.pieceNext, style: textTheme.titleMedium),
            const SizedBox(height: StudioSpacing.sm),
            Text(
              [
                who,
                due != null ? s.dueOn(CairoFormat.dayMonth(due, ar)) : s.noDue,
              ].join(' · '),
              key: const ValueKey('next-who'),
            ),
            Padding(
              padding: const EdgeInsets.only(top: StudioSpacing.xs),
              child: Text(
                s.stageNext(
                  piece.stage,
                  who:
                      piece.assignee?.fullName ??
                      (piece.assigneeTeam != null &&
                              piece.assigneeTeam != OwnerTeam.unknown
                          ? s.team(piece.assigneeTeam!)
                          : null),
                  parkedReason: piece.parked,
                  sentBack:
                      piece.currentVersion?.reviewOutcome == ReviewOutcome.fix,
                  reason: piece.versions
                      .where((v) => v.isCurrent)
                      .map((v) => v.reviewReason)
                      .firstOrNull,
                  slot: _slotDay(piece.nextPost?.slotTime, ar),
                  byHand: piece.nextPost?.postingMode == PostingMode.byHand,
                ),
                key: const ValueKey('next-stage'),
              ),
            ),
            if (piece.blocked != null)
              Padding(
                padding: const EdgeInsets.only(top: StudioSpacing.xs),
                child: Text(
                  s.waitingOn(piece.blocked!.reason),
                  key: const ValueKey('next-waiting'),
                  style: textTheme.bodyMedium?.copyWith(
                    color: StudioColors.warning,
                  ),
                ),
              ),
            if (moves.isEmpty && piece.parked == null)
              Padding(
                padding: const EdgeInsets.only(top: StudioSpacing.sm),
                child: Text(s.nextNothing, style: textTheme.bodySmall),
              ),
            for (final m in moves)
              Padding(
                padding: const EdgeInsets.only(top: StudioSpacing.md),
                child: m.enabled
                    ? SizedBox(
                        width: double.infinity,
                        child: m.kind == MoveKind.back
                            ? OutlinedButton(
                                key: ValueKey('move-${m.to.wire}'),
                                onPressed: busy ? null : () => onMove(m),
                                child: Text(_moveLabel(context, m)),
                              )
                            : FilledButton(
                                key: ValueKey('move-${m.to.wire}'),
                                onPressed: busy ? null : () => onMove(m),
                                child: Text(_moveLabel(context, m)),
                              ),
                      )
                    : Column(
                        key: ValueKey('move-blocked-${m.to.wire}'),
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              const Icon(Icons.lock_outline, size: 16),
                              const SizedBox(width: StudioSpacing.xs),
                              Text(m.label, style: textTheme.titleSmall),
                            ],
                          ),
                          if (m.problems.isNotEmpty) ...[
                            const SizedBox(height: StudioSpacing.xs),
                            Text(s.whyNotYet, style: textTheme.bodySmall),
                            const SizedBox(height: StudioSpacing.xs),
                            ProblemChecklist(problems: m.problems),
                          ],
                        ],
                      ),
              ),
            if (piece.actions.contains('reject') ||
                piece.actions.contains('unreject'))
              Padding(
                padding: const EdgeInsets.only(top: StudioSpacing.md),
                child: Wrap(
                  spacing: StudioSpacing.sm,
                  children: [
                    if (piece.actions.contains('reject'))
                      OutlinedButton.icon(
                        key: const ValueKey('reject'),
                        icon: const Icon(Icons.block),
                        onPressed: busy ? null : onReject,
                        label: Text(s.reject),
                      ),
                    if (piece.actions.contains('unreject'))
                      OutlinedButton.icon(
                        key: const ValueKey('unreject'),
                        icon: const Icon(Icons.undo),
                        onPressed: busy ? null : onUnreject,
                        label: Text(s.unreject),
                      ),
                  ],
                ),
              ),
            if (piece.actions.contains('park') ||
                piece.actions.contains('unpark'))
              Padding(
                padding: const EdgeInsets.only(top: StudioSpacing.md),
                child: Wrap(
                  spacing: StudioSpacing.sm,
                  children: [
                    if (piece.actions.contains('park'))
                      OutlinedButton.icon(
                        key: const ValueKey('park'),
                        icon: const Icon(Icons.pause_circle_outline),
                        onPressed: busy ? null : onPark,
                        label: Text(s.park),
                      ),
                    if (piece.actions.contains('unpark'))
                      OutlinedButton.icon(
                        key: const ValueKey('unpark'),
                        icon: const Icon(Icons.play_circle_outline),
                        onPressed: busy ? null : onUnpark,
                        label: Text(s.unpark),
                      ),
                  ],
                ),
              ),
          ],
        ),
      ),
    );
  }
}

// ------------------------------------------------------------------ labels

class _Labels extends StatelessWidget {
  const _Labels({required this.piece});
  final StudioPiece piece;

  @override
  Widget build(BuildContext context) {
    final s = PiecesStrings.of(context);
    final chips = <String>[
      s.format(piece.format),
      if (piece.use != null && piece.use != PieceUse.unknown) s.use(piece.use!),
      if (piece.persona != null && piece.persona != Persona.unknown)
        s.persona(piece.persona!),
      if (piece.situation != null && piece.situation != Situation.unknown)
        s.situation(piece.situation!),
      if (piece.layer != null && piece.layer != ContentLayer.unknown)
        s.layer(piece.layer!),
      if (piece.level != null) '${s.fieldLevel} ${piece.level}',
      if (piece.series != null && piece.series!.isNotEmpty) piece.series!,
      if (piece.route != null && piece.route != ProdRoute.unknown)
        s.route(piece.route!),
      for (final f in piece.flavours) f.name,
    ].where((c) => c.isNotEmpty).toList();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SectionTitle(s.sectionLabels),
        Wrap(
          key: const ValueKey('piece-labels'),
          spacing: StudioSpacing.sm,
          runSpacing: StudioSpacing.sm,
          children: [for (final c in chips) StudioLabelChip(c)],
        ),
      ],
    );
  }
}

// ------------------------------------------------------------------ script

class _ScriptBlock extends StatelessWidget {
  const _ScriptBlock({required this.piece});
  final StudioPiece piece;

  @override
  Widget build(BuildContext context) {
    final s = PiecesStrings.of(context);
    final sc = piece.script;
    final textTheme = Theme.of(context).textTheme;
    final hasAny =
        sc.lines.isNotEmpty ||
        (sc.opening?.isNotEmpty ?? false) ||
        (sc.screenAr?.isNotEmpty ?? false) ||
        (sc.screenEn?.isNotEmpty ?? false) ||
        (sc.notes?.isNotEmpty ?? false) ||
        (piece.ownText?.isNotEmpty ?? false) ||
        (piece.adCopy?.isNotEmpty ?? false);

    Widget labelled(String label, String? text, {bool rtl = false}) {
      if (text == null || text.isEmpty) return const SizedBox.shrink();
      return Padding(
        padding: const EdgeInsets.only(bottom: StudioSpacing.md),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(label, style: StudioTextStyles.caption),
            Text(text, textDirection: rtl ? TextDirection.rtl : null),
          ],
        ),
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SectionTitle(s.sectionScript),
        if (!hasAny)
          Text(
            s.noScript,
            key: const ValueKey('script-empty'),
            style: textTheme.bodySmall,
          )
        else
          Column(
            key: const ValueKey('script-block'),
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              labelled(s.opening, sc.opening),
              labelled(s.length, sc.length),
              for (final l in sc.lines)
                Padding(
                  padding: const EdgeInsets.only(bottom: StudioSpacing.sm),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      SizedBox(
                        width: 56,
                        child: Text(
                          [
                            if (l.t != null) l.t!,
                            s.scriptLang(l.lang),
                          ].where((x) => x.isNotEmpty).join('\n'),
                          style: StudioTextStyles.caption,
                        ),
                      ),
                      Expanded(
                        child: Text(
                          l.line,
                          textDirection: l.lang == ScriptLang.ar
                              ? TextDirection.rtl
                              : null,
                        ),
                      ),
                    ],
                  ),
                ),
              labelled(s.onScreenAr, sc.screenAr, rtl: true),
              labelled(s.onScreenEn, sc.screenEn),
              labelled(s.notes, sc.notes),
              labelled(s.ownText, piece.ownText),
              labelled(s.adCopy, piece.adCopy),
              if (sc.holds.isNotEmpty) labelled(s.holds, sc.holds.join(', ')),
            ],
          ),
      ],
    );
  }
}

// ---------------------------------------------------------------- versions

class _Versions extends StatelessWidget {
  const _Versions({required this.piece});
  final StudioPiece piece;

  @override
  Widget build(BuildContext context) {
    final s = PiecesStrings.of(context);
    final versions = [...piece.versions]
      ..sort((a, b) => b.versionNo.compareTo(a.versionNo));
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SectionTitle(s.sectionVersions),
        if (piece.actions.contains('add_version'))
          Align(
            alignment: AlignmentDirectional.centerStart,
            child: FilledButton.tonalIcon(
              key: const ValueKey('add-version'),
              onPressed: () => context.push('/pieces/${piece.id}/add-version'),
              icon: const Icon(Icons.add),
              label: Text(
                piece.format == PieceFormat.story
                    ? AddVersionStrings.of(context).buttonFrames
                    : AddVersionStrings.of(context).button,
              ),
            ),
          ),
        if (versions.isEmpty)
          Text(s.noVersions, style: Theme.of(context).textTheme.bodySmall),
        for (final v in versions)
          StudioMediaRow(
            key: ValueKey('version-${v.id}'),
            media: v.files.isEmpty
                ? (v.frames.isEmpty ? null : v.frames.first.asset.media)
                : v.files.first.media,
            title: [
              s.versionNo(v.versionNo),
              if (v.isCurrent) s.currentVersion,
            ].join(' · '),
            subtitle: s.versionStatus(v),
            trailing: const Icon(Icons.chevron_right),
            onTap: () => context.push('/versions/${v.id}'),
          ),
      ],
    );
  }
}

// ------------------------------------------------------------ shots, posts

class _Shots extends StatelessWidget {
  const _Shots({required this.piece});
  final StudioPiece piece;

  @override
  Widget build(BuildContext context) {
    final s = PiecesStrings.of(context);
    final ar = isArabic(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SectionTitle(s.sectionShots),
        if (piece.shots.isEmpty)
          Text(s.noShots, style: Theme.of(context).textTheme.bodySmall),
        for (final shot in piece.shots)
          ListTile(
            key: ValueKey('shot-${shot.id}'),
            dense: true,
            contentPadding: EdgeInsets.zero,
            leading: Icon(
              shot.done ? Icons.check_circle_outline : Icons.circle_outlined,
            ),
            title: Text(shot.what),
            subtitle: Text(
              [
                shot.shootTitle,
                if (CairoTime.parse(shot.shootDate) case final d?)
                  CairoFormat.dayMonth(d, ar),
              ].join(' · '),
            ),
            trailing: Text(s.openShoot, style: StudioTextStyles.caption),
            onTap: () => context.push('/shoots/${shot.shootId}'),
          ),
      ],
    );
  }
}

class _Posts extends StatelessWidget {
  const _Posts({required this.piece});
  final StudioPiece piece;

  @override
  Widget build(BuildContext context) {
    final s = PiecesStrings.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SectionTitle(s.sectionPosts),
        if (piece.posts.isEmpty)
          Text(s.noPosts, style: Theme.of(context).textTheme.bodySmall),
        for (final p in piece.posts) PostTile(post: p, showDate: true),
      ],
    );
  }
}

// ----------------------------------------------------------------- results

class _Results extends StatelessWidget {
  const _Results({required this.piece});
  final StudioPiece piece;

  @override
  Widget build(BuildContext context) {
    final s = PiecesStrings.of(context);
    final reads = piece.reads.where((r) => r.filed).toList();
    String n(int? v) => v == null ? '–' : '$v';
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SectionTitle(s.sectionResults),
        if (reads.isEmpty)
          Text(
            s.noResults,
            key: const ValueKey('results-empty'),
            style: Theme.of(context).textTheme.bodySmall,
          ),
        for (final r in reads)
          Card(
            margin: const EdgeInsets.only(bottom: StudioSpacing.sm),
            child: Padding(
              padding: const EdgeInsets.all(StudioSpacing.md),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    s.readBucket(r.bucket),
                    style: Theme.of(context).textTheme.titleSmall,
                  ),
                  const SizedBox(height: StudioSpacing.xs),
                  Wrap(
                    spacing: StudioSpacing.lg,
                    runSpacing: StudioSpacing.xs,
                    children: [
                      Text('${s.readReach}: ${n(r.reach)}'),
                      Text('${s.readViews}: ${n(r.views)}'),
                      Text('${s.readShares}: ${n(r.shares)}'),
                      Text('${s.readSaves}: ${n(r.saves)}'),
                      Text('${s.readLikes}: ${n(r.likes)}'),
                      Text('${s.readComments}: ${n(r.commentsCount)}'),
                    ],
                  ),
                ],
              ),
            ),
          ),
      ],
    );
  }
}

// ----------------------------------------------------------------- history

class _History extends ConsumerWidget {
  const _History({
    required this.piece,
    required this.full,
    required this.onShowFull,
  });

  final StudioPiece piece;
  final bool full;
  final VoidCallback onShowFull;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = PiecesStrings.of(context);
    final ar = isArabic(context);
    List<HistoryItem> items = piece.history;
    var loading = false;
    if (full) {
      final more = ref.watch(pieceHistoryProvider(piece.id));
      loading = more.isLoading;
      items = more.valueOrNull?.items ?? piece.history;
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SectionTitle(s.sectionHistory),
        if (items.isEmpty)
          Text(s.noHistory, style: Theme.of(context).textTheme.bodySmall),
        for (final h in items)
          ListTile(
            dense: true,
            contentPadding: EdgeInsets.zero,
            title: Text(h.summary),
            subtitle: Text('${h.by.fullName} · ${CairoFormat.stamp(h.at, ar)}'),
          ),
        if (loading) const LinearProgressIndicator(),
        if (!full && piece.history.isNotEmpty)
          TextButton(
            key: const ValueKey('history-full'),
            onPressed: onShowFull,
            child: Text(s.showFullHistory),
          ),
      ],
    );
  }
}

/// The text of a move button. The server sends `label` in English only
/// (`Piece.next_moves[].label`: "Back to To shoot"), so in Arabic it is built
/// here from the move's kind and its stage; in English the label is shown as
/// sent.
String _moveLabel(BuildContext context, Move m) {
  final labels = StudioLabels.of(context);
  if (!labels.ar) return m.label;
  // The stage with its own "to": «للتصوير», «للسكريبت», never «لـ للتصوير».
  final to = switch (m.to) {
    PieceStage.idea => 'للفكرة',
    PieceStage.script => 'للسكريبت',
    PieceStage.toShoot => 'للتصوير',
    PieceStage.toEdit => 'للمونتاج',
    PieceStage.inReview => 'للريفيو',
    _ => 'لمرحلة ${labels.pieceStage(m.to)}',
  };
  return switch (m.kind) {
    MoveKind.back => 'رجّعها $to',
    MoveKind.forward => 'انقلها $to',
    _ => m.label,
  };
}
