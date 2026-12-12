import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:uuid/uuid.dart';

import '../../../core/network/studio_api.dart';
import '../../../core/roles/studio_role.dart';
import '../../../core/theme/studio_tokens.dart';
import '../../../data/models/studio_enums.dart';
import '../../../data/models/studio_models.dart';
import '../../../shared/layout/studio_layout.dart';
import '../../../shared/layout/tab_workspace.dart';
import '../../../shared/media/studio_network_image.dart';
import '../../../shared/person_name.dart';
import '../../../shared/studio_async_view.dart';
import '../../../shared/studio_error_text.dart';
import '../../../shared/studio_toast.dart';
import '../../../shared/view_edit_scaffold.dart';
import '../../calendar/state/cairo_time.dart';
import '../../inbox/state/inbox_state.dart';
import '../../session/state/studio_session_notifier.dart';
import '../../shell/more_strings.dart';
import '../jobs_data.dart';
import '../jobs_strings.dart';

const jobsRoute = '/more/jobs';

String _two(int n) => n.toString().padLeft(2, '0');
String _clock(String? iso) {
  final d = CairoTime.parse(iso);
  return d == null ? '' : '${_two(d.hour)}:${_two(d.minute)}';
}

/// More > Jobs: the data jobs Claude previewed, and (for the founder) the
/// button that applies a preview. Wide: the list with a side panel; phone:
/// the list, then a page.
class JobsScreen extends ConsumerWidget {
  const JobsScreen({super.key, this.selectedId});

  final String? selectedId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = JobsStrings.of(context);
    final id = selectedId;
    final workspace = TabWorkspace(
      selectedId: id,
      detailPath: (id) => '$jobsRoute/$id',
      detailWidth: MediaQuery.sizeOf(context).width >= 1440 ? 600 : 480,
      listBuilder: (context, selected, open) =>
          _JobsList(selectedId: selected, onOpen: open),
      detailBuilder: (context, id) => JobRunPanel(runId: id),
    );
    if (!context.isWideScreen && id != null) {
      final run = ref
          .watch(jobRunsProvider)
          .valueOrNull
          ?.where((r) => r.runId == id)
          .firstOrNull;
      return ViewEditScaffold(
        contentWidth: StudioContentWidth.full,
        title: run == null ? t.title : t.jobName(run.job, run.jobTitle),
        parentRoute: jobsRoute,
        body: workspace,
      );
    }
    return ViewEditScaffold(
      contentWidth: StudioContentWidth.full,
      title: t.title,
      parentRoute: '/more',
      actions: [
        IconButton(
          key: const ValueKey('jobs-refresh'),
          tooltip: t.refresh,
          icon: const Icon(Icons.refresh),
          onPressed: () => ref.invalidate(jobRunsProvider),
        ),
      ],
      body: workspace,
    );
  }
}

class _JobsList extends ConsumerWidget {
  const _JobsList({required this.selectedId, required this.onOpen});

  final String? selectedId;
  final void Function(String id) onOpen;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = JobsStrings.of(context);
    final founder =
        ref.watch(studioSessionProvider).valueOrNull?.primaryRole ==
        StudioRole.founder;
    final now = ref.watch(studioNowProvider)();
    return StudioAsyncView<List<JobRun>>(
      value: ref.watch(jobRunsProvider),
      onRetry: () => ref.invalidate(jobRunsProvider),
      empty: StudioEmptyConfig(
        purpose: t.empty,
        firstStep: t.emptyFirstStep,
        icon: Icons.checklist,
      ),
      builder: (context, runs) {
        final view = JobsListView.of(runs, now);
        Widget group(String title, List<JobRun> rows, String key) => Column(
          key: ValueKey(key),
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(
                StudioSpacing.gutter,
                StudioSpacing.md,
                StudioSpacing.gutter,
                StudioSpacing.xs,
              ),
              child: Text(title, style: Theme.of(context).textTheme.titleSmall),
            ),
            for (final r in rows)
              _RunTile(
                run: r,
                state: runState(r, view.all, now),
                selected: r.runId == selectedId,
                onTap: () => onOpen(r.runId),
              ),
          ],
        );
        return RefreshIndicator(
          onRefresh: () async {
            ref.invalidate(jobRunsProvider);
            await ref.read(jobRunsProvider.future);
          },
          child: ListView(
            key: const ValueKey('jobs-list'),
            physics: const AlwaysScrollableScrollPhysics(),
            children: [
              if (view.waiting.isNotEmpty)
                group(t.waitingGroup(founder), view.waiting, 'jobs-waiting'),
              if (view.recent.isNotEmpty)
                group(t.recentGroup, view.recent, 'jobs-recent'),
            ],
          ),
        );
      },
    );
  }
}

class _RunTile extends StatelessWidget {
  const _RunTile({
    required this.run,
    required this.state,
    required this.selected,
    required this.onTap,
  });

