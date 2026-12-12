import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../features/assistant/assistant_routes.dart';
import '../../features/frame/frame_routes.dart';
import '../../features/calendar/calendar_routes.dart';
import '../../features/inbox/inbox_routes.dart';
import '../../features/pieces/pieces_routes.dart';
import '../../features/review/review_routes.dart';
import '../../features/assets/assets_routes.dart';
import '../../features/session/presentation/boot_screen.dart';
import '../../features/shoots/shoots_routes.dart';
import '../../features/shell/more_routes.dart';
import '../../features/session/presentation/login_screen.dart';
import '../../features/session/presentation/no_access_screen.dart';
import '../../features/session/state/studio_session_notifier.dart';
import '../../features/shell/presentation/inbox_screen.dart';
import '../../features/shell/presentation/more_screen.dart';
import '../../features/shell/presentation/shell_scaffold.dart';
import '../../features/shell/presentation/today_screen.dart';
import '../../shared/not_found_screen.dart';
import '../../shared/studio_toast.dart';
import '../frame/studio_frame.dart';
import '../l10n/studio_locale.dart';
import '../push/studio_push_router.dart';
import 'studio_role_guard.dart';
import 'studio_screen.dart';

const _authRoutes = {
  StudioRoutes.boot,
  StudioRoutes.login,
  StudioRoutes.noAccess,
  '/',
};

/// The Studio router. Hash URLs on web are go_router's default; every
/// destination is deep-linkable. Signed-out users are sent to /login and
/// returned to the page they asked for.
final studioRouterProvider = Provider<GoRouter>((ref) {
  // The new frame is a different route table. The flag flips at most once per
  // sign-in (when `me` arrives), so the router is rebuilt then and opens where
  // the old one was.
  final frameOn = ref.watch(studioFrameOnProvider);
  final memory = ref.read(_routerMemoryProvider);
  final refresh = ValueNotifier<int>(0);
  ref.listen(studioSessionProvider, (_, _) => refresh.value++);
  ref.onDispose(refresh.dispose);

  String withFrom(String target, GoRouterState state) {
    final loc = state.matchedLocation;
    final from =
        state.uri.queryParameters['from'] ??
        (_authRoutes.contains(loc) ? null : state.uri.toString());
    return from == null
        ? target
        : Uri(path: target, queryParameters: {'from': from}).toString();
  }

  /// Contract names and, in the new frame, old paths mapped to where they
  /// live now. One step: go_router does not run a redirect again on an address
  /// no route matches, so a chain would end on the not-found page.
  String mapLocation(String here) {
    // In the new frame `/library` is the Library tab, so the contract name is
    // not rewritten to the raw-material screen.
    final isFrameLibrary =
        frameOn && RegExp(r'^/library(?=$|[/?#])').hasMatch(here);
    var out = isFrameLibrary ? here : studioAppRoute(here);
    if (frameOn) out = studioFrameRedirect(out) ?? out;
    return out;
  }

  String? redirect(BuildContext context, GoRouterState state) {
    final session = ref.read(studioSessionProvider);
    final loc = state.matchedLocation;
    // The contract's route names (/paid, /shoots/<id>...) open the screens
    // under /more.
    final here = state.uri.toString();
    memory.last = here;
    final mapped = mapLocation(here);
    if (mapped != here) return mapped;
    if (loc.startsWith('/prep/')) return null; // public read-only page

    if (session.isLoading || session.hasError) {
      return loc == StudioRoutes.boot
          ? null
          : withFrom(StudioRoutes.boot, state);
    }
    final me = session.valueOrNull;
    if (me == null) {
      return loc == StudioRoutes.login
          ? null
          : withFrom(StudioRoutes.login, state);
    }
    if (!me.hasStudioAccess) {
      return loc == StudioRoutes.noAccess ? null : StudioRoutes.noAccess;
    }
    if (_authRoutes.contains(loc)) {
      final from = state.uri.queryParameters['from'];
      return from == null ? StudioRoutes.today : mapLocation(from);
    }
    // A screen the role's menu does not offer is not opened by typing its
    // address: back to Today, with a short word on why.
    if (studioRoleBlocks(me, here, frame: frameOn)) {
      final ar = ref.read(studioLocaleProvider).languageCode == 'ar';
      Future<void>.microtask(
        () => showStudioToast(
          ar
              ? 'الصفحة دي مش من صلاحياتك.'
              : 'That page is not part of your role.',
        ),
      );
      return StudioRoutes.today;
    }
    return null;
  }

  // A screen opened from a list puts its own address in the browser, so a
  // reload (or a copied link) lands on the same screen, not on its tab.
  GoRouter.optionURLReflectsImperativeAPIs = true;
  return GoRouter(
    initialLocation: memory.last ?? StudioRoutes.today,
    refreshListenable: refresh,
    redirect: redirect,
    errorBuilder: (_, _) => const StudioNotFoundScreen(),
    routes: [
      GoRoute(path: '/', redirect: (_, _) => StudioRoutes.today),
      GoRoute(
        path: StudioRoutes.boot,
        builder: (_, _) => const StudioBootScreen(),
      ),
      GoRoute(
        path: StudioRoutes.login,
        builder: (_, _) => const StudioLoginScreen(),
      ),
      GoRoute(
        path: StudioRoutes.noAccess,
        builder: (_, _) => const StudioNoAccessScreen(),
      ),
      if (frameOn) ...frameRoutes() else ...oldFrameRoutes(),
    ],
  );
});

/// The five-tab frame as it was before the restructure (switch off).
List<RouteBase> oldFrameRoutes() => [
  // Above the shell, so the bottom bar does not cover the action bar.
  // `/inbox/approve/:id` comes before any `/inbox/:tab` route.
  ...reviewRoutes(),
  // Top-level, above the shell (On set is full screen); the contract's
  // paths. `/prep/:token` is public: the redirect lets it through.
  ...shootsRoutes(),
  ...assetsRoutes(),
  ...assistantRoutes(),
  StatefulShellRoute.indexedStack(
    builder: (_, _, shell) => StudioShellScaffold(navigationShell: shell),
    branches: [
      StatefulShellBranch(
        routes: [
          GoRoute(
            path: StudioRoutes.today,
            builder: (_, _) => const StudioTodayScreen(),
          ),
        ],
      ),
      StatefulShellBranch(
        routes: [
          GoRoute(
            path: '/inbox',
            redirect: (_, state) =>
                state.fullPath == '/inbox' ? StudioRoutes.inboxApprove : null,
            routes: [
              for (final (i, name) in ['approve', 'decisions', 'ideas'].indexed)
                GoRoute(
                  path: name,
                  builder: (_, _) => StudioInboxScreen(initialIndex: i),
                ),
              ...inboxRoutes(),
            ],
          ),
        ],
      ),
      StatefulShellBranch(routes: calendarRoutes()),
      StatefulShellBranch(routes: piecesRoutes()),
      // More owns the list and every screen reachable from it, so the
      // More tab stays selected while you are inside one.
      StatefulShellBranch(
        routes: [
          GoRoute(
            path: StudioRoutes.more,
            builder: (_, _) => const StudioMoreScreen(),
            routes: [...moreRoutes()],
          ),
        ],
      ),
    ],
  ),
];

/// Where the router was last, so a rebuild (the frame switch arriving with
/// `me`) opens the same page.
class _RouterMemory {
  String? last;
}

final _routerMemoryProvider = Provider<_RouterMemory>((_) => _RouterMemory());
