import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/theme/studio_tokens.dart';
import '../../../data/models/studio_models.dart';
import '../../paid_cycle/paid_cycle_data.dart' show canDecideAdsProvider;
import '../../paid_cycle/paid_cycle_strings.dart';
import '../../today/data/today_repository.dart';
import '../library_query.dart';
import '../library_strings.dart';

/// Today's Library line: posted, scheduled, ready, in ads, not used, each a
/// link into the Library with that chip on (`/library?f=<flag>`). Draws
/// nothing while Today loads or when the server sends no `library_snapshot`.
class LibrarySnapshotCard extends ConsumerWidget {
  const LibrarySnapshotCard({super.key});

  static const flags = [
    LibraryFlag.posted,
    LibraryFlag.scheduled,
    LibraryFlag.ready,
    LibraryFlag.inAds,
    LibraryFlag.notUsed,
  ];

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final snap = ref.watch(todayProvider).valueOrNull?.librarySnapshot;
    if (snap == null) return const SizedBox.shrink();
    return LibrarySnapshotRow(counts: snap);
  }
}

class LibrarySnapshotRow extends ConsumerWidget {
  const LibrarySnapshotRow({super.key, required this.counts});

  final LibraryCounts counts;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = LibraryStrings.of(context);
    final pc = PaidCycleStrings.of(context);
    final canWin = ref.watch(canDecideAdsProvider);
    return Padding(
      padding: const EdgeInsets.symmetric(
        horizontal: StudioSpacing.gutter,
        vertical: StudioSpacing.xs,
      ),
      child: Card(
        key: const ValueKey('library-snapshot'),
        margin: EdgeInsets.zero,
        child: Padding(
          padding: const EdgeInsets.all(StudioSpacing.sm),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              InkWell(
                key: const ValueKey('library-snapshot-title'),
                onTap: () => context.go('/library'),
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: StudioSpacing.xs,
                    vertical: StudioSpacing.xxs,
                  ),
                  child: Text(
                    t.title,
                    style: Theme.of(context).textTheme.titleSmall,
                  ),
                ),
              ),
              Wrap(
                spacing: StudioSpacing.xs,
                runSpacing: StudioSpacing.xs,
                children: [
                  for (final f in LibrarySnapshotCard.flags)
                    ActionChip(
                      key: ValueKey('library-snapshot-${f.name}'),
                      label: Text('${t.flag(f)} ${f.count(counts)}'),
                      onPressed: () => context.go('/library?f=${f.wire}'),
                    ),
                  if (canWin)
                    ActionChip(
                      key: const ValueKey('library-snapshot-winning'),
                      label: Text(pc.viewWinning),
                      onPressed: () => context.go('/library?view=winning'),
                    ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}
