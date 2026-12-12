import '../../../core/frame/studio_frame.dart';
import '../../../shared/hide_stories.dart';
import '../../../shared/layout/tab_workspace.dart';
import '../../paid/data/paid_repository.dart';
import '../../plan/plan_lanes.dart';
import '../../plan/plan_strings.dart';
import '../../plan/post_panel.dart';
import '../../../shared/posted_group.dart';
import '../../../shared/layout/studio_layout.dart';
import '../../../shared/studio_chips.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/l10n/plural.dart';
import '../../../core/l10n/studio_locale.dart';
import '../../../core/l10n/studio_strings.dart';
import '../../../core/roles/studio_role.dart';
import '../../../core/router/studio_screen.dart';
import '../../../core/theme/studio_status_colors.dart';
import '../../../core/theme/studio_theme.dart';
import '../../../core/theme/studio_tokens.dart';
import '../../../data/models/studio_enums.dart';
import '../../../data/models/studio_models.dart';
import '../../../shared/studio_async_view.dart';
import '../../../shared/view_edit_scaffold.dart';
import '../../pieces/presentation/piece_widgets.dart';
import '../../session/state/studio_session_notifier.dart';
import '../calendar_strings.dart';
import '../data/calendar_repository.dart';
import '../state/cairo_format.dart';
import '../state/cairo_time.dart';
import '../state/calendar_state.dart';
import 'calendar_banner.dart';
import 'calendar_extras.dart';
import '../../../shared/studio_tr.dart';
import 'calendar_widgets.dart';
import 'post_slot_form.dart';

/// The Calendar tab: week by default, a month overview, a jump to today and a
/// channel filter. Lead, founder and story lead can add a post to a slot.
class CalendarScreen extends ConsumerWidget {
  const CalendarScreen({super.key, this.selectedPostId, this.selectedMomentId});

  /// The post open in the side panel (`/plan/post/:id`, the new frame).
  final String? selectedPostId;

  /// The moment open in the side panel (`/plan/moment/:id`, wide windows).
  final String? selectedMomentId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = StudioStrings.of(context);
    final c = CalendarStrings.of(context);
    final today = ref.watch(calendarTodayProvider);
    final anchor = ref.watch(calendarAnchorProvider) ?? today;
    final mode = ref.watch(calendarModeProvider);
    final channel = ref.watch(calendarChannelFilterProvider);
    final status = ref.watch(calendarStatusFilterProvider);
    final role = ref.watch(studioSessionProvider).valueOrNull?.primaryRole;
    final canSet =
        role == StudioRole.founder ||
        role == StudioRole.lead ||
        role == StudioRole.story;
    final window = calendarWindowFor(mode, anchor);
    final range = ref.watch(calendarRangeProvider(window));
    final copy = t.screen(StudioScreen.calendar);
    // The new frame: Plan, with lanes and the post panel beside the week.
    final frame = ref.watch(studioFrameOnProvider);
    final lane = frame
        ? ref.watch(planEffectiveLaneProvider)
        : PlanLane.organic;
    final canSeePaid = frame && ref.watch(planCanSeePaidProvider);
    final overview = canSeePaid
        ? ref.watch(paidOverviewProvider).valueOrNull
        : null;
    final paidByDay = canSeePaid && range.valueOrNull != null
        ? paidLaneItems(
            range.requireValue,
            PlanStrings.of(context),
            overview: overview,
          )
        : const <String, List<PaidLaneItem>>{};
    final showOrganic = lane != PlanLane.paid;
    final showPaid = lane != PlanLane.organic;

    // A phone with a post open: the post is the whole page.
    if (frame && selectedPostId != null && !context.isWideScreen) {
      return Scaffold(
        body: SafeArea(
          child: PostPanel(
            postId: selectedPostId!,
            host: const PostPanelHost(),
          ),
        ),
      );
    }

    Future<void> addPost(DateTime? day) async {
      final saved = await showPostSlotForm(context, initialDate: day);
      if (saved == true) ref.invalidate(calendarRangeProvider);
    }

