import 'package:go_router/go_router.dart';

import '../../core/router/studio_screen.dart';
import '../assets/presentation/asset_form_screens.dart';
import '../assets/presentation/asset_screen.dart';
import '../assets/presentation/library_screen.dart';
import '../assistant/assistant_routes.dart';
import '../notifications/presentation/notification_prefs_screen.dart';
import '../notifications/presentation/notifications_screen.dart';
import '../shell/more_routes.dart';
import '../shell/presentation/more_screen.dart';
import '../shell/presentation/today_screen.dart';
import '../shoots/presentation/on_set_screen.dart';
import '../shoots/presentation/public_prep_screen.dart';
import '../library/library_routes.dart';
import '../make/make_routes.dart';
import '../plan/plan_routes.dart';
import '../review_ws/review_ws_routes.dart';
import 'frame_shell.dart';

/// The route table of the new frame (spec section 2). Every tab mounts the
/// screens that exist today; the real screens replace them in later drops.
/// Old addresses reach these through `studioFrameRedirect`.
List<RouteBase> frameRoutes() => [
  // Above the shell: On set is full screen; the prep page is public.
  GoRoute(
    path: '/shoots/:id/on-set',
    builder: (_, state) => OnSetScreen(
      shootId: state.pathParameters['id']!,
      startShotId: state.uri.queryParameters['shot'],
    ),
  ),
  GoRoute(
    path: '/prep/:token',
    builder: (_, state) =>
        PublicPrepScreen(token: state.pathParameters['token']!),
  ),
  ...assistantRoutes(),
  StatefulShellRoute.indexedStack(
    builder: (_, _, shell) => FrameShellScaffold(navigationShell: shell),
    branches: [
      // 0 Today
      StatefulShellBranch(
        routes: [
          GoRoute(
            path: StudioRoutes.today,
            builder: (_, _) => const StudioTodayScreen(),
          ),
        ],
      ),
      // 1 Review: the workspace (queue, creative, decision).
      StatefulShellBranch(routes: reviewRoutes()),
      // 2 Plan: the week with its lanes, and the post panel.
      StatefulShellBranch(routes: planRoutes()),
      // 3 Make: the making pipeline (Idea to To edit), Shoots, My ideas.
      StatefulShellBranch(routes: makeRoutes()),
      // 4 Library: every finished piece, and "For ads".
      StatefulShellBranch(routes: libraryRoutes()),
      // 5 More: the list, its screens, and the old Library as "Raw".
      StatefulShellBranch(
        routes: [
          GoRoute(
            path: StudioRoutes.more,
            builder: (_, _) => const StudioMoreScreen(),
            routes: [
              ...moreRoutes(),
              GoRoute(
                path: 'notifications',
                builder: (_, _) => const NotificationsScreen(),
                routes: [
                  GoRoute(
                    path: 'settings',
                    builder: (_, _) => const NotificationPrefsScreen(),
                  ),
                ],
              ),
              GoRoute(
                path: 'raw',
                builder: (_, state) => LibraryScreen(
                  notInPiece: state.uri.queryParameters['not_in_piece'] == '1',
                ),
                routes: [
                  GoRoute(
                    path: 'new',
                    builder: (_, _) => const AssetAddScreen(),
                  ),
                  GoRoute(
                    path: ':id',
                    builder: (_, state) =>
                        AssetScreen(assetId: state.pathParameters['id']!),
                    routes: [
                      GoRoute(
                        path: 'edit',
                        builder: (_, state) => AssetEditScreen(
                          assetId: state.pathParameters['id']!,
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ],
          ),
        ],
      ),
    ],
  ),
];
