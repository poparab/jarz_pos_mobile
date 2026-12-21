import 'dart:async';

import 'package:firebase_core/firebase_core.dart' show Firebase;
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/foundation.dart'
    show TargetPlatform, defaultTargetPlatform, kIsWeb, visibleForTesting;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/constants/app_routes.dart';
import '../../../core/env/app_build_identity.dart';
import '../../../core/router.dart';
import '../../../core/firebase/firebase_runtime_config.dart';
import '../../../core/utils/logger.dart';
import '../../../core/network/session_expired_signal.dart';
import '../../../core/network/user_service.dart';
import '../../../core/websocket/websocket_service.dart';
import '../../expenses/state/expenses_notifier.dart';
import '../../labels/state/labels_notifier.dart';
import '../state/pos_notifier.dart';
import 'data/order_alert_service.dart';
import 'domain/invoice_alert.dart';
import 'order_alert_native_channel.dart';
import 'web_notification_click_service.dart';
import 'web_notification_permission_policy.dart';
import 'state/order_alert_controller.dart';
import 'web_notification_service.dart';
import 'vapid_subscription_service.dart';
import 'web_push_registration_result.dart';
import 'web_push_registration_service.dart';
import '../../../core/constants/timing_config.dart';
import '../../approvals/state/pending_approvals_provider.dart';
import '../../tasks/state/tasks_providers.dart';
import '../../checklists/state/checklist_providers.dart';
import '../../credit/data/models/settlement_models.dart' show SettlementParty;
import '../../credit/state/credit_providers.dart';
import '../../followups/state/followups_providers.dart';
import '../../courier_alerts/state/courier_alerts_providers.dart';
import '../../chat_inbox/state/chat_providers.dart';
import '../../weekly_count/presentation/weekly_count_providers.dart';
import '../../stock_transfer/state/stock_handover_providers.dart';
import '../../notifications/state/notification_providers.dart'
    show pushReadReporterProvider, refreshNotificationBadgeAfterPush;
import 'push_tap_route.dart';

/// Ceiling for the alert poll's backoff.
///
/// Two minutes, not "give up": a device that has been offline for an hour must
/// still pick alerts back up on its own, just not by asking 360 times an hour.
const kOrderAlertPollBackoffCeiling = Duration(seconds: 120);

/// How long to wait before the next alert poll, given how many polls in a row
/// have already failed.
///
/// Doubles from [PollingIntervals.orderAlert] and stops at
/// [kOrderAlertPollBackoffCeiling]: 10s - 20s - 40s - 80s - 120s. Zero
/// failures always means the normal interval, so one success snaps straight
/// back to 10s rather than trickling down.
@visibleForTesting
Duration nextOrderAlertPollDelay(int consecutiveFailures) {
  var delay = PollingIntervals.orderAlert;
  for (var i = 0; i < consecutiveFailures; i++) {
    if (delay >= kOrderAlertPollBackoffCeiling) {
      break;
    }
    delay *= 2;
  }
  return delay > kOrderAlertPollBackoffCeiling
      ? kOrderAlertPollBackoffCeiling
      : delay;
}

/// The poll loop's whole decision in one pure place: how long to wait before
/// the next alert poll, or `null` to stop the loop entirely.
///
/// `null` for a dead session is deliberate and is not a backoff. A session the
/// server has thrown away cannot recover by being asked again, so every retry
/// is a guaranteed 403 - which is exactly how this call became the app's
/// highest-volume production error.
@visibleForTesting
Duration? nextOrderAlertPollDelayAfterRun({
  required bool isAuthenticated,
  required bool sessionExpired,
  required int consecutiveFailures,
}) {
  if (sessionExpired || !isAuthenticated) {
    return null;
  }
  return nextOrderAlertPollDelay(consecutiveFailures);
}

final orderAlertBridgeProvider = Provider<OrderAlertBridge>((ref) {
  final bridge = OrderAlertBridge(ref);
  ref.onDispose(bridge.dispose);
  return bridge;
});

class OrderAlertBridge {
  OrderAlertBridge(this._ref) {
    // Registered before initialisation so a session that dies during startup
    // still stops the poller.
    SessionExpiredSignal.instance.expired.addListener(_onSessionExpiredChanged);
    Future.microtask(_initialise);
  }

  /// A bridge that wires nothing up (no FCM, websocket or native channel), so
  /// tests can drive its push handlers directly.
  @visibleForTesting
  OrderAlertBridge.forTesting(this._ref);

  @visibleForTesting
  void debugHandleRemoteMessage(
    RemoteMessage message, {
    bool openedApp = false,
  }) => _handleRemoteMessage(message, openedApp: openedApp);

  @visibleForTesting
  void debugHandleLaunchPayload(Map<String, String> payload) =>
      _handleLaunchPayload(payload);

  @visibleForTesting
  void debugHandleWebNotificationClick(String invoiceId) =>
      _handleWebNotificationClick(invoiceId);

  final Ref _ref;
  final Logger _logger = Logger('OrderAlertBridge');

  StreamSubscription<RemoteMessage>? _onMessageSub;
  StreamSubscription<RemoteMessage>? _onOpenedSub;
  StreamSubscription<String>? _onTokenRefreshSub;
  StreamSubscription<Map<String, dynamic>>? _invoiceStreamSub;
  StreamSubscription<Map<String, dynamic>>? _kanbanUpdateSub;
  StreamSubscription<Map<String, dynamic>>? _shiftStreamSub;
  StreamSubscription<String>? _webNotificationClickSub;
  ProviderSubscription<PosState>? _posStateSub;
  Timer? _backgroundPollTimer;
  bool _hasInit = false;
  String? _currentToken;
  String? _pendingToken;
  bool _profilesPrefetchRequested = false;
  bool _isRegisteringToken = false;
  String? _queuedTokenRegistration;
  bool _queuedTokenRegistrationForce = false;
  String? _pendingWebNotificationInvoiceId;
  bool _reportedPollLoopThrow = false;

  bool get _shouldSuppressFcmNativeEffects =>
      !kIsWeb && defaultTargetPlatform == TargetPlatform.android;