    Widget weekBody() => StudioAsyncView<CalendarRange>(
      value: range,
      onRetry: () => ref.invalidate(calendarRangeProvider),
      isEmpty: (r) =>
          r.posts.isEmpty &&
          r.moments.isEmpty &&
          r.shoots.isEmpty &&
          paidByDay.isEmpty,
      empty: StudioEmptyConfig(
        purpose: copy.purpose,
        firstStep: copy.firstStep,
        icon: Icons.event_outlined,
        actionLabel: canSet ? c.addPost : null,
        onAction: canSet ? () => addPost(anchor) : null,
      ),
      builder: (context, r) {
        final posts = [
          for (final p in r.posts)
            if (showOrganic &&
                (channel == null || p.channel == channel) &&
                (status == null || p.postState == status))
              p,
        ];
        return RefreshIndicator(
          onRefresh: () async =>
              ref.refresh(calendarRangeProvider(window).future),
          child: mode == CalendarMode.week
              ? _WeekView(
                  start: CairoTime.weekStart(anchor),
                  today: today,
                  range: r,
                  posts: posts,
                  // Asking for Published posts on purpose shows them.
                  foldPosted: status != PostState.posted,
                  canAdd: canSet,
                  onAdd: addPost,
                  showOrganic: showOrganic,
                  paidByDay: showPaid ? paidByDay : const {},
                )
              : _MonthView(
                  anchor: anchor,
                  today: today,
                  posts: posts,
                  moments: r.moments,
                ),
        );
      },
    );

    return ViewEditScaffold(
      contentWidth: StudioContentWidth.full,
      title: frame ? PlanStrings.of(context).plan : t.tabCalendar,
      rootTab: true,
      screen: StudioScreen.calendar,
      showLanguageSwitch: false,
      actions: [
        if (canSet)
          IconButton(
            key: const ValueKey('add-post'),
            tooltip: c.addPost,
            icon: const Icon(Icons.add_circle_outline),
            onPressed: () => addPost(null),
          ),
      ],
      trailingActions: [_OverflowMenu(window: window)],
      body: Column(
        children: [
          _Toolbar(
            mode: mode,
            anchor: anchor,
            today: today,
            filterCount: (channel == null ? 0 : 1) + (status == null ? 0 : 1),
          ),
          const HideStoriesChip(),
          if (frame) const PlanLaneChips(),
          ActiveFilterPills(channel: channel, status: status),
          CalendarBanner(window: window),
          Expanded(
            child: frame
                ? TabWorkspace(
                    selectedId: selectedPostId ?? selectedMomentId,
                    detailPath: (id) => '/plan/post/$id',
                    detailWidth: MediaQuery.sizeOf(context).width >= 1440
                        ? 520
                        : 440,
                    listBuilder: (context, selected, open) => weekBody(),
                    detailBuilder: (context, id) {
                      if (id == selectedMomentId) {
                        final m = range.valueOrNull?.moments
                            .where((m) => m.id == id)
                            .firstOrNull;
                        return m == null
                            ? const SizedBox.shrink()
                            : MomentSheet(
                                key: ValueKey('moment-$id'),
                                moment: m,
                                onClose: () => context.go('/plan'),
                              );
                      }
                      return PostPanel(postId: id, host: const PostPanelHost());
                    },
                  )
                : weekBody(),
          ),
        ],
      ),
    );
  }
}

// ----------------------------------------------------------------- toolbar

class _Toolbar extends ConsumerWidget {
  const _Toolbar({
    required this.mode,
    required this.anchor,
    required this.today,
    required this.filterCount,
  });

  final CalendarMode mode;
  final DateTime anchor;
  final DateTime today;
  final int filterCount;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = CalendarStrings.of(context);
    final ar = isArabic(context);
    void go(DateTime d) => ref.read(calendarAnchorProvider.notifier).state = d;

    final String label;
    if (mode == CalendarMode.week) {
      final start = CairoTime.weekStart(anchor);
      label =
          '${CairoFormat.dayMonth(start, ar)} – ${CairoFormat.dayMonth(CairoTime.addDays(start, 6), ar)}';
    } else {
      label = CairoFormat.monthYear(anchor, ar);
    }

    DateTime step(int n) => mode == CalendarMode.week
        ? CairoTime.addDays(anchor, 7 * n)
        : DateTime(anchor.year, anchor.month + n, 1);

