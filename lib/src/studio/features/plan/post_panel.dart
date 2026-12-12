import 'package:flutter/widgets.dart';

import '../calendar/presentation/post_screen.dart';
import 'post_panel_parts.dart';

export 'post_panel_parts.dart' show PostPanelHost;

/// The post as the side panel of Plan (spec 3.3): the same widget beside the
/// week on a wide window and a full page on a phone. It only needs the post id
/// and a [PostPanelHost].
class PostPanel extends StatelessWidget {
  const PostPanel({super.key, required this.postId, required this.host});

  final String postId;
  final PostPanelHost host;

  @override
  Widget build(BuildContext context) => PostScreen(
    key: ValueKey('post-panel-screen-$postId'),
    postId: postId,
    panel: host,
  );
}
