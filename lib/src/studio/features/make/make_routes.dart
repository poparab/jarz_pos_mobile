import 'package:go_router/go_router.dart';

import '../../shared/layout/tab_workspace.dart';
import '../ideas/presentation/my_ideas_screen.dart';
import '../pieces/presentation/add_version_screen.dart';
import '../shoots/presentation/shoot_edit_screen.dart';
import '../shoots/presentation/shoot_screen.dart';
import '../shoots/presentation/shoots_list_screen.dart';
import 'presentation/make_screen.dart';
import 'presentation/make_toolbar.dart';

/// The routes of the Make tab (spec 2.2, 3.4).
///
/// `/make` and `/make/piece/:id` are siblings, not parent and child, so on a
/// wide window opening a piece swaps the panel without rebuilding the board
/// (see `tabWorkspacePage`).
List<RouteBase> makeRoutes() => [
  GoRoute(
    path: '/make',
    pageBuilder: (context, state) => tabWorkspacePage(
      context,
      state,
      workspaceKey: 'make',
      child: const MakeScreen(),
    ),
  ),
  GoRoute(
    path: '/make/piece/:id',
    pageBuilder: (context, state) => tabWorkspacePage(
      context,
      state,
      workspaceKey: 'make',
      child: MakeScreen(selectedId: state.pathParameters['id']),
    ),
    routes: [
      GoRoute(
        path: 'add-version',
        builder: (_, state) =>
            AddVersionScreen(pieceId: state.pathParameters['id']!),
      ),
    ],
  ),
  GoRoute(
    path: '/make/ideas',
    builder: (_, _) =>
        const MakeSubviewFrame(sub: MakeSub.ideas, child: MyIdeasScreen()),
  ),
  GoRoute(
    path: '/make/shoots',
    builder: (_, _) =>
        const MakeSubviewFrame(sub: MakeSub.shoots, child: ShootsListScreen()),
    routes: [
      // Before ':id', so "new" is not read as a shoot id.
      GoRoute(path: 'new', builder: (_, _) => const ShootEditScreen()),
      GoRoute(
        path: ':id',
        builder: (_, state) =>
            ShootScreen(shootId: state.pathParameters['id']!),
        routes: [
          GoRoute(
            path: 'edit',
            builder: (_, state) =>
                ShootEditScreen(shootId: state.pathParameters['id']!),
          ),
        ],
      ),
    ],
  ),
];
