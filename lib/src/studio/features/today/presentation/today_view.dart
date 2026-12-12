import '../../../shared/studio_chips.dart';
import '../../../shared/layout/studio_layout.dart';
import 'package:flutter/material.dart';
import '../../../core/frame/studio_frame.dart';
import '../../review_ws/waiting_for_review.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../shared/person_text.dart';
import 'package:go_router/go_router.dart';
import 'package:uuid/uuid.dart';

import '../../../core/l10n/studio_labels.dart';
import 'today_words.dart';
import '../../../core/l10n/studio_strings.dart';
import '../../../core/router/studio_screen.dart';
import '../../../core/roles/studio_role.dart' show StudioRole;
import '../../../core/theme/studio_tokens.dart';
import '../../../data/models/studio_enums.dart';
import '../../../data/models/studio_models.dart';
import '../../../shared/media/studio_media_widgets.dart';
import '../../../shared/studio_async_view.dart';
import '../../inbox/presentation/inbox_strings.dart';
import '../../inbox/presentation/ui_helpers.dart';
import '../../review/data/review_repository.dart';
import '../../session/state/studio_session_notifier.dart';
import '../../calendar/calendar_strings.dart';
import '../../calendar/data/calendar_repository.dart';
import '../../calendar/presentation/post_state_widgets.dart';
import '../../ideas/presentation/ideas_strings.dart';
import '../../ideas/presentation/my_ideas_screen.dart' show myIdeasPath;
import '../../pieces/presentation/piece_widgets.dart' show askText;
import '../../results/presentation/piece_results_screen.dart' show fileReadFlow;
import '../data/today_repository.dart';
import '../../../shared/studio_tr.dart';
import 'day_bar.dart';
import '../state/today_state.dart';
import 'task_form.dart';
import 'today_strings.dart';
import '../../../shared/studio_error_text.dart';
import '../../../shared/hide_stories.dart';
import '../../paid/presentation/paid_results_screen.dart';
import '../../library/presentation/library_snapshot_card.dart';
import '../../pieces/presentation/ready_card.dart';
import '../../../shared/posted_group.dart';
import '../../jobs/presentation/jobs_waiting_line.dart';

/// Whether the person may add tasks. The contract has no flag for it (only
/// the founder and the marketing lead may call `today.task_create`), so this
/// is the one place Today reads the role.
bool canAddTasks(StudioRole? role) =>
    role == StudioRole.founder || role == StudioRole.lead;

/// The body of Today: what waits on the person (blocks in the server's
/// order), then the one-off tasks. Pull to refresh.
class TodayBody extends ConsumerWidget {
  const TodayBody({super.key});