    const tight = BoxConstraints.tightFor(width: 36, height: 40);
    final week = mode == CalendarMode.week;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: StudioSpacing.xs),
      child: Row(
        children: [
          IconButton(
            key: const ValueKey('calendar-prev'),
            tooltip: c.previous,
            visualDensity: VisualDensity.compact,
            padding: EdgeInsets.zero,
            constraints: tight,
            icon: const Icon(Icons.chevron_left),
            onPressed: () => go(step(-1)),
          ),
          Expanded(
            child: FittedBox(
              fit: BoxFit.scaleDown,
              child: Text(
                label,
                key: const ValueKey('calendar-label'),
                maxLines: 1,
                textAlign: TextAlign.center,
                style: Theme.of(context).textTheme.titleSmall,
              ),
            ),
          ),
          IconButton(
            key: const ValueKey('calendar-next'),
            tooltip: c.next,
            visualDensity: VisualDensity.compact,
            padding: EdgeInsets.zero,
            constraints: tight,
            icon: const Icon(Icons.chevron_right),
            onPressed: () => go(step(1)),
          ),
          TextButton(
            key: const ValueKey('calendar-today'),
            style: TextButton.styleFrom(
              visualDensity: VisualDensity.compact,
              padding: const EdgeInsets.symmetric(horizontal: StudioSpacing.sm),
              minimumSize: const Size(0, 40),
              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
            ),
            onPressed: () =>
                ref.read(calendarAnchorProvider.notifier).state = null,
            child: Text(c.today),
          ),
          IconButton(
            key: const ValueKey('calendar-mode'),
            tooltip: week ? c.switchToMonth : c.switchToWeek,
            visualDensity: VisualDensity.compact,
            padding: EdgeInsets.zero,
            constraints: tight,
            icon: Icon(
              week ? Icons.calendar_month_outlined : Icons.view_week_outlined,
            ),
            onPressed: () => ref.read(calendarModeProvider.notifier).state =
                week ? CalendarMode.month : CalendarMode.week,
          ),
          IconButton(
            key: const ValueKey('calendar-filter'),
            tooltip: c.filters,
            visualDensity: VisualDensity.compact,
            padding: EdgeInsets.zero,
            constraints: tight,
            icon: Badge(
              key: const ValueKey('calendar-filter-badge'),
              isLabelVisible: filterCount > 0,
              label: Text('$filterCount'),
              child: const Icon(Icons.filter_list),
            ),
            onPressed: () => CalendarFilterSheet.show(context),
          ),
        ],
      ),
    );
  }
}

/// The "more" menu: what changed, won't post, and the language switch.
class _OverflowMenu extends ConsumerWidget {
  const _OverflowMenu({required this.window});

  final ({String from, String to}) window;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = StudioStrings.of(context);
    final c = CalendarStrings.of(context);
    Widget row(IconData icon, String label) => Row(
      children: [
        Icon(icon, size: 20, color: StudioColors.deepPlum),
        const SizedBox(width: StudioSpacing.md),
        Flexible(child: Text(label)),
      ],
    );
    return PopupMenuButton<String>(
      key: const ValueKey('calendar-menu'),
      tooltip: c.moreMenu,
      icon: const Icon(Icons.more_vert),
      onSelected: (v) {
        switch (v) {
          case 'changes':
            CalendarChangesSheet.show(context);
          case 'skipped':
            SkippedPostsSheet.show(context, window);
          case 'language':
            final current = ref.read(studioLocaleProvider);
            ref
                .read(studioLocaleProvider.notifier)
                .state = current.languageCode == 'ar'
                ? const Locale('en')
                : const Locale('ar');
        }
      },
      itemBuilder: (_) => [
        PopupMenuItem(
          key: const ValueKey('calendar-changes'),
          value: 'changes',
          child: row(
            Icons.history,
            context.tr('What changed', 'إيه اللي اتغيّر'),
          ),
        ),
        PopupMenuItem(
          key: const ValueKey('calendar-skipped'),
          value: 'skipped',
          child: row(
            Icons.event_busy_outlined,
            context.tr('Won\'t post', 'مش هيتنشر'),
          ),
        ),
        PopupMenuItem(
          key: const ValueKey('calendar-language'),
          value: 'language',
          child: row(Icons.translate, t.languageSwitchTarget),
        ),
      ],
    );
  }
}

// -------------------------------------------------------------------- week

DateTime? _slotDay(PostSummary p) {
  final d = CairoTime.parse(p.slotTime);
  return d == null ? null : DateTime(d.year, d.month, d.day);
}

class _WeekView extends StatefulWidget {
  const _WeekView({
    required this.start,
    required this.today,
    required this.range,
    required this.posts,
    required this.canAdd,
    required this.onAdd,
    this.foldPosted = true,
    this.showOrganic = true,
    this.paidByDay = const {},
  });

