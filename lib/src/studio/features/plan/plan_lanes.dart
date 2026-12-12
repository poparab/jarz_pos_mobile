import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/roles/studio_role.dart';
import '../../core/theme/studio_tokens.dart';
import '../../data/models/studio_enums.dart';
import '../../data/models/studio_models.dart';
import '../../shared/studio_chips.dart';
import '../calendar/state/cairo_time.dart';
import '../session/state/studio_session_notifier.dart';
import 'plan_strings.dart';

/// The two lanes of Plan: Organic (feed, trial, TikTok, stories) and Paid
/// (rounds, budget steps, ads due).
enum PlanLane { organic, paid, both }

final planLaneProvider = StateProvider<PlanLane>((ref) => PlanLane.both);

/// Only the founder and the marketing lead see the Paid lane (decision 5, 11
/// Dec 2026). The server leaves rounds and budget steps out for everyone else.
final planCanSeePaidProvider = Provider<bool>((ref) {
  final role = ref.watch(studioSessionProvider).valueOrNull?.primaryRole;
  return role == StudioRole.founder || role == StudioRole.lead;
});

/// The lane in force: Both for a role that sees both, Organic for the rest.
final planEffectiveLaneProvider = Provider<PlanLane>(
  (ref) => ref.watch(planCanSeePaidProvider)
      ? ref.watch(planLaneProvider)
      : PlanLane.organic,
);

/// What one Paid lane entry is.
enum PaidItemKind { launch, day4, day7, budgetStep, due }

class PaidLaneItem {
  const PaidLaneItem({
    required this.kind,
    required this.title,
    required this.route,
    required this.id,
  });

  final PaidItemKind kind;
  final String title;
  final String route;
  final String id;
}

/// The Paid lane of a window, by day (`yyyy-mm-dd`): each test round's launch,
/// day-4 look and day-7 read, the budget steps, and the ads due (a retire or a
/// step gate; the round dates and budget steps of `paid.overview` are already
/// there). Pure, so a test can read it.
Map<String, List<PaidLaneItem>> paidLaneItems(
  CalendarRange range,
  PlanStrings t, {
  PaidOverview? overview,
}) {
  final out = <String, List<PaidLaneItem>>{};
  void add(String? day, PaidLaneItem item) {
    final d = CairoTime.parse(day);
    if (d == null) return;
    out.putIfAbsent(CairoTime.date(d), () => []).add(item);
  }

  for (final r in range.rounds) {
    final route = '/more/paid/rounds/${r.code}';
    add(
      r.launchDate,
      PaidLaneItem(
        kind: PaidItemKind.launch,
        title: t.roundLaunch(r.code),
        route: route,
        id: '${r.code}-launch',
      ),
    );
    add(
      r.d4Date,
      PaidLaneItem(
        kind: PaidItemKind.day4,
        title: t.roundDay4(r.code),
        route: route,
        id: '${r.code}-d4',
      ),
    );
    add(
      r.d7Date,
      PaidLaneItem(
        kind: PaidItemKind.day7,
        title: t.roundDay7(r.code),
        route: route,
        id: '${r.code}-d7',
      ),
    );
  }
  for (final m in range.moments) {
    if (m.kind != MomentKind.budgetStep) continue;
    add(
      m.effectiveDate ?? m.date,
      PaidLaneItem(
        kind: PaidItemKind.budgetStep,
        title: m.title,
        route: '/more/paid',
        id: m.id,
      ),
    );
  }
  for (final d in overview?.due ?? const <PaidDue>[]) {
    if (d.kind == PaidDueKind.roundLaunch ||
        d.kind == PaidDueKind.readD4 ||
        d.kind == PaidDueKind.readD7 ||
        d.kind == PaidDueKind.budgetStep) {
      continue;
    }
    add(
      d.dueDate,
      PaidLaneItem(
        kind: PaidItemKind.due,
        title: d.title,
        route: d.route,
        id: 'due-${d.kind.wire}-${d.adId ?? d.roundCode ?? d.title}',
      ),
    );
  }
  return out;
}

/// Organic | Paid | Both. Nothing is drawn for a role that does not see Paid.
class PlanLaneChips extends ConsumerWidget {
  const PlanLaneChips({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (!ref.watch(planCanSeePaidProvider)) return const SizedBox.shrink();
    final t = PlanStrings.of(context);
    final lane = ref.watch(planLaneProvider);
    Widget chip(PlanLane l, String label) => Padding(
      padding: const EdgeInsetsDirectional.only(end: StudioSpacing.sm),
      child: StudioChoiceChip(
        key: ValueKey('plan-lane-${l.name}'),
        label: Text(label),
        selected: lane == l,
        onSelected: (_) => ref.read(planLaneProvider.notifier).state = l,
      ),
    );
    return Padding(
      padding: const EdgeInsets.symmetric(
        horizontal: StudioSpacing.gutter,
        vertical: StudioSpacing.xs,
      ),
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: Row(
          key: const ValueKey('plan-lane-chips'),
          children: [
            Padding(
              padding: const EdgeInsetsDirectional.only(end: StudioSpacing.sm),
              child: Text(
                t.laneLabel,
                style: Theme.of(context).textTheme.labelMedium,
              ),
            ),
            chip(PlanLane.organic, t.laneOrganic),
            chip(PlanLane.paid, t.lanePaid),
            chip(PlanLane.both, t.laneBoth),
          ],
        ),
      ),
    );
  }
}

/// A day's Paid entries: round launches, day-4 and day-7 reads, budget steps,
/// ads due. Each opens the round or Paid screen it is about (read only here).
class PaidLaneBlock extends StatelessWidget {
  const PaidLaneBlock({super.key, required this.day, required this.items});

  final String day;
  final List<PaidLaneItem> items;

  @override
  Widget build(BuildContext context) {
    if (items.isEmpty) return const SizedBox.shrink();
    final t = PlanStrings.of(context);
    return Padding(
      key: ValueKey('paid-lane-$day'),
      padding: const EdgeInsets.only(bottom: StudioSpacing.xs),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(t.lanePaid, style: Theme.of(context).textTheme.labelSmall),
          Wrap(
            spacing: StudioSpacing.xs,
            runSpacing: StudioSpacing.xs,
            children: [
              for (final i in items)
                StudioActionChip(
                  key: ValueKey('paid-item-${i.id}'),
                  avatar: const Icon(Icons.campaign_outlined, size: 16),
                  label: Text(i.title),
                  visualDensity: VisualDensity.compact,
                  onPressed: () => context.push(i.route),
                ),
            ],
          ),
        ],
      ),
    );
  }
}