  Future<void> _refresh(WidgetRef ref) async {
    ref.invalidate(todayProvider);
    ref.invalidate(inboxCountsProvider);
    ref.read(todayHiddenLinesProvider.notifier).state = const {};
    ref.read(todayDoneNotesProvider.notifier).state = const {};
    ref.read(todayDoneLinesProvider.notifier).state = const {};
    await ref.read(todayTasksProvider.notifier).refresh();
    try {
      await ref.read(todayProvider.future);
    } catch (_) {}
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = TodayStrings.of(context);
    final me = ref.watch(studioSessionProvider).valueOrNull;
    final role = me?.primaryRole;
    final value = ref
        .watch(todayProvider)
        .whenData((v) => withDoneLines(v, ref.watch(todayDoneLinesProvider)));
    final tasks = ref.watch(todayTasksProvider);
    final hidden = ref.watch(todayHiddenLinesProvider);
    final otherDate = ref.watch(todayDateProvider);
    final otherPerson = ref.watch(todayAsProvider);
    final other = otherDate != null || otherPerson != null;
    ref.listen<AsyncValue<TodayView>>(todayProvider, (_, next) {
      final v = next.valueOrNull;
      if (v != null && ref.read(todayDateProvider) == null) {
        ref.read(todayAnchorProvider.notifier).state = v.date;
      }
    });
    final labels = StudioLabels.of(context);
    final screenCopy = StudioStrings.of(context).screen(StudioScreen.today);

    bool nothing(TodayView v) =>
        v.blocks.every((b) => b.lines.every((l) => hidden.contains(l.id))) &&
        (other || (tasks.valueOrNull?.items.isEmpty ?? false));

    final lines = StudioAsyncView<TodayView>(
      value: value,
      onRetry: () => ref.invalidate(todayProvider),
      isEmpty: nothing,
      empty: StudioEmptyConfig(
        purpose: role == null ? screenCopy.purpose : t.firstPurpose(role),
        firstStep: role == null ? screenCopy.firstStep : t.firstStep(role),
        actionLabel: canAddTasks(role) ? t.addTask : null,
        onAction: canAddTasks(role) ? () => showTaskForm(context) : null,
      ),
      builder: (context, view) => context.isWideScreen
          ? _WideToday(
              view: view,
              role: role,
              userName: me?.fullName,
              other: other,
              hidden: hidden,
              onRefresh: () => _refresh(ref),
            )
          : RefreshIndicator(
              onRefresh: () => _refresh(ref),
              child: ListView(
                key: const ValueKey('today-list'),
                physics: const AlwaysScrollableScrollPhysics(),
                padding: const EdgeInsets.all(StudioSpacing.gutter),
                children: [
                  DayBar(view: view, role: role),
                  if (me != null && role != null && !other) ...[
                    Text(
                      StudioStrings.of(context).helloUser(me.fullName),
                      key: const ValueKey('today-hello'),
                      style: Theme.of(context).textTheme.headlineSmall,
                    ),
                    const SizedBox(height: StudioSpacing.xs),
                    Text(
                      StudioStrings.of(context).role(role),
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                    const SizedBox(height: StudioSpacing.md),
                    if (canAddTasks(role)) ...[
                      Align(
                        alignment: AlignmentDirectional.centerStart,
                        child: FilledButton.tonalIcon(
                          key: const ValueKey('task-add-top'),
                          onPressed: () => showTaskForm(context),
                          icon: const Icon(Icons.add, size: 18),
                          label: Text(t.addTask),
                        ),
                      ),
                      const SizedBox(height: StudioSpacing.md),
                    ],
                    NextStepLine(t.nextBlocks),
                    const SizedBox(height: StudioSpacing.lg),
                  ],
                  for (final block in view.blocks)
                    if (block.lines.any((l) => !hidden.contains(l.id)))
                      Padding(
                        padding: const EdgeInsets.only(
                          bottom: StudioSpacing.md,
                        ),
                        child: _BlockCard(block: block, hidden: hidden),
                      ),
                  for (final key in _emptyBlocks(view, other ? null : role))
                    Padding(
                      padding: const EdgeInsets.only(bottom: StudioSpacing.sm),
                      child: Text(
                        labels.blockEmpty(key)!,
                        key: ValueKey('today-empty-${key.name}'),
                        style: Theme.of(context).textTheme.bodySmall,
                      ),
                    ),
                  if (!other &&
                      (role == StudioRole.creator || role == StudioRole.story))
                    const _MyIdeasLink(),
                  if (!other) _TasksSection(role: role),
                ],
              ),
            ),
    );
    // The Hide stories chip and the Ready count card sit above the day's
    // lines, on the phone and on the wide page alike.
    return Column(
      children: [
        const HideStoriesChip(),
        if (!other)
          Consumer(
            builder: (context, ref, _) =>
                ref.watch(studioFrameOnProvider) &&
                    ref.watch(todayProvider).valueOrNull?.librarySnapshot !=
                        null
                ? const LibrarySnapshotCard()
                : const ReadyCountCard(),
          ),
        if (!other && role == StudioRole.founder) const PaidWeekCard(),
        if (!other && role == StudioRole.founder) const JobsWaitingLine(),
        Expanded(child: lines),
      ],
    );
  }
}

/// The blocks this role watches that came back empty (the server leaves empty
/// blocks out), so a new person can tell "nothing" from "no such block".
List<BlockKey> _emptyBlocks(TodayView view, StudioRole? role) {
  if (role == null) return const [];
  const watched = {
    StudioRole.lead: [
      BlockKey.blocked,
      BlockKey.dueToday,
      BlockKey.sentBack,
      BlockKey.didntGoOut,
    ],
    StudioRole.creator: [BlockKey.sentBack, BlockKey.dueToday],
    StudioRole.story: [BlockKey.sentBack, BlockKey.dueToday],
    StudioRole.founder: [BlockKey.didntGoOut],
  };
  final present = {for (final b in view.blocks) b.key};
  return [
    for (final k in watched[role] ?? const <BlockKey>[])
      if (!present.contains(k)) k,
  ];
}

/// How soon a block needs the person, for the wide layout (the phone keeps the
/// server's order): 0 what waits on them (approvals, decisions, failed,
/// missed), 1 the next 48 hours, 2 housekeeping.
int todayBlockTier(BlockKey key) => switch (key) {
  BlockKey.toApprove ||
  BlockKey.decisions ||
  BlockKey.sentBack ||
  BlockKey.blocked ||
  BlockKey.didntGoOut ||
  BlockKey.warnings => 0,
  BlockKey.dueToday ||
  BlockKey.readyToPost ||
  BlockKey.stories ||
  BlockKey.shootTomorrow ||
  BlockKey.adsDue ||
  BlockKey.dayPosts ||
  BlockKey.dayTasks ||
  BlockKey.dayShoots => 1,
  _ => 2,
};

/// The wide Today: the blocks flow into 2 or 3 columns, what waits on the
/// person first. The day switcher and "Add a task" sit in the app bar (see
/// `StudioTodayScreen`), so the page starts with the sections.
class _WideToday extends ConsumerWidget {
  const _WideToday({
    required this.view,
    required this.role,
    required this.userName,
    required this.other,
    required this.hidden,
    required this.onRefresh,
  });