  /// The Organic lane (posts, moments, shoots) and the Paid lane entries by
  /// day (`yyyy-mm-dd`), for the restructured Plan.
  final bool showOrganic;
  final Map<String, List<PaidLaneItem>> paidByDay;
  final bool foldPosted;
  final DateTime start;
  final DateTime today;
  final CalendarRange range;
  final List<PostSummary> posts;
  final bool canAdd;
  final Future<void> Function(DateTime day) onAdd;

  @override
  State<_WeekView> createState() => _WeekViewState();
}

class _WeekViewState extends State<_WeekView> {
  final _todayKey = GlobalKey();

  @override
  void initState() {
    super.initState();
    _showToday();
  }

  @override
  void didUpdateWidget(_WeekView old) {
    super.didUpdateWidget(old);
    if (old.start != widget.start) _showToday();
  }

  /// Opens the week with today in view, not at the top of Saturday.
  void _showToday() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final ctx = _todayKey.currentContext;
      if (!mounted || ctx == null) return;
      Scrollable.ensureVisible(ctx, duration: Duration.zero);
    });
  }

  @override
  Widget build(BuildContext context) {
    final start = widget.start;
    final today = widget.today;
    final range = widget.range;
    final posts = widget.posts;
    final canAdd = widget.canAdd;
    final onAdd = widget.onAdd;
    final days = [for (var i = 0; i < 7; i++) CairoTime.addDays(start, i)];
    Widget block(DateTime day) {
      final dayPosts = [
        for (final p in posts)
          if (_slotDay(p) case final d? when CairoTime.sameDay(d, day)) p,
      ]..sort((a, b) => (a.slotTime ?? '').compareTo(b.slotTime ?? ''));
      final moments = [
        for (final m in range.moments)
          if (CairoTime.parse(m.effectiveDate ?? m.date) case final d?
              when CairoTime.sameDay(d, day))
            m,
      ];
      final shoots = [
        for (final s in range.shoots)
          if (CairoTime.parse(s.shootDate) case final d?
              when CairoTime.sameDay(d, day))
            s,
      ];
      return _DayBlock(
        day: day,
        isToday: CairoTime.sameDay(day, today),
        posts: dayPosts,
        moments: moments,
        shoots: shoots,
        canAdd: canAdd,
        onAdd: () => onAdd(day),
        column: context.isWideScreen,
        foldPosted: widget.foldPosted,
        showOrganic: widget.showOrganic,
        paid: widget.paidByDay[CairoTime.date(day)] ?? const [],
      );
    }

    return LayoutBuilder(
      builder: (context, box) {
        if (context.isWideScreen) {
          return Row(
            key: const ValueKey('week-wide'),
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              for (final d in days)
                Expanded(
                  child: SingleChildScrollView(
                    padding: const EdgeInsets.all(StudioSpacing.sm),
                    child: block(d),
                  ),
                ),
            ],
          );
        }
        // Seven blocks, all built at once, so today's block always exists to
        // be scrolled into view.
        return SingleChildScrollView(
          key: const ValueKey('week-days'),
          padding: const EdgeInsets.fromLTRB(
            StudioSpacing.gutter,
            StudioSpacing.xs,
            StudioSpacing.gutter,
            StudioSpacing.gutter,
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              for (final d in days)
                CairoTime.sameDay(d, today)
                    ? KeyedSubtree(key: _todayKey, child: block(d))
                    : block(d),
            ],
          ),
        );
      },
    );
  }
}

class _DayBlock extends StatelessWidget {
  const _DayBlock({
    required this.day,
    required this.isToday,
    required this.posts,
    required this.moments,
    required this.shoots,
    required this.canAdd,
    required this.onAdd,
    this.column = false,
    this.foldPosted = true,
    this.showOrganic = true,
    this.paid = const [],
  });

  final bool showOrganic;
  final List<PaidLaneItem> paid;

  /// Published posts fold into one chip (false: they are the ask, show them).
  final bool foldPosted;

  /// A column of the wide week grid: short heading, stacked tiles.
  final bool column;
  final DateTime day;
  final bool isToday;
  final List<PostSummary> posts;
  final List<StudioMoment> moments;
  final List<ShootBrief> shoots;
  final bool canAdd;
  final VoidCallback onAdd;

