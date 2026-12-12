import '../../../shared/studio_chips.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/l10n/studio_labels.dart';
import '../../../core/theme/studio_tokens.dart';
import '../../../data/models/studio_enums.dart';
import '../../../data/models/studio_models.dart';
import '../../pieces/pieces_strings.dart';
import '../calendar_strings.dart';
import 'calendar_widgets.dart';
import '../../../shared/media/studio_media_widgets.dart';
import '../../../shared/person_text.dart';
import '../../../shared/studio_error_text.dart';
import '../../../shared/studio_toast.dart';
import '../../../core/l10n/plural.dart';
import '../../../shared/studio_tr.dart';
import '../../session/state/studio_session_notifier.dart';
import '../../settings/presentation/moment_forms.dart';
import '../data/calendar_repository.dart';
import '../state/cairo_format.dart';
import '../state/cairo_time.dart';
import '../state/calendar_state.dart';

/// The channel chips, as a wrapped block inside the filter sheet.
class ChannelFilter extends ConsumerWidget {
  const ChannelFilter({super.key, required this.selected});

  final PostChannel? selected;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = CalendarStrings.of(context);
    final names = PiecesStrings.of(context);
    void set(PostChannel? v) =>
        ref.read(calendarChannelFilterProvider.notifier).state = v;
    return Wrap(
      key: const ValueKey('channel-filter'),
      spacing: StudioSpacing.sm,
      runSpacing: StudioSpacing.xs,
      children: [
        StudioChoiceChip(
          key: const ValueKey('channel-all'),
          label: Text(c.allChannels),
          selected: selected == null,
          onSelected: (_) => set(null),
        ),
        for (final ch in PostChannel.values)
          if (ch != PostChannel.unknown)
            StudioChoiceChip(
              key: ValueKey('channel-${ch.wire}'),
              avatar: Icon(channelIcon(ch), size: 16),
              label: Text(names.channel(ch)),
              selected: selected == ch,
              onSelected: (_) => set(selected == ch ? null : ch),
            ),
      ],
    );
  }
}

/// The status chips, as a wrapped block inside the filter sheet. Posts are
/// filtered by their status (the wire names, worded by
/// [PiecesStrings.postState]).
class StatusFilter extends ConsumerWidget {
  const StatusFilter({super.key, required this.selected});

  final PostState? selected;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    void set(PostState? v) =>
        ref.read(calendarStatusFilterProvider.notifier).state = v;
    return Wrap(
      key: const ValueKey('status-filter'),
      spacing: StudioSpacing.sm,
      runSpacing: StudioSpacing.xs,
      children: [
        StudioChoiceChip(
          key: const ValueKey('status-all'),
          label: Text(context.tr('Any status', 'أي حالة')),
          selected: selected == null,
          onSelected: (_) => set(null),
        ),
        for (final s in PostState.values)
          if (s != PostState.unknown)
            StudioChoiceChip(
              key: ValueKey('status-${s.wire}'),
              label: Text(PiecesStrings.of(context).postState(s)),
              selected: selected == s,
              onSelected: (_) => set(selected == s ? null : s),
            ),
      ],
    );
  }
}

/// The filter sheet: channel and status chips, applied at once, and a button
/// that clears both.
class CalendarFilterSheet extends ConsumerWidget {
  const CalendarFilterSheet({super.key});