  final TodayView view;
  final StudioRole? role;
  final String? userName;
  final bool other;
  final Set<String> hidden;
  final Future<void> Function() onRefresh;

  /// Lines a section shows before "See all".
  static const _shown = 6;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = TodayStrings.of(context);
    final theme = Theme.of(context);
    final labels = StudioLabels.of(context);
    final tasks = ref.watch(todayTasksProvider);
    final blocks = [
      for (final b in view.blocks)
        if (b.lines.any((l) => !hidden.contains(l.id))) b,
    ];
    // Stable: the server's order inside a tier.
    final ordered = [
      for (var tier = 0; tier < 3; tier++)
        for (final b in blocks)
          if (todayBlockTier(b.key) == tier) b,
    ];
    final taskCount = tasks.valueOrNull?.items.length ?? 2;
    final focusKey = ref.watch(todayFocusProvider);
    final focused = focusKey == null
        ? null
        : ordered.where((b) => b.key == focusKey).firstOrNull;
    void toggle(BlockKey key) {
      final focus = ref.read(todayFocusProvider.notifier);
      focus.state = focus.state == key ? null : key;
    }

    if (focused != null) {
      // One section fills the page: every line, as big cards in columns.
      // Esc (or the button in its header) puts the sections back.
      return CallbackShortcuts(
        bindings: {
          const SingleActivator(LogicalKeyboardKey.escape): () =>
              ref.read(todayFocusProvider.notifier).state = null,
        },
        child: Focus(
          autofocus: true,
          child: RefreshIndicator(
            onRefresh: onRefresh,
            child: ListView(
              key: ValueKey('today-focus-${focused.key.name}'),
              physics: const AlwaysScrollableScrollPhysics(),
              padding: const EdgeInsets.fromLTRB(
                StudioSpacing.xl,
                StudioSpacing.sm,
                StudioSpacing.xl,
                StudioSpacing.xl,
              ),
              children: [
                DayBar(view: view, role: role, part: DayBarPart.banner),
                _BlockCard(
                  block: focused,
                  hidden: hidden,
                  focused: true,
                  onToggleFocus: () => toggle(focused.key),
                ),
              ],
            ),
          ),
        ),
      );
    }
    return RefreshIndicator(
      onRefresh: onRefresh,
      child: ListView(
        key: const ValueKey('today-list'),
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(
          StudioSpacing.xl,
          StudioSpacing.sm,
          StudioSpacing.xl,
          StudioSpacing.xl,
        ),
        children: [
          DayBar(view: view, role: role, part: DayBarPart.banner),
          if (userName != null && role != null && !other)
            Padding(
              padding: const EdgeInsets.only(bottom: StudioSpacing.md),
              child: Row(
                children: [
                  Flexible(
                    child: Text(
                      '${StudioStrings.of(context).helloUser(userName!)} · '
                      '${StudioStrings.of(context).role(role!)}',
                      key: const ValueKey('today-hello'),
                      style: theme.textTheme.bodyMedium?.copyWith(
                        color: StudioColors.plumMuted,
                      ),
                    ),
                  ),
                  const SizedBox(width: StudioSpacing.lg),
                  Flexible(child: NextStepLine(t.nextBlocks)),
                ],
              ),
            ),
          ResponsiveSectionGrid(
            sections: [
              for (final b in ordered)
                GridSection(
                  weight:
                      1.5 +
                      (b.lines.length > _shown ? _shown : b.lines.length)
                          .toDouble(),
                  child: _BlockCard(
                    block: b,
                    hidden: hidden,
                    limit: _shown,
                    onToggleFocus: () => toggle(b.key),
                  ),
                ),
              if (!other)
                GridSection(
                  weight: 2.5 + taskCount.clamp(0, _shown).toDouble(),
                  child: _TasksSection(role: role),
                ),
            ],
          ),
          const SizedBox(height: StudioSpacing.md),
          for (final key in _emptyBlocks(view, other ? null : role))
            Padding(
              padding: const EdgeInsets.only(bottom: StudioSpacing.sm),
              child: Text(
                labels.blockEmpty(key)!,
                key: ValueKey('today-empty-${key.name}'),
                style: theme.textTheme.bodySmall,
              ),
            ),
          if (!other &&
              (role == StudioRole.creator || role == StudioRole.story))
            const _MyIdeasLink(),
        ],
      ),
    );
  }
}

