import 'dart:async';

import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/foundation.dart' show kIsWeb, defaultTargetPlatform, TargetPlatform;
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/api/staff_api.dart';
import '../../core/version/staff_version.dart';

/// A tapped push asks the router to open this path (from `data.route`).
final staffPushRouteProvider = StateProvider<String?>((ref) => null);

/// Only same-app paths are accepted from a push payload.
String? sanitizePushRoute(Object? raw) {
  final r = '${raw ?? ''}'.trim();
  if (r.isEmpty || !r.startsWith('/') || r.startsWith('//') || r.contains('://')) {
    return null;
  }
  return r;
}

/// Starts FCM for the Staff app (Android and iOS; no web push). Registers the
/// token with `app: "staff"` and turns a tap on a push into a route.
class StaffPushService {
  StaffPushService(this._ref);
  final Ref _ref;
  StreamSubscription<String>? _refreshSub;
  StreamSubscription<RemoteMessage>? _openedSub;
  bool _started = false;

  bool get supported =>
      !kIsWeb &&
      (defaultTargetPlatform == TargetPlatform.android ||
          defaultTargetPlatform == TargetPlatform.iOS);

  bool get _isIos => !kIsWeb && defaultTargetPlatform == TargetPlatform.iOS;

  /// Platform marker sent with the token so the server picks the right channel.
  String get platformName => _isIos ? 'ios' : 'android';

  Future<void> start() async {
    if (_started || !supported) return;
    _started = true;
    try {
      if (Firebase.apps.isEmpty) await Firebase.initializeApp();
      final fm = FirebaseMessaging.instance;
      if (_isIos) {
        await fm.requestPermission(alert: true, badge: true, sound: true);
        await fm.setForegroundNotificationPresentationOptions(
          alert: true,
          badge: true,
          sound: true,
        );
        // The FCM token needs the APNs token, which can lag behind launch;
        // onTokenRefresh below delivers it if it is not there yet.
        for (var i = 0; i < 10 && await fm.getAPNSToken() == null; i++) {
          await Future<void>.delayed(const Duration(milliseconds: 500));
        }
      } else {
        await fm.requestPermission();
      }
      final token = await fm.getToken();
      if (token != null && token.isNotEmpty) await _register(token);
      _refreshSub = fm.onTokenRefresh.listen(_register);
      _openedSub = FirebaseMessaging.onMessageOpenedApp.listen(_open);
      final initial = await fm.getInitialMessage();
      if (initial != null) _open(initial);
    } catch (_) {
      // No Firebase config in this build (e.g. a local run): the app works without push.
      _started = false;
    }
  }

  void _open(RemoteMessage m) {
    final route = sanitizePushRoute(m.data['route']);
    if (route != null) _ref.read(staffPushRouteProvider.notifier).state = route;
  }

  Future<void> _register(String token) async {
    try {
      await _ref.read(staffApiProvider).post(
        'jarz_pos.api.notifications.register_mobile_device',
        {
          'token': token,
          'platform': platformName,
          'app': 'staff',
          'app_version': await staffVersionLabel(),
        },
      );
    } catch (_) {}
  }

  void dispose() {
    _refreshSub?.cancel();
    _openedSub?.cancel();
  }
}

final staffPushServiceProvider = Provider<StaffPushService>((ref) {
  final s = StaffPushService(ref);
  ref.onDispose(s.dispose);
  return s;
});