  static Future<void> show(BuildContext context) => showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    backgroundColor: Colors.white,
    builder: (_) => const CalendarFilterSheet(),
  );

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = CalendarStrings.of(context);
    final channel = ref.watch(calendarChannelFilterProvider);
    final status = ref.watch(calendarStatusFilterProvider);
    final heading = Theme.of(context).textTheme.titleSmall;
    return SafeArea(
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxHeight: MediaQuery.of(context).size.height * 0.8,
        ),
        child: ListView(
          key: const ValueKey('filter-sheet'),
          shrinkWrap: true,
          padding: const EdgeInsets.fromLTRB(
            StudioSpacing.gutter,
            0,
            StudioSpacing.gutter,
            StudioSpacing.xl,
          ),
          children: [
            Text(c.channelSection, style: heading),
            const SizedBox(height: StudioSpacing.sm),
            ChannelFilter(selected: channel),
            const SizedBox(height: StudioSpacing.xl),
            Text(c.statusSection, style: heading),
            const SizedBox(height: StudioSpacing.sm),
            StatusFilter(selected: status),
            const SizedBox(height: StudioSpacing.xl),
            Align(
              alignment: AlignmentDirectional.centerStart,
              child: OutlinedButton(
                key: const ValueKey('filters-clear'),
                onPressed: channel == null && status == null
                    ? null
                    : () {
                        ref.read(calendarChannelFilterProvider.notifier).state =
                            null;
                        ref.read(calendarStatusFilterProvider.notifier).state =
                            null;
                      },
                child: Text(c.clearFilters),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// One thin row of deletable chips for the filters that are on. Nothing when
/// no filter is on.
class ActiveFilterPills extends ConsumerWidget {
  const ActiveFilterPills({
    super.key,
    required this.channel,
    required this.status,
  });

  final PostChannel? channel;
  final PostState? status;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (channel == null && status == null) return const SizedBox.shrink();
    final names = PiecesStrings.of(context);
    return SizedBox(
      height: 40,
      child: ListView(
        key: const ValueKey('filter-pills'),
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: StudioSpacing.gutter),
        children: [
          if (channel != null)
            _Pill(
              key: const ValueKey('pill-channel'),
              label: names.channel(channel!),
              onDeleted: () =>
                  ref.read(calendarChannelFilterProvider.notifier).state = null,
            ),
          if (status != null)
            _Pill(
              key: const ValueKey('pill-status'),
              label: PiecesStrings.of(context).postState(status!),
              onDeleted: () =>
                  ref.read(calendarStatusFilterProvider.notifier).state = null,
            ),
        ],
      ),
    );
  }
}

class _Pill extends StatelessWidget {
  const _Pill({super.key, required this.label, required this.onDeleted});

  final String label;
  final VoidCallback onDeleted;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsetsDirectional.only(end: StudioSpacing.sm),
    child: Center(
      child: InputChip(
        label: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 104),
          child: Text(label, maxLines: 1, overflow: TextOverflow.ellipsis),
        ),
        visualDensity: VisualDensity.compact,
        materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
        padding: EdgeInsets.zero,
        labelPadding: const EdgeInsetsDirectional.only(start: 8, end: 2),
        deleteIconBoxConstraints: const BoxConstraints.tightFor(
          width: 24,
          height: 24,
        ),
        onDeleted: onDeleted,
        deleteButtonTooltipMessage: CalendarStrings.of(context).clearFilters,
      ),
    ),
  );
}

/// "What changed": moved, skipped, put back and added posts of the last days,
/// newest first. A row opens the post. The line is the server's own words.
class CalendarChangesSheet extends ConsumerStatefulWidget {
  const CalendarChangesSheet({super.key});

  static Future<void> show(BuildContext context) => showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    backgroundColor: Colors.white,
    builder: (_) => const CalendarChangesSheet(),
  );

  @override
  ConsumerState<CalendarChangesSheet> createState() => _ChangesState();
}

class _ChangesState extends ConsumerState<CalendarChangesSheet> {
  int _days = 7;