class _BlockCard extends ConsumerStatefulWidget {
  const _BlockCard({
    required this.block,
    required this.hidden,
    this.limit,
    this.focused = false,
    this.onToggleFocus,
  });

  final TodayBlock block;
  final Set<String> hidden;

  /// Filling the page (wide screens): every line, as big cards in columns.
  final bool focused;

  /// Fills the page with this section, or puts the sections back (wide
  /// screens only; null on the phone, which shows no button).
  final VoidCallback? onToggleFocus;

  /// Lines shown before "See all" (null: all of them, the phone).
  final int? limit;

  @override
  ConsumerState<_BlockCard> createState() => _BlockCardState();
}

class _BlockCardState extends ConsumerState<_BlockCard> {
  bool _expanded = false;

  @override
  Widget build(BuildContext context) {
    final block = widget.block;
    final hidden = widget.hidden;
    final t = TodayStrings.of(context);
    final theme = Theme.of(context);
    final all = [
      for (final l in block.lines)
        if (!hidden.contains(l.id)) l,
    ];
    final focused = widget.focused;
    final cap = focused ? null : widget.limit;
    final cut = cap != null && !_expanded && all.length > cap;
    final lines = cut ? all.take(cap).toList() : all;
    return Card(
      key: ValueKey('today-block-${block.key.name}'),
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(
              StudioSpacing.lg,
              StudioSpacing.md,
              StudioSpacing.lg,
              StudioSpacing.xs,
            ),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    StudioLabels.of(
                      context,
                    ).block(block.key, fallback: block.title),
                    style: focused
                        ? theme.textTheme.headlineSmall
                        : theme.textTheme.titleMedium,
                  ),
                ),
                CountPill(
                  block.count,
                  color: block.level == NoteLevel.stop
                      ? StudioColors.danger
                      : block.level == NoteLevel.warn
                      ? StudioColors.warning
                      : StudioColors.deepPlum,
                ),
                if (widget.onToggleFocus != null) ...[
                  const SizedBox(width: StudioSpacing.xs),
                  if (focused)
                    FilledButton.tonalIcon(
                      key: ValueKey('today-unfocus-${block.key.name}'),
                      onPressed: widget.onToggleFocus,
                      icon: const Icon(Icons.close_fullscreen, size: 18),
                      label: Text(t.backToAll),
                    )
                  else
                    IconButton(
                      key: ValueKey('today-focus-${block.key.name}'),
                      tooltip: t.fullScreen,
                      visualDensity: VisualDensity.compact,
                      onPressed: widget.onToggleFocus,
                      icon: const Icon(
                        Icons.open_in_full,
                        size: 20,
                        color: StudioColors.plumMuted,
                      ),
                    ),
                ],
              ],
            ),
          ),
          if (focused)
            _FocusGrid(lines: lines)
          else if (block.key == BlockKey.readsMissing)
            // The reads wait on posts that already went out: folded under
            // "Posted · N" like every other posted thing.
            PostedGroup(
              groupKey: 'today.reads',
              count: lines.length,
              children: [for (final line in lines) TodayLineTile(line: line)],
            )
          else
            for (final line in lines) TodayLineTile(line: line),
          if (const {
            BlockKey.didntGoOut,
            BlockKey.unplanned,
            BlockKey.unconfirmed,
          }.contains(block.key))
            Align(
              alignment: AlignmentDirectional.centerStart,
              child: TextButton(
                key: ValueKey('today-drift-${block.key.name}'),
                onPressed: () => context.push('/calendar/drift'),
                child: Text(t.clearDrift),
              ),
            ),
          if (cut)
            Align(
              alignment: AlignmentDirectional.centerStart,
              child: TextButton(
                key: ValueKey('today-expand-${block.key.name}'),
                onPressed: () => block.moreRoute != null
                    ? context.push(block.moreRoute!)
                    : setState(() => _expanded = true),
                child: Text(t.seeAll(block.count)),
              ),
            )
          else if (block.moreRoute != null && block.count > lines.length)
            Align(
              alignment: AlignmentDirectional.centerStart,
              child: TextButton(
                key: ValueKey('today-more-${block.key.name}'),
                onPressed: () => context.push(block.moreRoute!),
                child: Text(t.seeAll(block.count)),
              ),
            ),
        ],
      ),
    );
  }
}

