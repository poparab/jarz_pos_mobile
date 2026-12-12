import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/network/studio_api.dart';
import '../../core/roles/studio_role.dart';
import '../../data/models/studio_enums.dart';
import '../../data/models/studio_models.dart';
import '../calendar/state/cairo_time.dart';
import '../inbox/state/inbox_state.dart';
import '../session/state/studio_session_notifier.dart';

/// The roles that see the Jobs screen (Apply is the founder's only).
bool rolesSeeJobs(StudioRole? role) =>
    role == StudioRole.founder || role == StudioRole.lead;

/// The recent job runs, newest first (`jobs.runs`, contract 1.15). A failed
/// read is an error the screen shows with Retry; the Today line ignores it.
final jobRunsProvider = FutureProvider.autoDispose<List<JobRun>>((ref) async {
  final page = await ref.watch(studioApiProvider).jobsRuns(limit: 100);
  return sortRuns(page.items);
});

/// Newest first by the run's own time, the run id breaking a tie.
List<JobRun> sortRuns(Iterable<JobRun> runs) {
  final out = runs.toList();
  out.sort((a, b) {
    final ta = CairoTime.parse(a.at);
    final tb = CairoTime.parse(b.at);
    final c = (tb ?? DateTime(0)).compareTo(ta ?? DateTime(0));
    return c != 0 ? c : b.runId.compareTo(a.runId);
  });
  return out;
}

/// Where a run stands, for its chip.
enum RunState {
  /// A finished preview the founder may still apply.
  waiting,

  /// A preview that was applied.
  applied,

  /// A preview past its 2 hours.
  expired,

  /// A finished preview nobody needs to apply here (the bot applies it, or it
  /// found nothing).
  previewed,

  /// A finished apply.
  done,
  failed,
}

/// True when [run] is a preview some later apply used.
bool previewApplied(JobRun run, Iterable<JobRun> all) =>
    run.mode == JobMode.preview &&
    all.any(
      (r) =>
          r.mode == JobMode.apply &&
          r.status == JobStatus.done &&
          r.previewRun == run.runId,
    );

/// True when a preview's `valid_until` has passed.
bool previewExpired(JobRun run, DateTime now) {
  final until = CairoTime.parse(run.validUntil);
  if (run.mode != JobMode.preview) return false;
  return run.expired == true || (until != null && now.isAfter(until));
}

RunState runState(JobRun run, Iterable<JobRun> all, DateTime now) {
  if (run.status == JobStatus.failed) return RunState.failed;
  if (run.mode == JobMode.apply) return RunState.done;
  if (previewApplied(run, all)) return RunState.applied;
  if (previewExpired(run, now)) return RunState.expired;
  if (run.applyPolicy == JobPolicy.founder && run.itemCount > 0) {
    return RunState.waiting;
  }
  return RunState.previewed;
}

/// Why Apply is not offered, or null when the founder may apply [run].
enum NoApply { notFounder, policy, notWaiting, tooMany }

NoApply? applyBlocked(
  JobRun run,
  StudioRole? role,
  Iterable<JobRun> all,
  DateTime now,
) {
  if (role != StudioRole.founder) return NoApply.notFounder;
  if (run.applyPolicy != JobPolicy.founder) return NoApply.policy;
  if (runState(run, all, now) != RunState.waiting) return NoApply.notWaiting;
  if (run.truncated) return NoApply.tooMany;
  return null;
}

/// The list the screen shows: the previews waiting on the founder on top, the
/// other runs under them.
class JobsListView {
  const JobsListView({
    required this.waiting,
    required this.recent,
    required this.all,
  });

  final List<JobRun> waiting;
  final List<JobRun> recent;
  final List<JobRun> all;

  factory JobsListView.of(Iterable<JobRun> runs, DateTime now) {
    final all = sortRuns(runs);
    final waiting = [
      for (final r in all)
        if (runState(r, all, now) == RunState.waiting) r,
    ];
    final ids = {for (final r in waiting) r.runId};
    return JobsListView(
      waiting: waiting,
      recent: [
        for (final r in all)
          if (!ids.contains(r.runId)) r,
      ],
      all: all,
    );
  }
}

/// The founder's pending previews, or 0 when the read failed or this is not
/// the founder (the Today line hides itself).
final jobsWaitingCountProvider = Provider.autoDispose<int>((ref) {
  final role = ref.watch(studioSessionProvider).valueOrNull?.primaryRole;
  if (role != StudioRole.founder) return 0;
  final runs = ref.watch(jobRunsProvider).valueOrNull;
  if (runs == null) return 0;
  final now = ref.watch(studioNowProvider)();
  return JobsListView.of(runs, now).waiting.length;
});

/// One changed field of one item: `angle: — → The standard`.
class JobChange {
  const JobChange(this.field, this.before, this.after, {this.label});
  final String field;