  final JobRun run;
  final RunState state;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final t = JobsStrings.of(context);
    final more = MoreStrings.of(context);
    final isApply = run.mode == JobMode.apply;
    final who = personName(run.by);
    return ListTile(
      key: ValueKey('job-run-${run.runId}'),
      selected: selected,
      leading: Icon(
        switch (state) {
          RunState.waiting => Icons.hourglass_empty,
          RunState.failed => Icons.error_outline,
          _ => Icons.check_circle_outline,
        },
        color: state == RunState.failed
            ? Theme.of(context).colorScheme.error
            : null,
      ),
      title: Text(t.jobName(run.job, run.jobTitle)),
      subtitle: Text(
        '${t.mode(isApply)} · ${t.state(state)} · ${t.changes(run.itemCount)}'
        '\n${t.ranBy(who, more.dateTime(run.at))}',
      ),
      isThreeLine: true,
      onTap: onTap,
    );
  }
}

/// One run opened: counts, items, expiry and (founder) Apply.
class JobRunPanel extends ConsumerStatefulWidget {
  const JobRunPanel({super.key, required this.runId});

  final String runId;

  @override
  ConsumerState<JobRunPanel> createState() => _JobRunPanelState();
}

class _JobRunPanelState extends ConsumerState<JobRunPanel> {
  bool _busy = false;
  JobRun? _result;
  String? _requestId;