/// A section's lines as big cards, in as many columns as the page holds.
class _FocusGrid extends StatelessWidget {
  const _FocusGrid({required this.lines});

  final List<TodayLine> lines;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(
        StudioSpacing.lg,
        StudioSpacing.sm,
        StudioSpacing.lg,
        StudioSpacing.lg,
      ),
      child: LayoutBuilder(
        builder: (context, box) {
          const gap = StudioSpacing.md;
          final cols = box.maxWidth >= 1500
              ? 3
              : box.maxWidth >= 960
              ? 2
              : 1;
          final width = (box.maxWidth - gap * (cols - 1)) / cols;
          return Wrap(
            spacing: gap,
            runSpacing: gap,
            children: [
              for (final line in lines)
                SizedBox(
                  width: width,
                  child: Card(
                    clipBehavior: Clip.antiAlias,
                    child: TodayLineTile(line: line, large: true),
                  ),
                ),
            ],
          );
        },
      ),
    );
  }
}

/// The actions a Today line may show as a button (the contract's inline ones).
const _lineActions = {
  'tick',
  'approve',
  'fix',
  'posted',
  'mark_posted',
  'wont_post',
  'frame_set',
  'match',
  'ignore',
  'resolve',
};

/// One line of a block. Tapping it opens `line.route`; inline buttons come
/// only from `line.actions`.
/// Creator and story lead: a way back to the ideas they brought.
class _MyIdeasLink extends StatelessWidget {
  const _MyIdeasLink();

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: StudioSpacing.md),
      child: Align(
        alignment: AlignmentDirectional.centerStart,
        child: TextButton.icon(
          key: const ValueKey('today-my-ideas'),
          onPressed: () => context.push(myIdeasPath),
          icon: const Icon(Icons.lightbulb_outline, size: 18),
          label: Text(IdeasStrings.of(context).myIdeas),
        ),
      ),
    );
  }
}

class TodayLineTile extends ConsumerStatefulWidget {
  const TodayLineTile({super.key, required this.line, this.large = false});
  final TodayLine line;

  /// A card in a section that fills the page: bigger picture and words.
  final bool large;

  @override
  ConsumerState<TodayLineTile> createState() => _TodayLineTileState();
}

class _TodayLineTileState extends ConsumerState<TodayLineTile> {
  bool _busy = false;