  /// The server's plain name of the field (`changes[].label`), when given.
  final String? label;
  final String? before;
  final String? after;
}

/// One item of a run, read out of the loose `{id, ...}` map the server sends.
class JobItem {
  const JobItem({
    required this.id,
    this.title,
    this.evidence,
    this.changes = const [],
    this.thumb,
  });

  final String id;
  final String? title;
  final String? evidence;
  final List<JobChange> changes;

  /// A picture of the piece (`thumb`, a URL), when the server sends one.
  final String? thumb;

  static const _meta = {
    'id',
    'piece',
    'piece_id',
    'title',
    'evidence',
    'why',
    'reason',
    'note',
    'before',
    'after',
    'thumb',
    'thumb_url',
    'changes',
    'url',
  };

  static String? _text(Object? v) {
    if (v == null) return null;
    final s = '$v'.trim();
    return s.isEmpty ? null : s;
  }

  static JobChange? _pair(String field, Object? v) {
    if (v is Map) {
      for (final (a, b) in const [
        ('from', 'to'),
        ('before', 'after'),
        ('old', 'new'),
      ]) {
        if (v.containsKey(a) || v.containsKey(b)) {
          return JobChange(field, _text(v[a]), _text(v[b]));
        }
      }
      return null;
    }
    return JobChange(field, null, _text(v));
  }

  /// Reads one item. Shapes understood: `{id, title, angle_was, angle}` (the
  /// label job), `{id, title, angle: {from, to}}`,
  /// `{id, angle: 'X', hook: 'Y'}` (nothing before), `{id, before: {..},
  /// after: {..}}` and the plain `{id, to}`. The line of evidence is
  /// `evidence` (or `why`, `reason`, `note`).
  static JobItem parse(Object? raw) {
    if (raw is! Map) return JobItem(id: '${raw ?? ''}');
    final m = Map<String, dynamic>.from(raw);
    final changes = <JobChange>[];
    final before = m['before'];
    final after = m['after'];
    final generic = m['changes'];
    if (generic is List) {
      // The generic shape: [{field, label, was, now}]. When present it is the
      // whole story; the older per-job shapes are not read.
      for (final c in generic) {
        if (c is! Map) continue;
        changes.add(
          JobChange(
            '${c['field'] ?? ''}',
            _text(c['was']),
            _text(c['now']),
            label: _text(c['label']),
          ),
        );
      }
      return JobItem(
        id: _text(m['id'] ?? m['piece'] ?? m['piece_id']) ?? '',
        title: _text(m['title']),
        evidence: _text(m['evidence'] ?? m['why'] ?? m['reason'] ?? m['note']),
        changes: changes,
        thumb: _text(m['thumb'] ?? m['thumb_url']),
      );
    }
    if (after is Map) {
      for (final e in after.entries) {
        changes.add(
          JobChange(
            '${e.key}',
            before is Map ? _text(before[e.key]) : null,
            _text(e.value),
          ),
        );
      }
    }
    for (final e in m.entries) {
      if (_meta.contains(e.key) || e.key.endsWith('_was')) continue;
      if (m.containsKey('${e.key}_was')) {
        changes.add(JobChange(e.key, _text(m['${e.key}_was']), _text(e.value)));
        continue;
      }
      final c = _pair(e.key, e.value);
      if (c != null) changes.add(c);
    }
    return JobItem(
      id: _text(m['id'] ?? m['piece'] ?? m['piece_id']) ?? '',
      title: _text(m['title']),
      evidence: _text(m['evidence'] ?? m['why'] ?? m['reason'] ?? m['note']),
      changes: changes,
      thumb: _text(m['thumb'] ?? m['thumb_url']),
    );
  }

  static List<JobItem> parseAll(Object? items) =>
      items is List ? [for (final i in items) parse(i)] : const <JobItem>[];
}

/// A row the preview could not take (`counts.error_rows`): it will not be
/// applied.
class JobErrorRow {
  const JobErrorRow(this.id, this.error);
  final String id;
  final String error;

  static List<JobErrorRow> of(JobRun run) {
    final c = run.counts;
    final rows = c is Map ? c['error_rows'] : null;
    if (rows is! List) return const [];
    return [
      for (final r in rows)
        if (r is Map)
          JobErrorRow(
            '${r['piece_id'] ?? r['id'] ?? ''}',
            '${r['error'] ?? ''}',
          ),
    ];
  }

  /// The counts without the error rows, as `name -> number`.
  static Map<String, int> plainCounts(JobRun run) {
    final c = run.counts;
    if (c is! Map) return const {};
    return {
      for (final e in c.entries)
        if (e.value is num) '${e.key}': (e.value as num).toInt(),
    };
  }
}
