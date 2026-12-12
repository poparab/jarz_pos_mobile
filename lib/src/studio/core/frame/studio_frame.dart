import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../features/session/state/studio_session_notifier.dart';

/// The `me.features` entry that turns the restructured frame on.
const studioRestructureFeature = 'studio_restructure';

/// `--dart-define=STUDIO_RC=1` turns the new frame on for a build (staging
/// tests before the server flag exists).
const _rcDefine = String.fromEnvironment('STUDIO_RC');

/// Tests (and a debug screen) force the frame on or off; null follows the
/// real switches.
final studioFrameOverrideProvider = Provider<bool?>((ref) => null);

bool _webRcFlag() {
  if (!kIsWeb) return false;
  final base = Uri.base;
  if (base.queryParameters['rc'] == '1') return true;
  // `#/today?rc=1`: the query sits inside the hash route.
  final frag = base.fragment;
  final q = frag.indexOf('?');
  if (q < 0) return false;
  return Uri.splitQueryString(frag.substring(q + 1))['rc'] == '1';
}

/// True when the new frame (Today, Review, Plan, Make, Library, More) is the
/// app. Off by default: the old five tabs stay exactly as they are.
///
/// On when the server lists `studio_restructure` in `me.features`, or for a
/// test build: `?rc=1` on web, or `--dart-define=STUDIO_RC=1`.
final studioFrameOnProvider = Provider<bool>((ref) {
  final forced = ref.watch(studioFrameOverrideProvider);
  if (forced != null) return forced;
  if (_rcDefine == '1' || _webRcFlag()) return true;
  return ref.watch(
    studioSessionProvider.select(
      (s) =>
          s.valueOrNull?.features?.contains(studioRestructureFeature) ?? false,
    ),
  );
});

/// Old path to new path (spec §2.2), for the frame. Null when [location]
/// needs no change. Query parameters are carried over unless the table gives
/// its own. Old links stay alive: every old path is a redirect for 90 days.
String? studioFrameRedirect(String location) {
  final uri = Uri.parse(location);
  final path = uri.path;
  final q = uri.hasQuery ? '?${uri.query}' : '';
  String? to(String target, {bool keepQuery = true}) =>
      keepQuery && q.isNotEmpty
      ? (target.contains('?') ? '$target&${uri.query}' : '$target$q')
      : target;

  switch (path) {
    case '/inbox':
      return to('/review');
    case '/inbox/approve':
      return to('/review?queue=approve');
    case '/inbox/decisions':
      return to('/review?queue=decisions');
    case '/inbox/ideas':
      return to('/review?queue=ideas');
    case '/inbox/rate':
      return to('/review?queue=rate');
    case '/inbox/my-ideas':
      return to('/make/ideas');
    case '/inbox/notifications':
      return to('/more/notifications');
    case '/inbox/notifications/settings':
      return to('/more/notifications/settings');
    case '/calendar':
      return to('/plan');
    case '/calendar/drift':
      return to('/plan/drift');
    case '/pieces':
      return to('/make');
    case '/pieces/ready':
      return to('/library?f=ready');
    case '/shoots':
      return to('/make/shoots');
    case '/shoots/new':
      return to('/make/shoots/new');
    case '/assets':
      return to('/more/raw');
    case '/assets/new':
      return to('/more/raw/new');
  }

  RegExpMatch? m;
  m = RegExp(r'^/inbox/approve/([^/]+)$').firstMatch(path);
  if (m != null) return to('/review/v/${m.group(1)}');
  m = RegExp(r'^/inbox/decisions/([^/]+)$').firstMatch(path);
  if (m != null) return to('/review/d/${m.group(1)}');
  // One version page. In review and later opens in Review; finished history
  // also opens at /library/v/:id (same panel, two entry points).
  m = RegExp(r'^/versions/([^/]+)$').firstMatch(path);
  if (m != null) return to('/review/v/${m.group(1)}');
  m = RegExp(r'^/calendar/post/([^/]+)$').firstMatch(path);
  if (m != null) return to('/plan/post/${m.group(1)}');
  m = RegExp(r'^/pieces/([^/]+)/add-version$').firstMatch(path);
  if (m != null) return to('/make/piece/${m.group(1)}/add-version');
  m = RegExp(r'^/pieces/([^/]+)$').firstMatch(path);
  if (m != null) return to('/library/piece/${m.group(1)}');
  m = RegExp(r'^/shoots/([^/]+)(/edit)?$').firstMatch(path);
  if (m != null && m.group(1) != 'new') {
    return to('/make/shoots/${m.group(1)}${m.group(2) ?? ''}');
  }
  m = RegExp(r'^/assets/([^/]+)(/edit)?$').firstMatch(path);
  if (m != null && m.group(1) != 'new') {
    return to('/more/raw/${m.group(1)}${m.group(2) ?? ''}');
  }
  // The old raw-material Library at the address Today's line carries. A bare
  // `/library` is the new Library tab; only the not_in_piece link is raw.
  if (path == '/library' && uri.queryParameters['not_in_piece'] == '1') {
    return '/more/raw$q';
  }
  return null;
}
