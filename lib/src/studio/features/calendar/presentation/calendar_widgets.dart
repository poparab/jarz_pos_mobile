import '../../../shared/person_name.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../core/frame/studio_frame.dart';
import '../../../shared/layout/studio_layout.dart';
import '../../../shared/person_text.dart';
import 'package:go_router/go_router.dart';

import '../../../core/theme/studio_theme.dart';
import '../../../core/theme/studio_tokens.dart';
import '../../../data/models/studio_enums.dart';
import '../../../data/models/studio_models.dart';
import '../../../shared/media/studio_media_widgets.dart';
import '../../pieces/pieces_strings.dart';
import '../../pieces/presentation/piece_widgets.dart';
import '../state/cairo_format.dart';
import '../state/cairo_time.dart';
import 'post_state_widgets.dart';

/// A small icon per channel. The channel name is always written next to it.
IconData channelIcon(PostChannel? c) => switch (c) {
  PostChannel.feedReel => Icons.movie_outlined,
  PostChannel.trialReel => Icons.science_outlined,
  PostChannel.trialReelFeed => Icons.fast_forward_outlined,
  PostChannel.feedStatic => Icons.image_outlined,
  PostChannel.feedCarousel => Icons.view_carousel_outlined,
  PostChannel.tikTok => Icons.music_note_outlined,
  PostChannel.story => Icons.auto_stories_outlined,
  _ => Icons.event_outlined,
};

/// One post in a day: channel icon, time, thumbnail, title, status and what it
/// waits on. Tapping opens the post.
class PostTile extends ConsumerWidget {
  const PostTile({
    super.key,
    required this.post,
    this.showDate = false,
    this.stacked = false,
    this.dense = false,
  });

  final PostSummary post;
  final bool showDate;

  /// The picture on top, full width of the tile, the words under it (a day
  /// column of the wide week grid).
  final bool stacked;

  /// Tighter card for the phone week list: less padding, one-line title, the
  /// status and platforms (and what it waits on) on a single line.
  final bool dense;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final frame = ref.watch(studioFrameOnProvider);
    final s = PiecesStrings.of(context);
    final textTheme = Theme.of(context).textTheme;
    final when = CairoTime.parse(post.slotTime);
    final ar = isArabic(context);
    final stop = post.level == NoteLevel.stop;
    final waits = post.waitsOn != null && post.waitsOn!.isNotEmpty
        ? s.waitingOn(personName(post.waitsOn))
        : null;
    final edge = post.postState == null
        ? null
        : postStateBorder(post.postState!);
    return Card(
      margin: EdgeInsets.only(
        bottom: dense ? StudioSpacing.xs : StudioSpacing.sm,
      ),
      shape: edge == null
          ? null
          : RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(StudioRadii.md),
              side: edge,
            ),
      child: InkWell(
        key: ValueKey('post-tile-${post.id}'),
        borderRadius: BorderRadius.circular(StudioRadii.md),
        onTap: () {
          if (!frame) {
            context.push('/calendar/post/${post.id}');
          } else if (context.isWideScreen) {
            // The post opens as the panel beside the week.
            context.go('/plan/post/${post.id}');
          } else {
            context.push('/plan/post/${post.id}');
          }
        },
        child: Padding(
          padding: EdgeInsets.all(dense ? StudioSpacing.sm : StudioSpacing.md),
          child: _layout(
            stacked: stacked,
            thumb: StudioThumb(
              media: post.thumb,
              width: stacked ? null : 44,
              height: stacked ? 128 : 56,
              radius: BorderRadius.circular(StudioRadii.sm),
            ),
            text: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Icon(
                      channelIcon(post.channel),
                      size: 16,
                      color: StudioColors.plumMuted,
                    ),
                    const SizedBox(width: StudioSpacing.xs),
                    Flexible(
                      child: Text(
                        [
                          if (post.channel != null) s.channel(post.channel!),
                          if (when != null) CairoTime.time(when),
                        ].where((x) => x.isNotEmpty).join(' · '),
                        style: StudioTextStyles.caption,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: StudioSpacing.xxs),
                PersonText(
                  post.title,
                  maxLines: dense ? 1 : 2,
                  overflow: TextOverflow.ellipsis,
                  style: textTheme.titleSmall,
                ),
                SizedBox(height: dense ? StudioSpacing.xxs : StudioSpacing.xs),
                Wrap(
                  spacing: StudioSpacing.sm,
                  runSpacing: StudioSpacing.xs,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    if (post.postState != null)
                      PostStateChip(
                        state: post.postState!,
                        stage: post.postStage,
                        dense: dense,
                      ),
                    PostWhereLabel(where: post.where),
                    if (showDate && when != null)
                      Text(
                        CairoFormat.dayMonth(when, ar),
                        style: StudioTextStyles.caption,
                      ),
                    if (dense && waits != null)
                      ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 150),
                        child: Text(
                          waits,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: textTheme.bodySmall?.copyWith(
                            color: stop
                                ? StudioColors.danger
                                : StudioColors.warning,
                          ),
                        ),
                      ),
                  ],
                ),
                if (!dense && (post.postReason ?? '').isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.only(top: StudioSpacing.xs),
                    child: Text(
                      post.postReason!,
                      key: ValueKey('post-reason-${post.id}'),
                      style: textTheme.bodySmall,
                    ),
                  ),
                if (post.postState == PostState.needsApproval ||
                    post.postState == PostState.missed)
                  Padding(
                    padding: const EdgeInsets.only(top: StudioSpacing.xs),
                    child: PostStateActions(
                      postId: post.id,
                      state: post.postState!,
                      versionId: post.versionId,
                    ),
                  ),
                if (!dense && post.waitsOn != null && post.waitsOn!.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.only(top: StudioSpacing.xs),
                    child: Text(
                      s.waitingOn(personName(post.waitsOn)),
                      style: textTheme.bodySmall?.copyWith(
                        color: stop
                            ? StudioColors.danger
                            : StudioColors.warning,
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  static Widget _layout({
    required bool stacked,
    required Widget thumb,
    required Widget text,
  }) {
    if (stacked) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          thumb,
          const SizedBox(height: StudioSpacing.sm),
          text,
        ],
      );
    }
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        thumb,
        const SizedBox(width: StudioSpacing.md),
        Expanded(child: text),
      ],
    );
  }
}
