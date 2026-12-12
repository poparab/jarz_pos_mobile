import 'package:go_router/go_router.dart';

import '../../shared/layout/tab_workspace.dart';
import '../review/presentation/version_screen.dart';
import 'presentation/library_screen.dart';

/// The routes of the Library tab (spec 2.2, 3.5). `/library` and
/// `/library/piece/:id` are siblings, so on a wide window opening a piece
/// swaps the panel without rebuilding the list. The filters ride in the
/// query: `/library?view=ads`, `/library?f=ready&format=reel`.
List<RouteBase> libraryRoutes() => [
  GoRoute(
    path: '/library',
    pageBuilder: (context, state) => tabWorkspacePage(
      context,
      state,
      workspaceKey: 'library',
      child: LibraryScreen(params: state.uri.queryParameters),
    ),
  ),
  GoRoute(
    path: '/library/piece/:id',
    pageBuilder: (context, state) => tabWorkspacePage(
      context,
      state,
      workspaceKey: 'library',
      child: LibraryScreen(
        params: state.uri.queryParameters,
        selectedId: state.pathParameters['id'],
      ),
    ),
  ),
  GoRoute(
    path: '/library/v/:id',
    builder: (_, state) => VersionScreen(
      versionId: state.pathParameters['id']!,
      parentRoute: '/library',
    ),
  ),
];
