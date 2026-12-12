import 'package:go_router/go_router.dart';

import '../../shared/layout/tab_workspace.dart';
import '../calendar/presentation/calendar_screen.dart';
import '../calendar/presentation/drift_screen.dart';

/// The routes of the Plan tab (spec 2.2, 3.3). `/plan` and
/// `/plan/post/:id` are siblings, so on a wide window opening a post swaps the
/// side panel without rebuilding the week; on a phone the post is a full page.
List<RouteBase> planRoutes() => [
  GoRoute(
    path: '/plan',
    pageBuilder: (context, state) => tabWorkspacePage(
      context,
      state,
      workspaceKey: 'plan',
      child: const CalendarScreen(),
    ),
  ),
  GoRoute(path: '/plan/drift', builder: (_, _) => const DriftScreen()),
  GoRoute(
    path: '/plan/post/:id',
    pageBuilder: (context, state) => tabWorkspacePage(
      context,
      state,
      workspaceKey: 'plan',
      child: CalendarScreen(selectedPostId: state.pathParameters['id']),
    ),
  ),
  GoRoute(
    path: '/plan/moment/:id',
    pageBuilder: (context, state) => tabWorkspacePage(
      context,
      state,
      workspaceKey: 'plan',
      child: CalendarScreen(selectedMomentId: state.pathParameters['id']),
    ),
  ),
];