  @override
  Widget build(BuildContext context) {
    final value = ref.watch(calendarChangesProvider(_days));
    final labels = StudioLabels.of(context);
    final theme = Theme.of(context);
    return SafeArea(
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxHeight: MediaQuery.sizeOf(context).height * 0.8,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: const EdgeInsets.symmetric(
                horizontal: StudioSpacing.gutter,
              ),
              child: Text(
                context.tr('What changed', 'إيه اللي اتغيّر'),
                style: theme.textTheme.headlineSmall,
              ),
            ),
            Padding(
              padding: const EdgeInsets.all(StudioSpacing.gutter),
              child: Wrap(
                spacing: StudioSpacing.sm,
                children: [
                  for (final d in const [1, 7, 30])
                    StudioChoiceChip(
                      key: ValueKey('changes-days-$d'),
                      label: Text(
                        d == 1
                            ? context.tr('Last day', 'آخر يوم')
                            : context.tr('Last $d days', 'آخر ${arDay.of(d)}'),
                      ),
                      selected: _days == d,
                      onSelected: (_) => setState(() => _days = d),
                    ),
                ],
              ),
            ),
            Flexible(
              child: value.when(
                loading: () => const Padding(
                  padding: EdgeInsets.all(StudioSpacing.xl),
                  child: Center(child: CircularProgressIndicator()),
                ),
                error: (e, _) => Padding(
                  padding: const EdgeInsets.all(StudioSpacing.gutter),
                  child: Text(
                    studioErrorMessage(
                      e,
                      ar: Localizations.localeOf(context).languageCode == 'ar',
                    ),
                  ),
                ),
                data: (r) => r.items.isEmpty
                    ? Padding(
                        key: const ValueKey('changes-empty'),
                        padding: const EdgeInsets.all(StudioSpacing.gutter),
                        child: Text(
                          context.tr(
                            'Nothing changed in this time.',
                            'مفيش حاجة اتغيّرت في المدة دي.',
                          ),
                        ),
                      )
                    : ListView(
                        key: const ValueKey('changes-list'),
                        shrinkWrap: true,
                        children: [
                          for (final c in r.items)
                            ListTile(
                              key: ValueKey('change-${c.id}'),
                              leading: SizedBox(
                                width: 40,
                                height: 50,
                                child: StudioThumb(media: c.post.thumb),
                              ),
                              title: PersonText(c.text),
                              subtitle: Text(
                                [
                                  labels.changeKind(c.kind),
                                  if (c.by != null) c.by!.fullName,
                                  CairoFormat.stamp(
                                    c.at,
                                    Localizations.localeOf(
                                          context,
                                        ).languageCode ==
                                        'ar',
                                  ),
                                ].join(' · '),
                              ),
                              onTap: () {
                                Navigator.pop(context);
                                context.push('/calendar/post/${c.post.id}');
                              },
                            ),
                        ],
                      ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// "Won't post": the skipped posts of the window on screen, with "Put back"
/// where the post's own `actions` allow it.
class SkippedPostsSheet extends ConsumerWidget {
  const SkippedPostsSheet({super.key, required this.window});

  final CalendarWindow window;

  static Future<void> show(BuildContext context, CalendarWindow window) =>
      showModalBottomSheet<void>(
        context: context,
        isScrollControlled: true,
        showDragHandle: true,
        backgroundColor: Colors.white,
        builder: (_) => SkippedPostsSheet(window: window),
      );

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final value = ref.watch(skippedPostsProvider(window));
    final theme = Theme.of(context);
    return SafeArea(
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxHeight: MediaQuery.sizeOf(context).height * 0.8,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: const EdgeInsets.symmetric(
                horizontal: StudioSpacing.gutter,
              ),
              child: Text(
                context.tr('Won\'t post', 'مش هيتنشر'),
                style: theme.textTheme.headlineSmall,
              ),
            ),
            Padding(
              padding: const EdgeInsets.all(StudioSpacing.gutter),
              child: Text(
                '${CairoFormat.isoDay(window.from, context.isAr)} - ${CairoFormat.isoDay(window.to, context.isAr)}',
                style: theme.textTheme.bodySmall,
              ),
            ),
            Flexible(
              child: value.when(
                loading: () => const Padding(
                  padding: EdgeInsets.all(StudioSpacing.xl),
                  child: Center(child: CircularProgressIndicator()),
                ),
                error: (e, _) => Padding(
                  padding: const EdgeInsets.all(StudioSpacing.gutter),
                  child: Text(
                    studioErrorMessage(
                      e,
                      ar: Localizations.localeOf(context).languageCode == 'ar',
                    ),
                  ),
                ),
                data: (r) {
                  final posts = [
                    for (final p in r.posts)
                      if (p.status == PostStatus.cancelled) p,
                  ];
                  if (posts.isEmpty) {
                    return Padding(
                      key: const ValueKey('skipped-empty'),
                      padding: const EdgeInsets.all(StudioSpacing.gutter),
                      child: Text(
                        context.tr(
                          'Nothing is marked Won\'t post in this window.',
                          'مفيش بوست متعلّم «مش هيتنشر» في الفترة دي.',
                        ),
                      ),
                    );
                  }
                  return ListView(
                    key: const ValueKey('skipped-list'),
                    shrinkWrap: true,
                    children: [
                      for (final p in posts)
                        ListTile(
                          key: ValueKey('skipped-${p.id}'),
                          leading: SizedBox(
                            width: 40,
                            height: 50,
                            child: StudioThumb(media: p.thumb),
                          ),
                          title: PersonText(p.title),
                          subtitle: Text(
                            CairoFormat.stamp(
                              p.slotTime,
                              Localizations.localeOf(context).languageCode ==
                                  'ar',
                            ),
                          ),
                          trailing: _PutBack(postId: p.id),
                          onTap: () {
                            Navigator.pop(context);
                            context.push('/calendar/post/${p.id}');
                          },
                        ),
                    ],
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// The "Put back" button of a skipped post: shown only when the post's own
/// `actions` list has `reopen` (the range rows carry no actions, so the post
/// is read first). It sets the post's slot again, which reopens it.
class _PutBack extends ConsumerStatefulWidget {
  const _PutBack({required this.postId});
  final String postId;

  @override
  ConsumerState<_PutBack> createState() => _PutBackState();
}

class _PutBackState extends ConsumerState<_PutBack> {
  bool _busy = false;

  @override
  Widget build(BuildContext context) {
    final post = ref.watch(postProvider(widget.postId)).valueOrNull;
    if (post == null || !post.actions.contains('reopen')) {
      return const SizedBox.shrink();
    }
    return TextButton(
      key: ValueKey('put-back-${widget.postId}'),
      onPressed: _busy
          ? null
          : () async {
              final done = context.tr(
                'Put back on the calendar.',
                'اترجع على الكاليندر.',
              );
              final ar = Localizations.localeOf(context).languageCode == 'ar';
              setState(() => _busy = true);
              try {
                await ref
                    .read(calendarRepositoryProvider)
                    .postSet(
                      postId: post.id,
                      slotTime: post.slotTime,
                      baseModified: post.modified,
                    );
                showStudioToast(done);
                ref.invalidate(skippedPostsProvider);
              } catch (e) {
                showStudioToast(
                  studioErrorMessage(e, ar: ar),
                  duration: studioErrorToastDuration,
                );
                if (mounted) setState(() => _busy = false);
              }
            },
      child: Text(context.tr('Put back', 'رجّعه')),
    );
  }
}

/// A moment on the calendar: what it is, when, and "Move this moment" where
/// its `actions` allow it.
class MomentSheet extends ConsumerWidget {
  const MomentSheet({super.key, required this.moment, this.onClose});

  final StudioMoment moment;

  /// Set when the moment is the side panel of Plan (a wide window): the close
  /// button shows and "Move this moment" does not pop a sheet first.
  final VoidCallback? onClose;

  static Future<void> show(BuildContext context, StudioMoment moment) =>
      showModalBottomSheet<void>(
        context: context,
        showDragHandle: true,
        backgroundColor: Colors.white,
        builder: (_) => MomentSheet(moment: moment),
      );

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final me = ref.watch(studioSessionProvider).valueOrNull;
    final theme = Theme.of(context);
    final when = moment.effectiveDate ?? moment.date;
    final canMove = moment.actions.contains('move') && me != null;
    final d = CairoTime.parse(when);
    final panel = onClose != null;
    final content = SafeArea(
      child: Padding(
        padding: EdgeInsets.fromLTRB(
          StudioSpacing.gutter,
          panel ? StudioSpacing.md : 0,
          StudioSpacing.gutter,
          StudioSpacing.lg,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (panel)
              Align(
                alignment: AlignmentDirectional.centerEnd,
                child: IconButton(
                  key: const ValueKey('moment-panel-close'),
                  tooltip: context.tr('Close', 'قفل'),
                  icon: const Icon(Icons.close),
                  onPressed: onClose,
                ),
              ),
            PersonText(moment.title, style: theme.textTheme.headlineSmall),
            const SizedBox(height: StudioSpacing.xs),
            Text(
              [
                MomentForms.kindName(context, moment.kind),
                if (d != null) CairoFormat.full(d, context.isAr),
                if (moment.endDate != null)
                  context.tr(
                    'until ${CairoFormat.isoDay(moment.endDate, false)}',
                    'لحد ${CairoFormat.isoDay(moment.endDate, true)}',
                  ),
              ].where((e) => e.isNotEmpty).join(' · '),
              style: theme.textTheme.bodySmall,
            ),
            if (moment.note != null && moment.note!.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(top: StudioSpacing.sm),
                child: PersonText(moment.note!),
              ),
            if (canMove)
              Padding(
                padding: const EdgeInsets.only(top: StudioSpacing.lg),
                child: FilledButton(
                  key: const ValueKey('moment-move-this'),
                  onPressed: () async {
                    final nav = Navigator.of(context);
                    if (!panel) nav.pop();
                    await MomentForms.move(nav.context, ref, moment);
                  },
                  child: Text(context.tr('Move this moment', 'انقل الموعد ده')),
                ),
              ),
          ],
        ),
      ),
    );
    return panel
        ? SingleChildScrollView(
            key: const ValueKey('moment-panel'),
            child: content,
          )
        : content;
  }
}