  Future<void> _run(String action) async {
    final line = widget.line;
    final t = TodayStrings.of(context);
    final inboxStrings = InboxStrings.of(context);
    final router = GoRouter.maybeOf(context);
    // Actions the line can do in place; the rest open the exact screen.
    final inline =
        action == 'tick' || action == 'approve' || action == 'wont_post';
    // A "result to add" line opens the read form, by its button too.
    if (action == 'open' && line.kind == LineKind.read) {
      await _openRead();
      return;
    }
    if (!inline) {
      router?.push(line.route);
      return;
    }
    final id = line.ref?.name ?? line.id;
    // Won't post asks for the reason first (the same sheet as the post screen).
    String? reason;
    final c = CalendarStrings.of(context);
    final wontDone = c.markedWont;
    if (action == 'wont_post') {
      reason = await askText(
        context,
        title: c.wontPostTitle,
        label: c.reasonLabel,
        requiredMessage: c.reasonNeeded,
      );
      if (reason == null || !mounted) return;
    }
    final notes = ref.read(todayDoneNotesProvider.notifier);
    // Taken before the write: the write refreshes Today at once.
    final block = ref
        .read(todayProvider)
        .valueOrNull
        ?.blocks
        .where((b) => b.lines.any((l) => l.id == line.id))
        .firstOrNull;
    setState(() => _busy = true);
    try {
      String next;
      if (action == 'tick') {
        await ref.read(todayRepositoryProvider).tick(id);
        next = t.tickedNext;
      } else if (action == 'wont_post') {
        await ref
            .read(calendarRepositoryProvider)
            .wontPost(id, reason!, requestId: const Uuid().v4());
        next = wontDone;
      } else {
        final v = await ref.read(reviewRepositoryProvider).approve(id);
        final post = v.post;
        final slot = post?.slotTime;
        next = t.approvedNext(
          slot == null ? null : slotText(inboxStrings, slot),
          post?.postingMode == PostingMode.byHand,
        );
      }
      // The line stays with what happens next and who has it; the next
      // refresh drops it (the server no longer lists it).
      notes.state = {...notes.state, line.id: next};
      if (block != null) {
        final kept = ref.read(todayDoneLinesProvider.notifier);
        kept.state = {...kept.state, line.id: (block: block.key, line: line)};
      }
    } catch (e) {
      if (mounted) {
        // ALREADY_DONE is a quiet success: refresh and move on.
        showStudioError(context, e);
      }
      ref.invalidate(todayProvider);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  void _open() => context.push(widget.line.route);

  /// A "result to add" line (`SP-2026-00190:72h`): opens the form that files
  /// that read, not the post. The line says which post and which read; the
  /// post says what is still missing. When the read is not due (or the post
  /// cannot be read) the line's own route opens instead.
  Future<void> _openRead() async {
    final line = widget.line;
    final bucket = line.id.contains(':') ? line.id.split(':').last : '72h';
    final postId = line.ref?.name ?? line.id.split(':').first;
    final router = GoRouter.maybeOf(context);
    setState(() => _busy = true);
    PostRead? read;
    try {
      final post = await ref.read(calendarRepositoryProvider).post(postId);
      read = post.reads
          .where((r) => r.bucket.wire == bucket && r.due && !r.filed)
          .firstOrNull;
    } catch (_) {
      read = null;
    } finally {
      if (mounted) setState(() => _busy = false);
    }
    if (!mounted) return;
    if (read == null) {
      router?.push(line.route);
      return;
    }
    await fileReadFlow(context, ref, read);
  }

  @override
  Widget build(BuildContext context) {
    final line = widget.line;
    final t = TodayStrings.of(context);
    final s = InboxStrings.of(context);
    final theme = Theme.of(context);
    final doneNote = ref.watch(todayDoneNotesProvider)[line.id];
    // Only the actions a line can run in place or open its screen for, with a
    // label; a code this app does not know is left out, never shown raw.
    // The new frame keeps Approve in Review only: the line says who waits
    // and links to that exact item.
    final frameOn = ref.watch(studioFrameOnProvider);
    final approveInReview = frameOn && line.actions.contains('approve');
    final buttons = [
      for (final a in line.actions)
        if (a != 'open' &&
            !(approveInReview && a == 'approve') &&
            _lineActions.contains(a) &&
            t.actionLabel(a) != null)
          a,
    ];
    final bar = levelColor(line.level);
    final large = widget.large;
    return LayoutBuilder(
      builder: (context, box) {
        // Room enough: the buttons sit on the right of the same row.
        final inline =
            !large &&
            box.maxWidth >= 520 &&
            doneNote == null &&
            buttons.isNotEmpty;
        Widget actionRow() => Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            for (final a in buttons)
              Padding(
                padding: const EdgeInsetsDirectional.only(
                  start: StudioSpacing.sm,
                ),
                child: OutlinedButton(
                  key: ValueKey('line-${line.id}-$a'),
                  style: OutlinedButton.styleFrom(
                    visualDensity: VisualDensity.compact,
                    minimumSize: const Size(0, 36),
                  ),
                  onPressed: _busy ? null : () => _run(a),
                  child: Text(t.actionLabel(a)!),
                ),
              ),
          ],
        );
        return InkWell(
          key: ValueKey('today-line-${line.id}'),
          onTap: line.kind == LineKind.read ? _openRead : _open,
          child: Container(
            decoration: BoxDecoration(
              border: BorderDirectional(
                start: BorderSide(
                  color: bar,
                  width: line.level == NoteLevel.info ? 0 : 4,
                ),
              ),
            ),
            padding: EdgeInsets.symmetric(
              horizontal: StudioSpacing.lg,
              vertical: large ? StudioSpacing.md : StudioSpacing.sm,
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if (line.thumb != null) ...[
                      StudioThumb(
                        media: line.thumb,
                        width: large ? 120 : 44,
                        height: large ? 150 : 56,
                        radius: BorderRadius.circular(StudioRadii.sm),
                      ),
                      const SizedBox(width: StudioSpacing.md),
                    ],
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          PersonText(
                            line.title,
                            maxLines: large ? 3 : 2,
                            overflow: TextOverflow.ellipsis,
                            style: large
                                ? theme.textTheme.titleMedium
                                : theme.textTheme.titleSmall,
                          ),
                          if (line.subtitle != null)
                            Text(
                              context.isAr
                                  ? todayLineArabic(line.subtitle!)
                                  : line.subtitle!,
                              style: large
                                  ? theme.textTheme.bodyMedium
                                  : theme.textTheme.bodySmall,
                            ),
                          if (line.postState != null &&
                              line.postState != PostState.unknown)
                            Padding(
                              padding: const EdgeInsets.only(
                                top: StudioSpacing.xs,
                              ),
                              child: Wrap(
                                key: ValueKey('line-${line.id}-state'),
                                spacing: StudioSpacing.sm,
                                runSpacing: StudioSpacing.xs,
                                crossAxisAlignment: WrapCrossAlignment.center,
                                children: [
                                  PostStateChip(
                                    state: line.postState!,
                                    stage: line.postStage,
                                    dense: true,
                                  ),
                                  PostWhereLabel(where: line.where),
                                ],
                              ),
                            ),
                          if (line.due != null)
                            Text(
                              t.taskDue(slotText(s, line.due)),
                              style: theme.textTheme.labelSmall,
                            ),
                          if (line.badge != null)
                            Text(
                              line.badge!,
                              style: theme.textTheme.labelSmall,
                            ),
                        ],
                      ),
                    ),
                    if (inline) actionRow(),
                    const Icon(
                      Icons.chevron_right,
                      color: StudioColors.plumMuted,
                    ),
                  ],
                ),
                if (approveInReview && doneNote == null)
                  Padding(
                    padding: const EdgeInsets.only(top: StudioSpacing.sm),
                    child: WaitingForReview(
                      versionId: line.ref?.name ?? line.id,
                    ),
                  ),
                if (doneNote != null)
                  Padding(
                    padding: const EdgeInsets.only(top: StudioSpacing.sm),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Icon(
                          Icons.check_circle_outline,
                          size: 18,
                          color: StudioColors.success,
                        ),
                        const SizedBox(width: StudioSpacing.sm),
                        Expanded(
                          child: Text(
                            doneNote,
                            key: ValueKey('line-${line.id}-done'),
                            style: theme.textTheme.bodySmall,
                          ),
                        ),
                      ],
                    ),
                  )
                else if (buttons.isNotEmpty && !inline)
                  Padding(
                    padding: const EdgeInsets.only(top: StudioSpacing.sm),
                    child: Wrap(
                      spacing: StudioSpacing.sm,
                      runSpacing: StudioSpacing.xs,
                      children: [
                        for (final a in buttons)
                          OutlinedButton(
                            key: ValueKey('line-${line.id}-$a'),
                            style: OutlinedButton.styleFrom(
                              minimumSize: const Size(64, 48),
                            ),
                            onPressed: _busy ? null : () => _run(a),
                            child: Text(t.actionLabel(a)!),
                          ),
                      ],
                    ),
                  ),
              ],
            ),
          ),
        );
      },
    );
  }
}