  @override
  Widget build(BuildContext context) {
    final c = CalendarStrings.of(context);
    final ar = isArabic(context);
    final textTheme = Theme.of(context).textTheme;
    final dateKey = CairoTime.date(day);
    return Container(
      key: ValueKey('day-$dateKey'),
      margin: EdgeInsets.only(
        bottom: column ? StudioSpacing.md : StudioSpacing.sm,
      ),
      child: Column(
        crossAxisAlignment: column
            ? CrossAxisAlignment.stretch
            : CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Flexible(
                child: Semantics(
                  label: isToday
                      ? '${c.today}, ${CairoFormat.full(day, ar)}'
                      : CairoFormat.full(day, ar),
                  excludeSemantics: true,
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: StudioSpacing.sm,
                      vertical: StudioSpacing.xxs,
                    ),
                    decoration: BoxDecoration(
                      color: isToday ? StudioColors.berryPink : null,
                      borderRadius: BorderRadius.circular(StudioRadii.sm),
                    ),
                    child: Text(
                      column
                          ? '${CairoFormat.weekday(day, ar)} ${day.day}'
                          : CairoFormat.full(day, ar),
                      overflow: TextOverflow.ellipsis,
                      style: textTheme.titleSmall?.copyWith(
                        color: isToday ? Colors.white : null,
                      ),
                    ),
                  ),
                ),
              ),
              const Spacer(),
              if (canAdd)
                IconButton(
                  key: ValueKey('day-add-$dateKey'),
                  tooltip: c.addPost,
                  visualDensity: VisualDensity.compact,
                  padding: EdgeInsets.zero,
                  constraints: const BoxConstraints.tightFor(
                    width: 36,
                    height: 32,
                  ),
                  icon: const Icon(Icons.add, size: 20),
                  onPressed: onAdd,
                ),
            ],
          ),
          if (paid.isNotEmpty) PaidLaneBlock(day: dateKey, items: paid),
          if (showOrganic && (moments.isNotEmpty || shoots.isNotEmpty))
            Padding(
              padding: const EdgeInsets.only(bottom: StudioSpacing.xs),
              child: Wrap(
                spacing: StudioSpacing.sm,
                runSpacing: StudioSpacing.xs,
                children: [
                  for (final m in moments)
                    StudioActionChip(
                      key: ValueKey('moment-chip-${m.id}'),
                      avatar: const Icon(Icons.star_outline, size: 16),
                      label: Text(m.title),
                      visualDensity: VisualDensity.compact,
                      onPressed: () => column
                          ? context.go('/plan/moment/${m.id}')
                          : MomentSheet.show(context, m),
                    ),
                  for (final s in shoots)
                    StudioActionChip(
                      avatar: const Icon(Icons.videocam_outlined, size: 16),
                      label: Text(s.title),
                      visualDensity: VisualDensity.compact,
                      onPressed: () => context.push('/shoots/${s.id}'),
                    ),
                ],
              ),
            ),
          if (showOrganic &&
              posts.isEmpty &&
              paid.isEmpty &&
              moments.isEmpty &&
              shoots.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: StudioSpacing.xs),
              child: Text(c.nothingPlanned, style: textTheme.bodySmall),
            ),
          for (final p in posts)
            if (!foldPosted || !isPublishedPost(p))
              PostTile(post: p, stacked: column, dense: !column),
          // Published posts fold into one "N posted" chip.
          PostedGroup(
            groupKey: 'calendar',
            compact: true,
            count: foldPosted ? posts.where(isPublishedPost).length : 0,
            children: [
              for (final p in posts.where(isPublishedPost))
                PostTile(post: p, stacked: column, dense: !column),
            ],
          ),
        ],
      ),
    );
  }
}

// ------------------------------------------------------------------- month

class _MonthView extends ConsumerWidget {
  const _MonthView({
    required this.anchor,
    required this.today,
    required this.posts,
    required this.moments,
  });

