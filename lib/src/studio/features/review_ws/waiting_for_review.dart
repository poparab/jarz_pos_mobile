import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/roles/studio_role.dart';
import '../../core/theme/studio_tokens.dart';
import '../session/state/studio_session_notifier.dart';
import 'review_ws_strings.dart';

/// What replaces an Approve button when the new frame is on (spec 3.2: Approve
/// lives only in Review): "Waiting for: founder" and an "Open in Review"
/// button that lands on that exact item. [versionId] null opens the queue.
class WaitingForReview extends ConsumerWidget {
  const WaitingForReview({super.key, this.versionId, this.compact = false});

  final String? versionId;
  final bool compact;

  /// `/review?queue=approve&item=<id>` on a wide window, `/review/v/<id>` as a
  /// full page on a phone.
  static String location(BuildContext context, String? versionId) {
    if (versionId == null) return '/review?queue=approve';
    return MediaQuery.sizeOf(context).width >= 1024
        ? '/review?queue=approve&item=$versionId'
        : '/review/v/$versionId?queue=approve';
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = ReviewWsStrings.of(context);
    final founder =
        ref.watch(studioSessionProvider).valueOrNull?.primaryRole ==
        StudioRole.founder;
    return Wrap(
      key: ValueKey('waiting-for-${versionId ?? 'queue'}'),
      spacing: StudioSpacing.sm,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        Text(
          t.waitingFor(founder: founder),
          key: const ValueKey('waiting-for-text'),
          style: Theme.of(context).textTheme.bodySmall?.copyWith(
            color: StudioColors.warning,
            fontWeight: FontWeight.w600,
          ),
        ),
        OutlinedButton(
          key: const ValueKey('open-in-review'),
          style: OutlinedButton.styleFrom(
            visualDensity: VisualDensity.compact,
            minimumSize: const Size(0, 34),
          ),
          onPressed: () => context.go(location(context, versionId)),
          child: Text(t.openInReview),
        ),
      ],
    );
  }
}