class _TasksSection extends ConsumerWidget {
  const _TasksSection({required this.role});
  final StudioRole? role;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = TodayStrings.of(context);
    final theme = Theme.of(context);
    final tasks = ref.watch(todayTasksProvider);
    final status = ref.watch(tasksStatusFilterProvider);
    final assignee = ref.watch(todayTasksAssigneeProvider);
    final showDone = status == 'done';
    final canAdd = canAddTasks(role);

    return Card(
      key: const ValueKey('today-tasks'),
      child: Padding(
        padding: const EdgeInsets.all(StudioSpacing.lg),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(t.tasks, style: theme.textTheme.titleMedium),
                ),
                if (canAdd)
                  FilledButton.tonalIcon(
                    key: const ValueKey('task-add'),
                    onPressed: () => showTaskForm(context),
                    icon: const Icon(Icons.add, size: 18),
                    label: Text(t.addTask),
                  ),
              ],
            ),
            const SizedBox(height: StudioSpacing.sm),
            Wrap(
              spacing: StudioSpacing.sm,
              runSpacing: StudioSpacing.xs,
              children: [
                StudioChoiceChip(
                  key: const ValueKey('tasks-open'),
                  label: Text(t.showOpen),
                  selected: !showDone,
                  onSelected: (_) =>
                      ref.read(tasksStatusFilterProvider.notifier).state =
                          'open',
                ),
                StudioChoiceChip(
                  key: const ValueKey('tasks-done'),
                  label: Text(t.showDone),
                  selected: showDone,
                  onSelected: (_) =>
                      ref.read(tasksStatusFilterProvider.notifier).state =
                          'done',
                ),
                if (canAdd) ...[
                  StudioChoiceChip(
                    key: const ValueKey('tasks-mine'),
                    label: Text(t.myTasks),
                    selected: assignee == null,
                    onSelected: (_) =>
                        ref.read(todayTasksAssigneeProvider.notifier).state =
                            null,
                  ),
                  StudioChoiceChip(
                    key: const ValueKey('tasks-all'),
                    label: Text(t.everyonesTasks),
                    selected: assignee == 'all',
                    onSelected: (_) =>
                        ref.read(todayTasksAssigneeProvider.notifier).state =
                            'all',
                  ),
                ],
              ],
            ),
            const SizedBox(height: StudioSpacing.sm),
            tasks.when(
              loading: () => const Padding(
                padding: EdgeInsets.all(StudioSpacing.md),
                child: LinearProgressIndicator(),
              ),
              error: (e, _) => Row(
                children: [
                  Expanded(
                    child: Text(
                      InboxStrings.of(context).errGeneric,
                      key: const ValueKey('tasks-error'),
                    ),
                  ),
                  TextButton(
                    onPressed: () => ref.invalidate(todayTasksProvider),
                    child: Text(StudioStrings.of(context).retry),
                  ),
                ],
              ),
              data: (d) => d.items.isEmpty
                  ? Padding(
                      padding: const EdgeInsets.symmetric(
                        vertical: StudioSpacing.sm,
                      ),
                      child: Text(
                        showDone ? t.noTasksDone : t.noTasksOpen,
                        key: const ValueKey('tasks-empty'),
                        style: theme.textTheme.bodySmall,
                      ),
                    )
                  : Column(
                      children: [
                        for (final task in d.items) TaskTile(task: task),
                        if (d.hasMore)
                          TextButton(
                            onPressed: () => ref
                                .read(todayTasksProvider.notifier)
                                .loadMore(),
                            child: Text(InboxStrings.of(context).loadMore),
                          ),
                        const SizedBox(height: StudioSpacing.xs),
                        NextStepLine(t.nextTask),
                      ],
                    ),
            ),
          ],
        ),
      ),
    );
  }
}