  Future<void> _apply(JobRun run) async {
    final t = JobsStrings.of(context);
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        key: const ValueKey('jobs-confirm'),
        title: Text(t.confirmApply(run.itemCount)),
        content: Text(t.confirmBody),
        actions: [
          TextButton(
            key: const ValueKey('jobs-confirm-cancel'),
            onPressed: () => Navigator.of(ctx).pop(false),
            child: Text(t.cancel),
          ),
          FilledButton(
            key: const ValueKey('jobs-confirm-apply'),
            onPressed: () => Navigator.of(ctx).pop(true),
            child: Text(t.apply),
          ),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    setState(() => _busy = true);
    // One key per attempt: a retry after a dropped connection returns the
    // first answer and changes nothing twice.
    _requestId ??= const Uuid().v4();
    try {
      final done = await ref
          .read(studioApiProvider)
          .jobsApply(
            job: run.job,
            params: run.params,
            previewRunId: run.runId,
            requestId: _requestId,
          );
      _requestId = null;
      ref.invalidate(jobRunsProvider);
      if (!mounted) return;
      setState(() {
        _result = done;
        _busy = false;
      });
      showStudioToast(t.appliedResult(done.itemCount));
    } catch (e) {
      if (!mounted) return;
      setState(() => _busy = false);
      if (e is StudioValidation && e.field == 'preview_run_id') {
        _requestId = null;
        ref.invalidate(jobRunsProvider);
        showStudioToast(t.expiredHelp, duration: studioErrorToastDuration);
      } else {
        if (e is! StudioNetworkError) _requestId = null;
        showStudioError(context, e);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = JobsStrings.of(context);
    final more = MoreStrings.of(context);
    final role = ref.watch(studioSessionProvider).valueOrNull?.primaryRole;
    final now = ref.watch(studioNowProvider)();
    final value = ref.watch(jobRunsProvider);
    return StudioAsyncView<List<JobRun>>(
      value: value,
      onRetry: () => ref.invalidate(jobRunsProvider),
      empty: StudioEmptyConfig(purpose: t.notFound, firstStep: ''),
      builder: (context, runs) {
        final run = runs.where((r) => r.runId == widget.runId).firstOrNull;
        if (run == null) {
          return Center(
            child: Padding(
              padding: const EdgeInsets.all(StudioSpacing.xl),
              child: Text(t.notFound, textAlign: TextAlign.center),
            ),
          );
        }
        final state = runState(run, runs, now);
        final blocked = applyBlocked(run, role, runs, now);
        final items = JobItem.parseAll(run.items);
        final errors = JobErrorRow.of(run);
        final counts = JobErrorRow.plainCounts(run);
        final theme = Theme.of(context);
        final isPreview = run.mode == JobMode.preview;
        final until = CairoTime.parse(run.validUntil);
        String? expiryLine;
        if (isPreview && until != null && state != RunState.applied) {
          expiryLine = state == RunState.expired
              ? t.expiredAt(_clock(run.validUntil))
              : t.usableUntil(_clock(run.validUntil));
        }
        final note = switch (blocked) {
          NoApply.notFounder => role == StudioRole.lead ? t.leadHelp : null,
          NoApply.policy => t.botHelp,
          NoApply.tooMany => t.truncatedHelp,
          NoApply.notWaiting when state == RunState.expired => t.expiredHelp,
          _ => null,
        };
        return ListView(
          key: const ValueKey('job-panel'),
          padding: const EdgeInsets.all(StudioSpacing.gutter),
          children: [
            Text(
              t.jobName(run.job, run.jobTitle),
              style: theme.textTheme.titleLarge,
            ),
            const SizedBox(height: StudioSpacing.xs),
            Text(
              '${t.mode(run.mode == JobMode.apply)} · ${t.state(state)} · '
              '${t.changes(run.itemCount)}',
              key: const ValueKey('job-status'),
            ),
            Text(
              t.ranBy(personName(run.by), more.dateTime(run.at)),
              style: theme.textTheme.bodySmall,
            ),
            if (expiryLine != null)
              Padding(
                padding: const EdgeInsets.only(top: StudioSpacing.xs),
                child: Text(
                  expiryLine,
                  key: const ValueKey('job-expiry'),
                  style: theme.textTheme.bodyMedium,
                ),
              ),
            if (run.error != null && run.error!.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(top: StudioSpacing.sm),
                child: Text(
                  run.error!,
                  style: TextStyle(color: theme.colorScheme.error),
                ),
              ),
            if (_result != null) _ResultCard(result: _result!),
            if (note != null)
              Padding(
                padding: const EdgeInsets.only(top: StudioSpacing.sm),
                child: Text(
                  note,
                  key: const ValueKey('job-note'),
                  style: theme.textTheme.bodySmall,
                ),
              ),
            if (blocked == null && _result == null)
              Padding(
                padding: const EdgeInsets.only(top: StudioSpacing.md),
                child: Align(
                  alignment: AlignmentDirectional.centerStart,
                  child: FilledButton(
                    key: const ValueKey('job-apply'),
                    onPressed: _busy ? null : () => _apply(run),
                    child: Text(t.apply),
                  ),
                ),
              ),
            if (counts.isNotEmpty) ...[
              const SizedBox(height: StudioSpacing.lg),
              Text(t.countsTitle, style: theme.textTheme.titleSmall),
              const SizedBox(height: StudioSpacing.xs),
              Wrap(
                key: const ValueKey('job-counts'),
                spacing: StudioSpacing.sm,
                runSpacing: StudioSpacing.xs,
                children: [
                  for (final e in counts.entries)
                    Chip(label: Text('${t.count(e.key)}: ${e.value}')),
                ],
              ),
            ],
            const SizedBox(height: StudioSpacing.lg),
            Text(t.itemsTitle, style: theme.textTheme.titleSmall),
            const SizedBox(height: StudioSpacing.xs),
            if (items.isEmpty)
              Text(t.noItems)
            else
              for (final i in items) _ItemTile(item: i),
            if (errors.isNotEmpty) ...[
              const SizedBox(height: StudioSpacing.lg),
              Text(t.errorRowsTitle, style: theme.textTheme.titleSmall),
              const SizedBox(height: StudioSpacing.xs),
              for (final e in errors)
                ListTile(
                  key: ValueKey('job-error-${e.id}'),
                  dense: true,
                  contentPadding: EdgeInsets.zero,
                  leading: const Icon(Icons.error_outline),
                  title: Text(e.id),
                  subtitle: Text(e.error),
                ),
            ],
          ],
        );
      },
    );
  }
}

class _ResultCard extends StatelessWidget {
  const _ResultCard({required this.result});
  final JobRun result;

  @override
  Widget build(BuildContext context) {
    final t = JobsStrings.of(context);
    final failed = result.status == JobStatus.failed;
    return Card(
      key: const ValueKey('job-result'),
      margin: const EdgeInsets.only(top: StudioSpacing.md),
      child: Padding(
        padding: const EdgeInsets.all(StudioSpacing.md),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(t.resultTitle, style: Theme.of(context).textTheme.titleSmall),
            const SizedBox(height: StudioSpacing.xs),
            Text(
              failed
                  ? (result.error ?? t.state(RunState.failed))
                  : t.appliedResult(result.itemCount),
            ),
            for (final e in JobErrorRow.plainCounts(result).entries)
              Text('${t.count(e.key)}: ${e.value}'),
          ],
        ),
      ),
    );
  }
}

class _ItemTile extends StatelessWidget {
  const _ItemTile({required this.item});
  final JobItem item;

  @override
  Widget build(BuildContext context) {
    final t = JobsStrings.of(context);
    final theme = Theme.of(context);
    String v(String? s) => s ?? t.dash;
    return Padding(
      key: ValueKey('job-item-${item.id}'),
      padding: const EdgeInsets.symmetric(vertical: StudioSpacing.xs),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (item.thumb != null) ...[
                ClipRRect(
                  borderRadius: BorderRadius.circular(StudioSpacing.xs),
                  child: StudioNetworkImage(
                    key: ValueKey('job-thumb-${item.id}'),
                    url: item.thumb,
                    width: 56,
                    height: 56,
                  ),
                ),
                const SizedBox(width: StudioSpacing.sm),
              ],
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      item.title == null
                          ? item.id
                          : '${item.id}  ${item.title}',
                      style: theme.textTheme.titleSmall,
                    ),
                    for (final c in item.changes)
                      Text(
                        '${c.label ?? t.field(c.field)}: '
                        '${v(c.before)} → ${v(c.after)}',
                      ),
                    if (item.evidence != null)
                      Text(item.evidence!, style: theme.textTheme.bodySmall),
                  ],
                ),
              ),
            ],
          ),
          const Divider(height: StudioSpacing.md),
        ],
      ),
    );
  }
}