  bool get _isIos => !kIsWeb && defaultTargetPlatform == TargetPlatform.iOS;

  /// iOS build shipped without GoogleService-Info.plist (or Firebase failed to
  /// start): there is no FCM, so the app runs on websocket + polling alone.
  bool get _iosWithoutFirebase => _isIos && Firebase.apps.isEmpty;

  /// iOS only: ask for alert/badge/sound permission and let a push that
  /// arrives while the app is open still show a banner and play its sound.
  Future<void> _requestIosPushPermission() async {
    final messaging = FirebaseMessaging.instance;
    final settings = await messaging.requestPermission(
      alert: true,
      badge: true,
      sound: true,
    );
    _logger.info('iOS push permission: ${settings.authorizationStatus}');
    await messaging.setForegroundNotificationPresentationOptions(
      alert: true,
      badge: true,
      sound: true,
    );
  }

  /// iOS only: the FCM token needs the APNs token first, which can lag a few
  /// seconds behind launch. A null result is fine: onTokenRefresh delivers it.
  Future<String?> _getIosFcmToken() async {
    try {
      final messaging = FirebaseMessaging.instance;
      for (var i = 0; i < 10 && await messaging.getAPNSToken() == null; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 500));
      }
      return await messaging.getToken();
    } catch (error, stackTrace) {
      _logger.error('iOS FCM token unavailable yet', error, stackTrace);
      return null;
    }
  }

  Future<void> _initialise() async {
    if (_hasInit) return;
    _hasInit = true;

    _logger.info("🚀 OrderAlertBridge initializing...");

    await OrderAlertNativeChannel.ensureInitialised();
    OrderAlertNativeChannel.setLaunchHandler(_handleLaunchPayload);

    // Realtime fallback via websocket to guarantee in-app popups even if FCM is delayed.
    final ws = _ref.read(webSocketServiceProvider);
    _logger.info("📡 Subscribing to websocket invoiceStream...");
    _invoiceStreamSub = ws.invoiceStream.listen(_handleRealtimeInvoice, onError: (error) {
      _logger.error('Failed processing websocket invoice alert', error, StackTrace.current);
    });

    _kanbanUpdateSub = ws.kanbanUpdates.listen(_handleKanbanUpdate, onError: (error) {
      _logger.error('Failed processing websocket kanban refresh event', error, StackTrace.current);
    });

    // Listen for shift start/end events via websocket
    _shiftStreamSub = ws.shiftUpdates.listen(_handleShiftEvent, onError: (error) {
      _logger.error('Failed processing websocket shift event', error, StackTrace.current);
    });

    _posStateSub = _ref.listen<PosState>(posNotifierProvider, (previous, next) {
      final prevProfile = previous?.selectedProfile?['name']?.toString();
      final nextProfile = next.selectedProfile?['name']?.toString();
      final profileChanged = nextProfile != null && nextProfile.isNotEmpty && nextProfile != prevProfile;

      if (_pendingToken != null && nextProfile != null && nextProfile.isNotEmpty) {
        _logger.info('POS profile selected while token pending - attempting registration');
        unawaited(_registerToken(_pendingToken, force: true));
      } else if (profileChanged && _currentToken != null) {
        _logger.info('POS profile changed to $nextProfile - re-registering device token');
        unawaited(_registerToken(_currentToken, force: true));
      }
    }, fireImmediately: true);

    // Foreground message handling (skip on web - no Firebase configured)
    if (_iosWithoutFirebase) {
      _logger.warning(
        'iOS: Firebase is not initialised (missing GoogleService-Info.plist?) '
        '- push disabled, websocket alerts still work',
      );
    } else if (!kIsWeb) {
      _logger.info("📱 Setting up FCM listeners...");
      _onMessageSub = FirebaseMessaging.onMessage.listen(_handleRemoteMessage);
      _onOpenedSub = FirebaseMessaging.onMessageOpenedApp.listen((message) {
        _handleRemoteMessage(message, openedApp: true);
      });

      // Process initial launch intent and background messages
      final launchPayload = await OrderAlertNativeChannel.consumeLaunchPayload();
      if (launchPayload != null) {
        _logger.info("🚀 Processing launch payload: ${launchPayload['invoice_id']}");
        _handleLaunchPayload(launchPayload);
      }

      final initialMessage = await FirebaseMessaging.instance.getInitialMessage();
      if (initialMessage != null) {
        _logger.info("🚀 Processing initial FCM message");
        _handleRemoteMessage(initialMessage, openedApp: true);
      }

      _onTokenRefreshSub = FirebaseMessaging.instance.onTokenRefresh.listen((
        token,
      ) {
        _logger.info("🔄 FCM token refreshed");
        unawaited(_registerToken(token));
      });

      // Request runtime permission (Android 13+ / iOS)
      if (_isIos) {
        try {
          await _requestIosPushPermission();
        } catch (error, stackTrace) {
          _logger.error('iOS push permission request failed', error, stackTrace);
        }
      } else {
        await FirebaseMessaging.instance.requestPermission();
      }
    } else {
      _logger.info(
        "🌐 Running on web - websocket alerts enabled, background web push is config-gated",
      );

      _webNotificationClickSub = WebNotificationClickService
          .notificationClicks()
          .listen(_handleWebNotificationClick);

      // Register the Firebase messaging service worker early so it reaches
      // "active" state before the user taps Enable Notifications.
      unawaited(WebPushRegistrationService.initServiceWorker());

      final initialNotificationId =
          WebNotificationClickService.consumeInitialNotificationId();
      if (initialNotificationId != null) {
        _handleWebNotificationClick(initialNotificationId);
      }

      if (shouldAutoPromptBrowserNotifications(
        webPushEnabled: FirebaseRuntimeConfig.webPushEnabled,
      )) {
        _logger.info("🔔 Requesting browser notification permission...");
        final granted = await WebNotificationService.requestPermission();
        if (granted) {
          _logger.info("✅ Browser notification permission granted");
        } else {
          _logger.warning("⚠️ Browser notification permission denied");
        }
      } else {
        _logger.info(
          "🔕 Web push is enabled for this environment; browser notification permission stays user-initiated.",
        );
      }
    }

    // Attach the auth listener only after FCM is fully wired so the
    // immediate callback does not race token fetch before messaging is ready.
    _listenToAuthState();
    
    _logger.info("✅ OrderAlertBridge initialization complete");
  }

  void _listenToAuthState() {
    _ref.listen<bool>(currentAuthStateProvider, (previous, next) {
      _logger.info("🔐 Auth state changed: previous=$previous next=$next");
      if (next) {
        unawaited(_onAuthenticated());
      } else {
        unawaited(_onLoggedOut());
      }
    }, fireImmediately: true);
  }

  void dispose() {
    SessionExpiredSignal.instance.expired
        .removeListener(_onSessionExpiredChanged);
    _onMessageSub?.cancel();
    _onOpenedSub?.cancel();
    _onTokenRefreshSub?.cancel();
    _invoiceStreamSub?.cancel();
    _kanbanUpdateSub?.cancel();
    _shiftStreamSub?.cancel();
    _webNotificationClickSub?.cancel();
    _posStateSub?.close();
    _backgroundPollTimer?.cancel();
    OrderAlertNativeChannel.setLaunchHandler(null);
  }

  Future<void> _onAuthenticated() async {
    _logger.info("🔐 User authenticated - registering device and syncing alerts");
    if (_iosWithoutFirebase) {
      _logger.warning('iOS without Firebase: skipping push token registration');
    } else if (!kIsWeb) {
      final token = _isIos
          ? await _getIosFcmToken()
          : await FirebaseMessaging.instance.getToken();
      if (token == null || token.isEmpty) {
        _logger.warning('FCM token not ready during auth setup; waiting for token refresh callback');
      }
      await _registerToken(token);
    } else {
      await _registerWebTokenIfPermissionGranted();
    }
    unawaited(_syncMuteCapabilityToNative());
    await _ref.read(orderAlertControllerProvider.notifier).syncPendingAlerts();

    final pendingNotificationId = _pendingWebNotificationInvoiceId;
    if (pendingNotificationId != null && pendingNotificationId.isNotEmpty) {
      _pendingWebNotificationInvoiceId = null;
      _navigateToPosForWebNotification(pendingNotificationId);
    }
    
    // Start background polling to ensure alerts stay in sync
    _startBackgroundPolling();
    
    _logger.info("✅ Authentication setup complete");
  }

  Future<WebPushRegistrationResult> enableWebPushNotifications() async {
    if (!kIsWeb) {
      return const WebPushRegistrationResult(
        status: WebPushRegistrationStatus.unsupported,
        message: 'Web push notifications are only available in the web app.',
      );
    }

    try {
      // Permission FIRST, before any other await.
      //
      // iOS requires Notification.requestPermission() to be the first async
      // call triggered by the user tap — the gesture does not survive a network
      // round-trip. It also has to happen before pushManager.subscribe(), which
      // on WebKit does not prompt on its own: with permission at `default` that
      // promise simply never settles, and the only thing the user saw was a
      // 30-second "Push subscription timed out". The timeout is generous
      // because it is a human answering a native modal, not a network call.
      final permission = await WebNotificationService.requestPermissionStatus(
        timeout: const Duration(seconds: 60),
        forcePrompt: true,
      );
      if (permission != 'granted') {
        _logger.warning('Web push enable stopped at permission: $permission');
        return webPushPermissionNotGrantedResult(
          permission,
          diagnostics: WebPushRegistrationService.captureEmergencyDiagnostics(
            failingStep: 'permission_prompt',
            failureReason: 'permission_not_granted',
          ),
        );
      }

      // VAPID: standard W3C push — works on iOS Safari PWA, Chrome, Firefox, Edge.
      // No Apple Developer account required.
      final vapidResult = await VapidSubscriptionService.requestSubscription(
        service: _ref.read(orderAlertServiceProvider),
      );

      if (vapidResult.status == VapidSubscriptionStatus.permissionDenied) {
        return webPushPermissionNotGrantedResult(
          'denied',
          diagnostics: WebPushRegistrationService.captureEmergencyDiagnostics(
            failingStep: vapidResult.failingStep ?? 'vapid_permission',
            failureReason: 'vapid_permission_denied',
            error: vapidResult.message,
          ),
        );
      }

      if (vapidResult.isSuccess && vapidResult.subscriptionJson != null) {
        await _registerVapidSubscription(vapidResult.subscriptionJson!, vapidResult.browser);
      } else if (!vapidResult.isSuccess) {
        _logger.warning('VAPID subscription failed: ${vapidResult.message}');
      }

      // FCM: Android Chrome + desktop (may fail on iOS — non-fatal if VAPID succeeded)
      final fcmResult = await WebPushRegistrationService.requestToken();
      if (fcmResult.hasToken) {
        try {
          await _registerToken(fcmResult.token, force: true);
        } catch (error, stackTrace) {
          _logger.error('FCM token registration failed during web push enable', error, stackTrace);
        }
      } else {
        _logger.debug('FCM token unavailable (expected on iOS): ${fcmResult.message}');
      }

      // Return success if either channel registered
      if (vapidResult.isSuccess) {
        return const WebPushRegistrationResult(
          status: WebPushRegistrationStatus.registered,
          message: 'Web push notifications enabled.',
        );
      }
      if (fcmResult.hasToken) {
        return fcmResult.asRegistered();
      }

      // Both failed — surface the VAPID failure message, and carry the FCM
      // diagnostics with it. Returning a bare message here is what made the
      // last iOS report undiagnosable: the screen only prints a diagnostics
      // line when the result has one, so a VAPID failure showed the release
      // stamp and nothing about which step actually broke.
      return WebPushRegistrationResult(
        status: WebPushRegistrationStatus.failed,
        message: vapidResult.message,
        diagnostics: (fcmResult.diagnostics ??
                WebPushRegistrationService.captureEmergencyDiagnostics(
                  failingStep: 'vapid_subscribe',
                ))
            .copyWith(
          failingStep: 'vapid_${vapidResult.failingStep ?? 'unknown'}',
          failureReason: 'vapid_subscription_failed',
          errorSummary: vapidResult.message,
        ),
      );
    } catch (error, stackTrace) {
      _logger.error('Failed to enable web push', error, stackTrace);
      final diagnostics = WebPushRegistrationService.captureEmergencyDiagnostics(
        failingStep: 'vapid_enable_exception',
        failureReason: 'vapid_enable_exception',
        error: error,
      );
      return webPushFailedFromException(error, diagnostics: diagnostics);
    }
  }

  Future<void> _registerVapidSubscription(String subscriptionJson, String? browser) async {
    try {
      await _ref.read(orderAlertServiceProvider).registerVapidSubscription(
        subscriptionJson: subscriptionJson,
        browser: browser,
      );
      _logger.info('VAPID web push subscription registered with backend');
    } catch (error, stackTrace) {
      _logger.error('Failed to register VAPID subscription with backend', error, stackTrace);
      rethrow;
    }
  }

  Future<void> _registerWebTokenIfPermissionGranted() async {
    // Silently re-register VAPID subscription if permission was already granted
    // (e.g. on app reload after the user previously tapped Enable Notifications).
    unawaited(_resubscribeVapidIfPermissionGranted());

    final result = await WebPushRegistrationService.getTokenIfPermissionGranted();
    if (!result.hasToken) {
      _logger.debug('Web push token not registered on auth: ${result.message}');
      return;
    }

    await _registerToken(result.token);
  }

  Future<void> _resubscribeVapidIfPermissionGranted() async {
    try {
      final vapidResult = await VapidSubscriptionService.subscribeIfPermissionGranted(
        service: _ref.read(orderAlertServiceProvider),
      );
      if (vapidResult.isSuccess && vapidResult.subscriptionJson != null) {
        await _registerVapidSubscription(vapidResult.subscriptionJson!, vapidResult.browser);
      }
    } catch (error, stackTrace) {
      _logger.error('Silent VAPID re-subscription failed', error, stackTrace);
    }
  }

  /// Hands the native layer this user's mute capability, so an alarm started by
  /// a background push locks the volume keys only for people who have no mute
  /// button to reach for.
  Future<void> _syncMuteCapabilityToNative() async {
    try {
      final roles = await _ref.read(userRolesFutureProvider.future);
      await OrderAlertNativeChannel.setCanMuteAlarm(roles.canMuteNotifications);
    } catch (error, stackTrace) {
      _logger.error('Failed to sync mute capability to native', error, stackTrace);
    }
  }

  Future<void> _onLoggedOut() async {
    _backgroundPollTimer?.cancel();
    _backgroundPollTimer = null;
    // The next user is not this user: a cached "may mute" must not survive.
    _ref.read(canMuteNotificationsCacheProvider.notifier).clear();
    await OrderAlertNativeChannel.setCanMuteAlarm(false);
    final controller = _ref.read(orderAlertControllerProvider.notifier);
    await controller.clearAll();
    await controller.resetTokenCache();
  }

  void _handleRemoteMessage(RemoteMessage message, {bool openedApp = false}) {
    final data = message.data;
    if (data.isEmpty) {
      return;
    }
    final type = data['type'];
    _logger.info('FCM message received type=$type openedApp=$openedApp data=${data.toString()}');
    switch (type) {
      case 'new_invoice':
        final alert = InvoiceAlert.fromFcmData(data);
        _logger.info(
          'FCM new_invoice: ${alert.invoiceId} '
          'requires=${alert.requiresAcceptance} '
          'acceptance=${alert.acceptanceStatus}'
        );
        unawaited(
          _queueAlert(
            alert,
            triggerNativeEffects: !_shouldSuppressFcmNativeEffects && !openedApp,
          ),
        );
        // Don't sync immediately - give the server time to update
        // The websocket event will also trigger and sync if needed
        Future.delayed(const Duration(seconds: 2), () {
          _ref.read(orderAlertControllerProvider.notifier).syncPendingAlerts();
        });
        break;
      case 'invoice_accepted':
        final invoiceId = data['invoice_id']?.toString();
        if (invoiceId != null && invoiceId.isNotEmpty) {
          _logger.info('FCM invoice_accepted: $invoiceId - stopping alarm on this device');
          final controller = _ref.read(orderAlertControllerProvider.notifier);
          
          // Handle acceptance immediately - this stops the alarm
          unawaited(Future(() async {
            await controller.handleInvoiceAccepted(invoiceId);
            await controller.syncPendingAlerts();
          }));
        }
        break;
      case 'shift_started':
      case 'shift_ended':
        _logger.info('FCM shift event: $type - ${data['user_full_name']} on ${data['pos_profile']}');
        // Android shows the FCM notification automatically (it has title/body in the data payload)
        // No additional in-app handling needed — the native notification is sufficient
        break;
      case 'expense_approval_required':
        _logger.info(
          'FCM expense approval: ${data['expense_id']} '
          'from ${data['requested_by_name']} for ${data['amount']}',
        );
        // The tray entry is drawn by the SDK from the notification block, so
        // nothing has to be rendered here. What does matter is the manager who
        // already has the expenses screen open: without this the new request
        // would not appear until they pulled to refresh, and the push would
        // point at a list that does not show it.
        unawaited(
          _refreshPendingExpenses(expenseMonth: data['expense_month']?.toString()),
        );
        break;
      case 'label_stock_alert':
        _logger.info(
          'FCM label stock alert: ${data['count']} label(s) need printing',
        );
        // The daily digest of B2B labels that must go to the print house.
        // The tray entry is drawn by the SDK; here the side-menu badge and an
        // open labels screen catch up, and a tap lands on the board.
        unawaited(_refreshLabels());
        break;
      case 'branch_count_approval':
      case 'branch_count_rejected':
        _logger.info(
          'FCM branch weekly count: $type ${data['count_name'] ?? ''}',
        );
        // A staff count waiting for this approver, or this counter's count
        // sent back. The tray entry is drawn by the SDK; here the home banner,
        // the drawer and the approvals badge catch up, and a tap lands on the
        // count (approval) or on the recount (rejection).
        _refreshWeeklyCount();
        break;
      case 'task_notification':
        _logger.info(
          'FCM task notification: ${data['event']} on ${data['task_id']}',
        );
        // Assigned / submitted / approved / mentioned / due / overdue. The
        // tray entry is drawn by the SDK (or natively in the foreground);
        // here an open board or detail screen and the menu badge catch up,
        // and a tap lands on the task itself.
        _refreshTasks(data['task_id']?.toString());
        break;
      case 'checklist_notification':
        _logger.info(
          'FCM checklist notification: ${data['event']} at ${data['location']}',
        );
        // Due soon (staff), overdue / missed / out of range (managers). Here
        // an open checklist or compliance screen and the menu badge catch
        // up; a tap lands on today's list, or on compliance for a problem.
        _refreshChecklists();
        break;
      case 'followup_daily':
        _logger.info('FCM follow-up digest: ${data['count'] ?? ''} due');
        // The 12:00 digest of customer follow-ups due today. The tray entry is
        // drawn by the SDK; an open list catches up, and a tap opens it.
        _ref.invalidate(followupsTodayProvider);
        break;
      case 'settlement_reminder':
        _logger.info(
          'FCM settlement reminder: ${data['kind']} for ${data['customer']}',
        );
        // A B2B shop's agreed pay day is due / overdue, or the previous
        // invoice should be collected with this delivery. The tray entry is
        // drawn by the SDK; here the "Collections due" badge and any open
        // credit screen catch up, and a tap lands on the shop's account.
        _refreshSettlement(data['customer']?.toString());
        break;
      case 'courier_alert':
        _logger.info(
          'FCM courier alert: ${data['anomaly_type']} (${data['severity']})',
        );
        // A courier tracking anomaly was raised. The tray entry is drawn by
        // the SDK; here the drawer badge and an open alerts screen catch up,
        // and a tap lands on the alerts list.
        _refreshCourierAlerts();
        break;
      case 'chat_waiting':
        _logger.info('FCM chat waiting: ${data['conversation'] ?? ''}');
        // A customer chat has waited too long for a reply. The tray entry is
        // drawn natively (no order alarm); here the inbox badge and any open
        // chat screen catch up, and a tap opens the conversation.
        _refreshChats(data['conversation']?.toString());
        break;
      case 'stock_handover':
        _logger.info(
          'FCM stock handover: ${data['notification_id'] ?? ''}',
        );
        // One side declared (or changed) a stock handover and the other side
        // must confirm it. The tray entry is drawn by the SDK; here an open
        // Stock Transfer screen catches up, and a tap lands on its handovers.
        _refreshStockHandovers();
        break;
      default:
        _logger.debug('Ignored push message of type $type');
    }
    // Every push is also a row on the Notifications page: move the bell.
    refreshNotificationBadgeAfterPush(_ref);
    if (openedApp) {
      _reportPushTapped(data);
      // A tap on the tray entry lands where the Notifications page would
      // send the same push (one table: push_tap_route.dart).
      _openPushTarget(data);
    }
  }

  /// A push the user opened from the tray (any type, the order alarm's
  /// included): its history row is marked read. Fire-and-forget; the order
  /// alarm handling above is untouched by it.
  void _reportPushTapped(Map<String, dynamic> data) {
    try {
      unawaited(_ref.read(pushReadReporterProvider).report(data));
    } catch (error, stackTrace) {
      _logger.error('Failed to report a tapped push as read', error, stackTrace);
    }
  }

  /// Navigates to the screen a tapped push belongs to, if it has one.
  void _openPushTarget(Map<String, dynamic> data) {
    final route = pushTapRoute(data);
    if (route != null) {
      _navigateTo(route);
    }
  }

  /// Pull the expenses list again so a screen that is already open shows the
  /// request the push just announced.
  ///
  /// Only when the list has been loaded once. Calling  on a notifier
  /// nobody has opened would fire the manager-only endpoint on every device
  /// that receives the push, including one whose user cannot see expenses at
  /// all — an error toast for a screen they never asked for.
  ///
  /// [expenseMonth] is the month the request is FILED under, which is not
  /// always the current one: a request dated 31 Aug and entered on 1 Sept lives
  /// in 2026-08. A plain refresh reloads whatever month is selected, so without
  /// this the manager is taken to a list that provably does not contain the
  /// request they were just told about.
  Future<void> _refreshPendingExpenses({String? expenseMonth}) async {
    // The menu badge moves whether or not the expenses screen is open.
    _ref.invalidate(pendingApprovalsProvider);
    try {
      if (!_ref.read(expensesNotifierProvider).initialized) {
        return;
      }
      final notifier = _ref.read(expensesNotifierProvider.notifier);
      final month = expenseMonth?.trim() ?? '';
      if (month.isNotEmpty) {
        await notifier.setMonth(month);
      } else {
        await notifier.refresh();
      }
    } catch (error, stackTrace) {
      _logger.error('Failed to refresh expenses after approval push', error, stackTrace);
    }
  }

  /// Badge + (if it was ever opened) the labels board, after a label push.
  Future<void> _refreshLabels() async {
    _ref.invalidate(labelAlertCountProvider);
    try {
      if (!_ref.read(labelsNotifierProvider).initialized) {
        return;
      }
      await _ref.read(labelsNotifierProvider.notifier).refresh();
    } catch (error, stackTrace) {
      _logger.error('Failed to refresh labels after stock push', error, stackTrace);
    }
  }

  /// Pending counts + any task screen already open. Never starts one.
  void _refreshTasks(String? taskId) {
    try {
      refreshTasksAfterPush(_ref, taskId: taskId);
    } catch (error, stackTrace) {
      _logger.error('Failed to refresh tasks after push', error, stackTrace);
    }
  }

  /// Badge, Collections list and (if open) the shop's terms card. Invalidating
  /// an autoDispose provider nobody watches is free, so this never starts a
  /// fetch for a screen that is not on display.
  void _refreshSettlement(String? customer) {
    try {
      _ref.invalidate(pendingApprovalsProvider);
      _ref.invalidate(collectionsDueProvider);
      final id = customer?.trim() ?? '';
      if (id.isNotEmpty) {
        _ref.invalidate(settlementTermsProvider(SettlementParty.customer(id)));
      }
    } catch (error, stackTrace) {
      _logger.error('Failed to refresh after settlement push', error, stackTrace);
    }
  }

  /// Badge + any checklist screen already open. Never starts one.
  void _refreshChecklists() {
    try {
      refreshChecklistsAfterPush(_ref);
    } catch (error, stackTrace) {
      _logger.error('Failed to refresh checklists after push', error, stackTrace);
    }
  }

  /// Re-read the courier alerts badge and list after a courier_alert push.
  void _refreshCourierAlerts() {
    _ref.invalidate(courierAlertCountsProvider);
    _ref.invalidate(courierAlertsProvider);
  }

  /// Unread badge + an open inbox/thread. Never starts a screen's fetch.
  void _refreshChats(String? conversation) {
    try {
      final id = conversation?.trim() ?? '';
      refreshChatsAfterPush(_ref, conversation: id.isEmpty ? null : id);
    } catch (error, stackTrace) {
      _logger.error('Failed to refresh chats after push', error, stackTrace);
    }
  }

  /// Any open handover list. Never starts a fetch for a closed screen.
  void _refreshStockHandovers() {
    try {
      refreshStockHandoversAfterPush(_ref);
    } catch (error, stackTrace) {
      _logger.error('Failed to refresh handovers after push', error, stackTrace);
    }
  }

  /// Banner, drawer and approvals badge after a weekly-count push. The status
  /// provider is one small call; the list/detail are autoDispose, so
  /// invalidating them never starts a fetch for a closed screen.
  void _refreshWeeklyCount() {
    try {
      _ref.invalidate(weeklyCountStatusProvider);
      _ref.invalidate(weeklyCountListProvider);
      _ref.invalidate(pendingApprovalsProvider);
    } catch (error, stackTrace) {
      _logger.error('Failed to refresh weekly count after push', error, stackTrace);
    }
  }

  void _navigateTo(String route) {
    final context = rootNavigatorKey.currentContext;
    if (context == null) {
      return;
    }
    GoRouter.of(context).go(route);
  }

  void _handleLaunchPayload(Map<String, String> payload) {
    final type = payload['type'];
    if (type == 'new_invoice') {
      unawaited(
        _queueAlert(
          InvoiceAlert.fromFcmData(payload),
          triggerNativeEffects: false,
        ),
      );
      unawaited(
        _ref.read(orderAlertControllerProvider.notifier).syncPendingAlerts(),
      );
    } else if (type == 'invoice_accepted') {
      final invoiceId = payload['invoice_id'];
      if (invoiceId != null && invoiceId.isNotEmpty) {
        _logger.info('Launch payload invoice_accepted: $invoiceId - stopping alarm');
        final controller = _ref.read(orderAlertControllerProvider.notifier);
        // Use await to ensure alarm stops before continuing
        Future(() async {
          await controller.handleInvoiceAccepted(invoiceId);
          await controller.syncPendingAlerts();
        });
      }
    } else if (type == 'expense_approval_required') {
      // Tapped from the tray while the app was dead. The list is the whole
      // point of the notification, so go there rather than dropping the
      // manager on whatever screen they left open.
      _logger.info('Launch payload expense_approval_required: ${payload['expense_id']}');
      unawaited(_refreshPendingExpenses(expenseMonth: payload['expense_month']));
    } else if (type == 'label_stock_alert') {
      unawaited(_refreshLabels());
    } else if (type == 'branch_count_approval' ||
        type == 'branch_count_rejected') {
      _refreshWeeklyCount();
    } else if (type == 'task_notification') {
      _refreshTasks(payload['task_id']);
    } else if (type == 'checklist_notification') {
      _refreshChecklists();
    } else if (type == 'followup_daily') {
      _ref.invalidate(followupsTodayProvider);
    } else if (type == 'settlement_reminder') {
      _refreshSettlement(payload['customer']);
    } else if (type == 'courier_alert') {
      _refreshCourierAlerts();
    } else if (type == 'chat_waiting') {
      _refreshChats(payload['conversation']);
    } else if (type == 'stock_handover') {
      _refreshStockHandovers();
    }
    refreshNotificationBadgeAfterPush(_ref);
    // Opened from the tray: its history row is read now.
    _reportPushTapped(payload);
    // Same landing as a live tray tap and as the Notifications page.
    _openPushTarget(payload);
  }

  Future<void> _queueAlert(
    InvoiceAlert alert, {
    bool triggerNativeEffects = true,
  }) async {
    if (!alert.requiresAcceptance) {
      return;
    }
    await _ref
        .read(orderAlertControllerProvider.notifier)
        .enqueueAlert(
          alert,
          fromNotification: true,
          triggerNativeEffects: triggerNativeEffects,
        );
  }

  void _handleRealtimeInvoice(Map<String, dynamic> payload) {
    try {
      _logger.info("Websocket invoice received: ${payload.toString()}");
      // The web app has no foreground FCM stream; a new order's push lands
      // on the Notifications page too, so the bell catches up from here.
      refreshNotificationBadgeAfterPush(_ref);

      final alert = InvoiceAlert.fromDynamic(payload);
      final id = payload['name'] ?? payload['invoice_id'];
      final acceptanceStatus = payload['acceptance_status'] ?? payload['custom_acceptance_status'] ?? 'Unknown';
      
      _logger.info(
        "Websocket invoice payload name=$id "
        "requires=${alert.requiresAcceptance} "
        "acceptance=$acceptanceStatus "
        "posProfile=${alert.posProfile}"
      );
      
      if (!alert.requiresAcceptance) {
        _logger.info("Skipping invoice $id - does not require acceptance (status=$acceptanceStatus)");
        return;
      }
      
      final controller = _ref.read(orderAlertControllerProvider.notifier);
      _logger.info("Enqueuing alert for invoice $id from websocket");
      unawaited(controller.enqueueAlert(alert, fromNotification: false));
      
      // Show browser notification on web platform
      if (kIsWeb) {
        _logger.info("🌐 Showing browser notification for invoice $id");
        unawaited(
          WebNotificationService.showInvoiceAlert(
            invoiceId: alert.invoiceId,
            displayId: alert.displayId,
            customerName: alert.customerName ?? 'Unknown Customer',
            total: alert.grandTotal,
            posProfile: alert.posProfile,
          ),
        );
      }
      
      // Delay sync to avoid race condition with server API
      Future.delayed(const Duration(seconds: 2), () {
        controller.syncPendingAlerts();
      });
    } catch (error, stackTrace) {
      _logger.error('Failed to enqueue realtime invoice alert', error, stackTrace);
    }
  }

  void _handleWebNotificationClick(String invoiceId) {
    if (invoiceId.isEmpty) {
      return;
    }

    _logger.info('Web notification click received for invoice $invoiceId');
    _pendingWebNotificationInvoiceId = invoiceId;
    // The click URL carries only the invoice id. Invoice pushes set
    // notification_id to the invoice id, which is what the server keys their
    // history row on, so this is enough to find the row.
    _reportPushTapped({
      'type': 'new_invoice',
      'invoice_id': invoiceId,
      'notification_id': invoiceId,
    });

    if (_ref.read(currentAuthStateProvider)) {
      unawaited(_ref.read(orderAlertControllerProvider.notifier).syncPendingAlerts());
      _pendingWebNotificationInvoiceId = null;
      _navigateToPosForWebNotification(invoiceId);
    }
  }

  void _navigateToPosForWebNotification(String invoiceId) {
    final context = rootNavigatorKey.currentContext;
    if (context == null) {
      _pendingWebNotificationInvoiceId = invoiceId;
      return;
    }

    GoRouter.of(context).go(
      AppRoutes.pos,
      extra: {
        'type': 'new_invoice',
        'invoice_id': invoiceId,
        'notification_id': invoiceId,
      },
    );
  }

  void _handleShiftEvent(Map<String, dynamic> payload) {
    try {
      final eventType = payload['event_type']?.toString() ?? '';
      final userFullName = payload['user_full_name']?.toString() ?? 'Unknown';
      final posProfile = payload['pos_profile']?.toString() ?? '';

      final isStarted = eventType == 'started';
      final title = isStarted ? 'Shift Started' : 'Shift Ended';
      final body = '$userFullName ${isStarted ? 'opened' : 'closed'} a shift on $posProfile';

      _logger.info('Shift event: $eventType by $userFullName on $posProfile');

      // Show browser notification on web
      if (kIsWeb) {
        unawaited(
          WebNotificationService.showShiftNotification(
            title: title,
            body: body,
            posProfile: posProfile,
          ),
        );
      }
    } catch (error, stackTrace) {
      _logger.error('Failed processing shift event', error, stackTrace);
    }
  }

  void _handleKanbanUpdate(Map<String, dynamic> payload) {
    try {
      final event = payload['event']?.toString() ?? '';
      final forceRefresh = _isTruthyFlag(payload['force_refresh']);
      if (!forceRefresh && event != 'invoice_reassigned') {
        return;
      }

      final invoiceId =
          payload['invoice_id']?.toString() ?? payload['name']?.toString() ?? '';
      _logger.info(
        'Kanban update requires alert sync event=$event '
        'invoice=$invoiceId forceRefresh=$forceRefresh',
      );

      unawaited(_ref.read(orderAlertControllerProvider.notifier).syncPendingAlerts());
    } catch (error, stackTrace) {
      _logger.error(
        'Failed processing websocket kanban alert refresh',
        error,
        stackTrace,
      );
    }
  }

  Future<void> _registerToken(String? token, {bool force = false}) async {
    _currentToken = token;

    if (token == null || token.isEmpty) {
      _logger.warning('FCM token unavailable; registration skipped');
      return;
    }

    final isAuthenticated = _ref.read(currentAuthStateProvider);
    if (!isAuthenticated) {
      _logger.debug('Skipping token registration while logged out');
      return;
    }

    if (_isRegisteringToken) {
      _queuedTokenRegistration = token;
      _queuedTokenRegistrationForce = _queuedTokenRegistrationForce || force;
      _logger.debug('Token registration already in flight; queued latest request');
      return;
    }

    _isRegisteringToken = true;

    try {
      final profiles = await _waitForPosProfiles();
      if (profiles == null || profiles.isEmpty) {
        _logger.warning('POS profile unavailable; deferring device registration');
        _pendingToken = token;
        return;
      }

      _pendingToken = null;

      final normalizedProfiles = [...profiles]..sort();
      _logger.info('Registering device for POS profiles: $normalizedProfiles');

      final userRoles = await _ref.read(userRolesFutureProvider.future);
      final user = userRoles.user;
      final controller = _ref.read(orderAlertControllerProvider.notifier);

      var shouldRegister = true;
      if (!force) {
        shouldRegister = await controller.shouldRegisterToken(token, user, normalizedProfiles);
      }

      if (!shouldRegister) {
        _logger.debug('Token already registered for $user with profiles $normalizedProfiles');
        return;
      }

      final platform = kIsWeb
          ? 'Web'
          : (defaultTargetPlatform == TargetPlatform.iOS ? 'iOS' : 'Android');
      final deviceName = switch (platform) {
        'iOS' => 'iOS POS',
        'Android' => 'Android POS',
        _ => 'Jarz POS',
      };

      // Reporting the build makes Jarz Mobile Device the fleet inventory: it
      // is what tells you which devices are still below the floor before you
      // raise it, instead of finding out when they lock.
      String? appVersion;
      try {
        appVersion = (await loadAppBuildIdentity()).version;
      } catch (_) {
        // Never let version reporting cost us the push registration.
      }

      await _ref
          .read(orderAlertServiceProvider)
          .registerDevice(
            token: token,
            platform: platform,
            deviceName: deviceName,
            appVersion: appVersion,
            posProfiles: normalizedProfiles,
          );
      await controller.markTokenRegistered(token, user, normalizedProfiles);
      _logger.info('Registered FCM token for $user with ${normalizedProfiles.length} POS profile(s)');
    } catch (error, stackTrace) {
      _logger.error('Failed to register FCM token', error, stackTrace);
      await _ref.read(orderAlertControllerProvider.notifier).resetTokenCache();
      _pendingToken = token;
    } finally {
      _isRegisteringToken = false;

      final queuedToken = _queuedTokenRegistration;
      final queuedForce = _queuedTokenRegistrationForce;
      _queuedTokenRegistration = null;
      _queuedTokenRegistrationForce = false;

      if (queuedToken != null && queuedToken.isNotEmpty) {
        _logger.debug('Running queued token registration after in-flight request completed');
        unawaited(_registerToken(queuedToken, force: queuedForce));
      }
    }
  }

  /// Stop polling the moment the server tells us the session is gone.
  ///
  /// A dead session cannot recover by being asked again, so retrying is pure
  /// noise: this loop against a dead session was the app's single
  /// highest-volume production error.
  void _onSessionExpiredChanged() {
    if (!SessionExpiredSignal.instance.expired.value) {
      return;
    }
    if (_backgroundPollTimer == null) {
      return;
    }
    _logger.info("🔕 Server session is gone - stopping alert polling");
    _backgroundPollTimer?.cancel();
    _backgroundPollTimer = null;
  }

  /// A self-rescheduling one-shot rather than [Timer.periodic].
  ///
  /// Periodic fired every 10s regardless of whether the previous poll had
  /// succeeded, so a permanent failure was retried 360 times an hour. This
  /// version widens the gap while the server keeps refusing and drops back to
  /// the normal interval on the first answer.
  void _startBackgroundPolling() {
    _scheduleNextPoll(PollingIntervals.orderAlert);
    _logger.info(
      "⏰ Started background polling for alerts "
      "(every ${PollingIntervals.orderAlert.inSeconds}s)",
    );
  }

  void _scheduleNextPoll(Duration delay) {
    _backgroundPollTimer?.cancel();
    _backgroundPollTimer = Timer(delay, () => unawaited(_runBackgroundPoll()));
  }

  Future<void> _runBackgroundPoll() async {
    // The timer has fired; nothing is scheduled until this run schedules it.
    _backgroundPollTimer = null;

    if (!_ref.read(currentAuthStateProvider)) {
      return;
    }
    if (SessionExpiredSignal.instance.expired.value) {
      return;
    }

    _logger.debug("⏰ Background polling - syncing alerts");
    final controller = _ref.read(orderAlertControllerProvider.notifier);
    var pollThrew = false;
    try {
      await controller.syncPendingAlerts();
    } catch (error, stackTrace) {
      pollThrew = true;
      // syncPendingAlerts handles its own failures, so this is only reachable
      // if that contract breaks. Reported once: the fix for a flood must not
      // become a second flood.
      if (!_reportedPollLoopThrow) {
        _reportedPollLoopThrow = true;
        _logger.error('Background alert poll threw', error, stackTrace);
      }
    }

    var failures = controller.consecutiveSyncFailures;
    if (pollThrew && failures < 1) {
      failures = 1;
    }

    final sessionExpired = SessionExpiredSignal.instance.expired.value;
    final next = nextOrderAlertPollDelayAfterRun(
      isAuthenticated: _ref.read(currentAuthStateProvider),
      sessionExpired: sessionExpired,
      consecutiveFailures: failures,
    );
    if (next == null) {
      if (sessionExpired) {
        // Latched by the poll that just ran.
        _logger.info("🔕 Server session is gone - stopping alert polling");
      }
      return;
    }
    _scheduleNextPoll(next);
  }

  Future<List<String>?> _waitForPosProfiles({Duration timeout = PollingIntervals.waitForProfiles}) async {
    List<String>? extract(PosState state) {
      final selected = state.selectedProfile?['name']?.toString();
      if (selected != null && selected.isNotEmpty) {
        return [selected];
      }

      if (state.profiles.length == 1) {
        final only = state.profiles.first['name']?.toString();
        if (only != null && only.isNotEmpty) {
          return [only];
        }
      }

      return null;
    }

    Future<void> ensureProfilesLoaded(PosState state) async {
      if (_profilesPrefetchRequested) return;
      if (state.isLoading) return;
      if (state.profiles.isNotEmpty) return;
      _profilesPrefetchRequested = true;
      try {
        await _ref.read(posNotifierProvider.notifier).loadProfiles();
      } catch (error, stackTrace) {
        _logger.error('Failed to prefetch POS profiles', error, stackTrace);
      } finally {
        _profilesPrefetchRequested = false;
      }
    }

    final initialState = _ref.read(posNotifierProvider);
    await ensureProfilesLoaded(initialState);

    final initialResult = extract(initialState);
    if (initialResult != null) {
      return initialResult;
    }

    final completer = Completer<List<String>?>();
    late ProviderSubscription<PosState> subscription;
    Timer? timer;

    void complete(List<String>? value) {
      if (completer.isCompleted) {
        return;
      }
      completer.complete(value);
      timer?.cancel();
      subscription.close();
    }

    subscription = _ref.listen<PosState>(posNotifierProvider, (previous, next) {
      final result = extract(next);
      if (result != null) {
        complete(result);
      } else {
        unawaited(ensureProfilesLoaded(next));
      }
    });

    timer = Timer(timeout, () {
      _logger.warning('Timed out waiting for POS profile selection');
      complete(null);
    });

    return completer.future;
  }
}

bool _isTruthyFlag(dynamic value) {
  if (value is bool) return value;
  if (value is num) return value != 0;
  final text = value?.toString().toLowerCase();
  return text == '1' || text == 'true' || text == 'yes';
}