  final DateTime anchor;
  final DateTime today;
  final List<PostSummary> posts;
  final List<StudioMoment> moments;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = CalendarStrings.of(context);
    final ar = isArabic(context);
    final first = DateTime(anchor.year, anchor.month, 1);
    final last = DateTime(anchor.year, anchor.month + 1, 0);
    var cursor = CairoTime.weekStart(first);
    final weeks = <List<DateTime>>[];
    while (!cursor.isAfter(last)) {
      weeks.add([for (var i = 0; i < 7; i++) CairoTime.addDays(cursor, i)]);
      cursor = CairoTime.addDays(cursor, 7);
    }
    final byDay = <String, List<PostSummary>>{};
    for (final p in posts) {
      final d = _slotDay(p);
      if (d != null) byDay.putIfAbsent(CairoTime.date(d), () => []).add(p);
    }
    // A moment shows on the day it falls on (its effective date).
    final momentsByDay = <String, int>{};
    for (final m in moments) {
      final d = CairoTime.parse(m.effectiveDate ?? m.date);
      if (d != null) {
        momentsByDay.update(CairoTime.date(d), (n) => n + 1, ifAbsent: () => 1);
      }
    }
    return ListView(
      key: const ValueKey('month-grid'),
      padding: const EdgeInsets.all(StudioSpacing.gutter),
      children: [
        Row(
          children: [
            for (final d in weeks.first)
              Expanded(
                child: Center(
                  child: Text(
                    CairoFormat.weekday(d, ar),
                    style: StudioTextStyles.caption,
                  ),
                ),
              ),
          ],
        ),
        const SizedBox(height: StudioSpacing.xs),
        for (final w in weeks)
          Row(
            children: [
              for (final d in w)
                Expanded(
                  child: _MonthCell(
                    day: d,
                    inMonth: d.month == anchor.month,
                    isToday: CairoTime.sameDay(d, today),
                    posts: byDay[CairoTime.date(d)] ?? const [],
                    moments: momentsByDay[CairoTime.date(d)] ?? 0,
                    momentsLabel: context.count(
                      momentsByDay[CairoTime.date(d)] ?? 0,
                      one: 'moment',
                      many: 'moments',
                      ar: arMoment,
                    ),
                    onTap: () {
                      ref.read(calendarAnchorProvider.notifier).state = d;
                      ref.read(calendarModeProvider.notifier).state =
                          CalendarMode.week;
                    },
                    label: c.postsCount(
                      (byDay[CairoTime.date(d)] ?? const []).length,
                    ),
                  ),
                ),
            ],
          ),
      ],
    );
  }
}

class _MonthCell extends StatelessWidget {
  const _MonthCell({
    required this.day,
    required this.inMonth,
    required this.isToday,
    required this.posts,
    required this.moments,
    required this.momentsLabel,
    required this.onTap,
    required this.label,
  });

  final DateTime day;
  final bool inMonth;
  final bool isToday;
  final List<PostSummary> posts;

  /// How many moments fall on this day, and how they are named for a reader.
  final int moments;
  final String momentsLabel;
  final VoidCallback onTap;
  final String label;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    return Semantics(
      label: [
        '${day.day}',
        if (posts.isNotEmpty) label,
        if (moments > 0) momentsLabel,
      ].join(', '),
      button: true,
      child: InkWell(
        key: ValueKey('month-cell-${CairoTime.date(day)}'),
        onTap: onTap,
        child: Container(
          height: 64,
          margin: const EdgeInsets.all(1),
          padding: const EdgeInsets.all(StudioSpacing.xs),
          decoration: BoxDecoration(
            color: isToday ? StudioColors.blushPale : Colors.white,
            border: Border.all(
              color: isToday ? StudioColors.berryPink : StudioColors.border,
            ),
            borderRadius: BorderRadius.circular(StudioRadii.sm),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                '${day.day}',
                style: textTheme.labelMedium?.copyWith(
                  color: inMonth ? null : StudioColors.plumMuted,
                ),
              ),
              const Spacer(),
              if (moments > 0)
                Icon(
                  Icons.star_outline,
                  key: ValueKey('month-moment-${CairoTime.date(day)}'),
                  size: 12,
                  color: StudioColors.berryPink,
                ),
              if (posts.isNotEmpty)
                Wrap(
                  spacing: 2,
                  runSpacing: 2,
                  children: [
                    for (final p in posts.take(4))
                      Container(
                        width: 8,
                        height: 8,
                        decoration: BoxDecoration(
                          color:
                              postStateColors[p.postState ?? PostState.unknown]!
                                  .background,
                          shape: BoxShape.circle,
                          border: Border.all(color: StudioColors.border),
                        ),
                      ),
                    if (posts.length > 4)
                      Text('+${posts.length - 4}', style: textTheme.labelSmall),
                  ],
                ),
            ],
          ),
        ),
      ),
    );
  }
}
