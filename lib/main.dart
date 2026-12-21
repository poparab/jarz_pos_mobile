import 'dart:async';
import 'dart:ui';

import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/foundation.dart'
    show TargetPlatform, defaultTargetPlatform, kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hive_flutter/hive_flutter.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'src/core/env/env.dart';

import 'src/core/app.dart';
import 'src/core/debug/app_error_console.dart';
import 'src/core/debug/app_error_reporter.dart';
import 'src/core/firebase/firebase_runtime_config.dart';
import 'src/core/localization/locale_notifier.dart';
import 'src/core/monitoring/sentry_service.dart';
import 'src/core/widgets/global_orientation_enforcer.dart';
import 'src/features/settings/data/alarm_sound_service.dart';

@pragma('vm:entry-point')
Future<void> firebaseMessagingBackgroundHandler(RemoteMessage message) async {
  if (!kIsWeb) {
    await Firebase.initializeApp();
  }
}

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();

  _installGlobalErrorHandling();
  await _loadEnvSafely();

  final sentryConfig = SentryRuntimeConfig.fromEnvironment(
    appEnvironment: resolveEnvName(currentHost: Uri.base.host),
  );

  await runZonedGuarded<Future<void>>(
    () async {
      var appRunnerStarted = false;

      try {
        await SentryService.instance.initialize(
          config: sentryConfig,
          appRunner: () async {
            appRunnerStarted = true;
            await _bootstrapAndRunApp();
          },
        );
      } catch (error, stackTrace) {
        AppErrorReporter.instance.capture(
          source: 'SentryInit',
          error: error,
          stackTrace: stackTrace,
          summary: 'Sentry initialization failed; starting app without Sentry',
        );

        if (!appRunnerStarted) {
          await _bootstrapAndRunApp();
        }
      }
    },
    (error, stackTrace) {
      AppErrorReporter.instance.capture(
        source: 'Zone',
        error: error,
        stackTrace: stackTrace,
        summary: 'Unhandled asynchronous error',
        fatal: true,
      );
    },
  );
}

Future<void> _loadEnvSafely() async {
  try {
    await loadEnv();
  } catch (error, stackTrace) {
    AppErrorReporter.instance.capture(
      source: 'Env',
      error: error,
      stackTrace: stackTrace,
      summary: 'Environment configuration failed to load; continuing with defaults',
    );
  }
}

Future<void> _bootstrapAndRunApp() async {
  await _initializeFirebaseSafely();
  await _initializeLocaleStorageSafely();

  final alarmSoundService = await _createAlarmSoundService();

  if (!kIsWeb) {
    try {
      await GlobalOrientationEnforcer.applyStartupOrientation();
    } catch (error, stackTrace) {
      // A platform-channel failure must not prevent the till from starting.
      AppErrorReporter.instance.capture(
        source: 'StartupOrientation',
        error: error,
        stackTrace: stackTrace,
        summary:
            'Startup orientation could not be applied; continuing with the system default',
      );
    }

    try {
      SystemChrome.setSystemUIOverlayStyle(
        const SystemUiOverlayStyle(
          statusBarColor: Colors.transparent,
          statusBarIconBrightness: Brightness.dark,
          systemNavigationBarColor: Colors.transparent,
          systemNavigationBarIconBrightness: Brightness.dark,
        ),
      );
    } catch (error, stackTrace) {
      // The overlay style is cosmetic. Keep startup alive if the platform
      // rejects this channel call on an unusual device or webview.
      AppErrorReporter.instance.capture(
        source: 'StartupSystemUi',
        error: error,
        stackTrace: stackTrace,
        summary:
            'System UI styling could not be applied; continuing with defaults',
      );
    }
  }

  runApp(
    ProviderScope(
      observers: [AppProviderObserver()],
      overrides: [
        alarmSoundServiceProvider.overrideWithValue(alarmSoundService),
      ],
      child: const JarzPosApp(),
    ),
  );
}

Future<void> _initializeFirebaseSafely() async {
  try {
    await _initializeFirebaseForCurrentPlatform();
  } catch (error, stackTrace) {
    AppErrorReporter.instance.capture(
      source: 'FirebaseInit',
      error: error,
      stackTrace: stackTrace,
      summary: !kIsWeb && defaultTargetPlatform == TargetPlatform.iOS
          ? 'Firebase initialization failed on iOS (GoogleService-Info.plist '
                'missing or invalid?); continuing without push'
          : 'Firebase initialization failed; continuing without Firebase services',
    );
  }
}

Future<void> _initializeLocaleStorageSafely() async {
  try {
    await Hive.initFlutter();
    if (!Hive.isBoxOpen(localeSettingsBoxName)) {
      await Hive.openBox(localeSettingsBoxName);
    }
  } catch (error, stackTrace) {
    AppErrorReporter.instance.capture(
      source: 'LocaleStorage',
      error: error,
      stackTrace: stackTrace,
      summary: 'Locale storage unavailable; continuing without persisted locale preferences',
      details: const <String, Object?>{'box': localeSettingsBoxName},
    );
  }
}

Future<AlarmSoundService> _createAlarmSoundService() async {
  try {
    final prefs = await SharedPreferences.getInstance();
    final service = AlarmSoundService(prefs);
    await service.restoreSelectedSoundOnNative();
    return service;
  } catch (error, stackTrace) {
    AppErrorReporter.instance.capture(
      source: 'AlarmSoundPreferences',
      error: error,
      stackTrace: stackTrace,
      summary: 'Alarm sound preferences unavailable; using in-memory settings for this session',
    );
    return AlarmSoundService.inMemory();
  }
}

Future<void> _initializeFirebaseForCurrentPlatform() async {
  if (Firebase.apps.isNotEmpty) {
    return;
  }

  if (kIsWeb) {
    final options = FirebaseRuntimeConfig.webOptions;
    if (options == null) {
      if (FirebaseRuntimeConfig.webPushEnabled) {
        debugPrint('Firebase web push is enabled but Firebase web config is incomplete.');
      }
      return;
    }

    await Firebase.initializeApp(options: options);
    return;
  }

  await Firebase.initializeApp();
  FirebaseMessaging.onBackgroundMessage(firebaseMessagingBackgroundHandler);
}

void _installGlobalErrorHandling() {
  FlutterError.onError = (details) {
    FlutterError.presentError(details);
    AppErrorReporter.instance.captureFlutterError(details);
  };

  ErrorWidget.builder = buildAppErrorWidget;

  PlatformDispatcher.instance.onError = (error, stackTrace) {
    AppErrorReporter.instance.capture(
      source: 'PlatformDispatcher',
      error: error,
      stackTrace: stackTrace,
      summary: 'Unhandled platform error',
      fatal: true,
    );
    return true;
  };
}
