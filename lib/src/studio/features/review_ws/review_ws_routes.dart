import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../data/models/studio_enums.dart';
import 'review_ws_screen.dart';

ReviewQueueKey? _queueOf(String? s) {
  for (final q in ReviewQueueKey.values) {
    if (q != ReviewQueueKey.unknown && q.wire == s) return q;
  }
  return null;
}

Widget _workspace(
  GoRouterState state, {
  String? id,
  ReviewKind kind = ReviewKind.version,
  bool page = false,
}) {
  final q = state.uri.queryParameters;
  var queue = _queueOf(q['queue']);
  queue ??= switch (kind) {
    ReviewKind.decision => ReviewQueueKey.decisions,
    ReviewKind.idea => ReviewQueueKey.ideas,
    _ => null,
  };
  return ReviewWorkspace(
    queue: queue,
    itemId: id ?? q['item'],
    kind: kind,
    sort: q['sort'],
    parked: q['parked'] == '1',
    ratedByMe: q['mine'] == '1',
    page: page,
  );
}

/// The routes of the Review tab (spec 2.2): the workspace at `/review` and a
/// route per item kind. They are siblings, not parent and child, and share one
/// page key on a wide window so moving to the next item updates the same page
/// (the queue keeps its scroll); on a phone each is its own page.
List<RouteBase> reviewRoutes() {
  Page<void> page(BuildContext context, GoRouterState state, Widget child) =>
      MediaQuery.sizeOf(context).width >= 1024
      ? NoTransitionPage<void>(key: const ValueKey('review-ws'), child: child)
      : MaterialPage<void>(key: state.pageKey, child: child);

  GoRoute item(String seg, ReviewKind kind) => GoRoute(
    path: '/review/$seg/:id',
    pageBuilder: (c, s) => page(
      c,
      s,
      _workspace(s, id: s.pathParameters['id'], kind: kind, page: true),
    ),
  );

  return [
    GoRoute(path: '/review', pageBuilder: (c, s) => page(c, s, _workspace(s))),
    item('v', ReviewKind.version),
    item('d', ReviewKind.decision),
    item('i', ReviewKind.idea),
    item('a', ReviewKind.asset),
  ];
}
