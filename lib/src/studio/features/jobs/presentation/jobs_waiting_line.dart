import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/theme/studio_tokens.dart';
import '../jobs_data.dart';
import '../jobs_strings.dart';
import 'jobs_screen.dart';

/// Today's "1 job waiting for your OK", linking to More > Jobs. Founder only;
/// hidden when nothing waits or the read failed.
class JobsWaitingLine extends ConsumerWidget {
  const JobsWaitingLine({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final n = ref.watch(jobsWaitingCountProvider);
    if (n == 0) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.fromLTRB(
        StudioSpacing.gutter,
        0,
        StudioSpacing.gutter,
        StudioSpacing.sm,
      ),
      child: Card(
        margin: EdgeInsets.zero,
        child: ListTile(
          key: const ValueKey('today-jobs-waiting'),
          leading: const Icon(Icons.hourglass_empty),
          title: Text(JobsStrings.of(context).todayLine(n)),
          trailing: Icon(
            Directionality.of(context) == TextDirection.rtl
                ? Icons.chevron_left
                : Icons.chevron_right,
          ),
          onTap: () => context.go(jobsRoute),
        ),
      ),
    );
  }
}