/// One task row: a tick box, the text, who and when, a menu for skip / edit.
class TaskTile extends ConsumerWidget {
  const TaskTile({super.key, required this.task});
  final StudioTask task;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = TodayStrings.of(context);
    final s = InboxStrings.of(context);
    final theme = Theme.of(context);
    final canTick = task.actions.contains('tick');
    final canSkip = task.actions.contains('skip');
    final canEdit = task.actions.contains('edit');
    final who =
        task.assignee?.fullName ??
        (task.assigneeTeam == OwnerTeam.claude
            ? t.claudeTeam
            : task.assigneeTeam == OwnerTeam.creators
            ? t.creatorsTeam
            : null);
    final details = [
      if (who != null) t.assignedTo(who),
      if (task.due != null) t.taskDue(slotText(s, task.due)),
      if (task.dueTime != null) task.dueTime!,
      if (task.skipped) t.skipped,
    ].join(' · ');

    Future<void> act(Future<void> Function() f) async {
      try {
        await f();
        ref.invalidate(todayProvider);
      } catch (e) {
        if (context.mounted) showStudioError(context, e);
      }
    }

    return Row(
      key: ValueKey('task-${task.id}'),
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (canTick)
          Semantics(
            label: context.tr('Done: ${task.text}', 'تم: ${task.text}'),
            child: Checkbox(
              key: ValueKey('task-tick-${task.id}'),
              value: task.done,
              onChanged: (v) => act(
                () => ref
                    .read(todayTasksProvider.notifier)
                    .tick(task.id, done: v ?? true),
              ),
            ),
          )
        else
          const SizedBox(width: 12),
        Expanded(
          child: InkWell(
            onTap: canEdit
                ? () => showTaskForm(
                    context,
                    task: task,
                    canAssign: canAddTasks(
                      ref.read(studioSessionProvider).valueOrNull?.primaryRole,
                    ),
                  )
                : null,
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: StudioSpacing.sm),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  PersonText(
                    task.text,
                    style: theme.textTheme.bodyMedium?.copyWith(
                      decoration: task.done ? TextDecoration.lineThrough : null,
                    ),
                  ),
                  if (details.isNotEmpty)
                    Text(details, style: theme.textTheme.bodySmall),
                ],
              ),
            ),
          ),
        ),
        if (canSkip && !task.done && !task.skipped)
          IconButton(
            key: ValueKey('task-skip-${task.id}'),
            tooltip: t.skip,
            icon: const Icon(Icons.skip_next_outlined, size: 20),
            onPressed: () => act(
              () => ref
                  .read(todayTasksProvider.notifier)
                  .tick(task.id, skipped: true),
            ),
          ),
        if (canEdit)
          IconButton(
            key: ValueKey('task-edit-${task.id}'),
            tooltip: t.edit,
            icon: const Icon(Icons.edit_outlined, size: 20),
            onPressed: () => showTaskForm(
              context,
              task: task,
              canAssign: canAddTasks(
                ref.read(studioSessionProvider).valueOrNull?.primaryRole,
              ),
            ),
          ),
      ],
    );
  }
}
