import 'package:flutter/material.dart';
import '../../../core/frame/studio_frame.dart';
import '../../review_ws/waiting_for_review.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:uuid/uuid.dart';

import '../../../core/roles/studio_role.dart';
import '../../../core/theme/studio_status_colors.dart' show postStateColors;
import '../../../core/theme/studio_theme.dart';
import '../../../core/theme/studio_tokens.dart';
import '../../../data/models/studio_enums.dart';
import '../../../shared/studio_toast.dart';
import '../../pieces/data/pieces_repository.dart';
import '../../pieces/pieces_strings.dart';
import '../../session/state/studio_session_notifier.dart';
import '../../today/data/today_repository.dart';
import '../calendar_strings.dart';
import '../data/calendar_repository.dart';
import 'post_slot_form.dart';

/// The ONE status a post shows (`post_state`, contract 1.12), as a coloured
/// pill with its plain word. A post being made also says at which stage.
/// The raw Draft and Checked words never get here.
class PostStateChip extends StatelessWidget {
  const PostStateChip({
    super.key,
    required this.state,
    this.stage,
    this.dense = false,
  });

  final PostState state;

  /// The piece stage while the post is being made (`post_stage`).
  final PieceStage? stage;

  /// Slimmer pill for the dense calendar list.
  final bool dense;

  @override
  Widget build(BuildContext context) {
    final colors = postStateColors[state]!;
    return Container(
      key: ValueKey('post-state-${state.wire}'),
      padding: EdgeInsets.symmetric(
        horizontal: dense ? StudioSpacing.sm : StudioSpacing.md,
        vertical: dense ? StudioSpacing.xxs : StudioSpacing.xs,
      ),
      decoration: BoxDecoration(
        color: colors.background,
        borderRadius: BorderRadius.circular(StudioRadii.pill),
      ),
      child: Text(
        PiecesStrings.of(context).postState(state, stage: stage),
        style: Theme.of(
          context,
        ).textTheme.labelMedium?.copyWith(color: colors.foreground),
      ),
    );
  }
}

/// Where a post goes (`where`): Feed (Instagram and TikTok), Trial reel,
/// Story or TikTok only. Replaces the two separate Instagram and TikTok
/// chips: a Feed post goes everywhere, so one word says it.
class PostWhereLabel extends StatelessWidget {
  const PostWhereLabel({super.key, required this.where});

  final PostWhere? where;

  @override
  Widget build(BuildContext context) {
    final w = where;
    if (w == null || w == PostWhere.unknown) return const SizedBox.shrink();
    return Text(
      PiecesStrings.of(context).postWhere(w),
      key: ValueKey('post-where-${w.wire}'),
      style: StudioTextStyles.caption,
    );
  }
}

/// The outline a post card wears so its state reads from across the room:
/// green once posted, red when it was missed or failed, blue while it is
/// scheduled or going out, amber while it waits for an Approve.
BorderSide? postStateBorder(PostState state) => switch (state) {
  PostState.posted => const BorderSide(color: Color(0xFF2B7A55), width: 3),
  PostState.missed ||
  PostState.failed => const BorderSide(color: StudioColors.danger, width: 3),
  PostState.scheduled ||
  PostState.sending => const BorderSide(color: Color(0xFF4A6CD4), width: 2),
  PostState.needsApproval => const BorderSide(
    color: Color(0xFFD9971A),
    width: 2,
  ),
  _ => null,
};

/// The buttons a card of a post that needs a move wears: Approve for the
/// founder when the post waits for an Approve, "Pick a new time" when its slot
/// was missed. Draws nothing for any other state.
class PostStateActions extends ConsumerStatefulWidget {
  const PostStateActions({
    super.key,
    required this.postId,
    required this.state,
    this.versionId,
  });

  final String postId;

  /// The version the post carries: where "Open in Review" lands.
  final String? versionId;
  final PostState state;

  @override
  ConsumerState<PostStateActions> createState() => _PostStateActionsState();
}

class _PostStateActionsState extends ConsumerState<PostStateActions> {
  bool _busy = false;

  Future<void> _approve() async {
    final s = PiecesStrings.of(context);
    final c = CalendarStrings.of(context);
    setState(() => _busy = true);
    try {
      await ref
          .read(calendarRepositoryProvider)
          .approveAll(widget.postId, requestId: const Uuid().v4());
      _refresh();
      showStudioToast(s.approvedPost);
    } catch (e) {
      showStudioToast(c.error(e), duration: studioErrorToastDuration);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _pickNewTime() async {
    final c = CalendarStrings.of(context);
    setState(() => _busy = true);
    try {
      final full = await ref
          .read(calendarRepositoryProvider)
          .post(widget.postId);
      if (!mounted) return;
      final saved = await showPostSlotForm(
        context,
        post: full,
        mode: SlotFormMode.move,
      );
      if (saved == true) _refresh();
    } catch (e) {
      showStudioToast(c.error(e), duration: studioErrorToastDuration);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  void _refresh() {
    ref.invalidate(calendarRangeProvider);
    ref.invalidate(postProvider);
    ref.invalidate(thisWeekProvider);
    ref.invalidate(readyViewProvider);
    ref.invalidate(pieceProvider);
    ref.invalidate(todayProvider);
  }

  @override
  Widget build(BuildContext context) {
    final s = PiecesStrings.of(context);
    final role = ref.watch(studioSessionProvider).valueOrNull?.primaryRole;
    final id = widget.postId;
    switch (widget.state) {
      case PostState.needsApproval when ref.watch(studioFrameOnProvider):
        // Approve lives only in Review when the new frame is on.
        return WaitingForReview(versionId: widget.versionId);
      case PostState.needsApproval when role == StudioRole.founder:
        return FilledButton.icon(
          key: ValueKey('approve-post-$id'),
          icon: const Icon(Icons.check, size: 18),
          onPressed: _busy ? null : _approve,
          label: Text(s.approvePost),
        );
      case PostState.missed
          when role == StudioRole.founder || role == StudioRole.lead:
        return OutlinedButton.icon(
          key: ValueKey('pick-new-time-$id'),
          icon: const Icon(Icons.schedule, size: 18),
          onPressed: _busy ? null : _pickNewTime,
          label: Text(s.pickNewTime),
        );
      default:
        return const SizedBox.shrink();
    }
  }
}
