import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/theme/studio_tokens.dart';
import '../paid_cycle_data.dart';
import '../paid_cycle_strings.dart';

/// "31 of 38 ads linked to a creative", with the names of the ads that miss
/// the piece id (More > Paid, founder and lead). Draws nothing while it loads,
/// when the server has no link-health read, or for a role that may not read it.
class LinkHealthLine extends ConsumerWidget {
  const LinkHealthLine({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (!ref.watch(canDecideAdsProvider)) return const SizedBox.shrink();
    final h = ref.watch(linkHealthProvider).valueOrNull;
    if (h == null) return const SizedBox.shrink();
    final t = PaidCycleStrings.of(context);
    final theme = Theme.of(context);
    final missing = h.unlinked;
    return Padding(
      padding: const EdgeInsets.symmetric(
        horizontal: StudioSpacing.gutter,
        vertical: StudioSpacing.xs,
      ),
      child: Card(
        key: const ValueKey('link-health'),
        margin: EdgeInsets.zero,
        child: Padding(
          padding: const EdgeInsets.all(StudioSpacing.md),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                t.linkHealth(h.adsLinked, h.adsTotal),
                key: const ValueKey('link-health-line'),
                style: theme.textTheme.titleSmall?.copyWith(
                  color: missing.isEmpty
                      ? StudioColors.success
                      : StudioColors.warning,
                ),
              ),
              if (missing.isNotEmpty) ...[
                const SizedBox(height: StudioSpacing.xs),
                Text(t.unlinkedTitle, style: theme.textTheme.labelMedium),
                for (final n in missing)
                  Text(
                    n,
                    key: ValueKey('link-health-ad-$n'),
                    style: theme.textTheme.bodySmall,
                  ),
                const SizedBox(height: StudioSpacing.xs),
                Text(
                  t.unlinkedHint,
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: StudioColors.plumMuted,
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
