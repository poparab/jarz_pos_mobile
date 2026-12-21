import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:jarz_pos/src/core/network/app_upgrade_signal.dart';
import 'package:jarz_pos/src/core/network/dio_provider.dart';
import 'package:jarz_pos/src/features/about/data/about_release_info_repository.dart';
import 'package:jarz_pos/src/shared/app_update/app_identity_interceptor.dart';

import '../../helpers/mock_services.dart';
import 'app_release_test_utils.dart';

void main() {
  tearDown(AppUpgradeSignal.instance.clear);

  // The fake adapter answers on real async time, so give it a real tick.
  Future<void> settle(WidgetTester t) async {
    for (var i = 0; i < 6; i++) {
      await t.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 5)),
      );
      await t.pump(const Duration(milliseconds: 50));
    }
  }

  Future<void> pump(WidgetTester t, Widget w) async {
    await t.pumpWidget(w);
    await settle(t);
  }

  group('force-update gate', () {
    testWidgets('shows the blocking page on update_required, with the query', (
      t,
    ) async {
      final a = RecordingAdapter(200, updateRequiredBody);
      await pump(t, hostApp(dio: dioWith(a), id: identity('android')));

      expect(find.byKey(const Key('app-update-required')), findsOneWidget);
      expect(find.text('Update required'), findsOneWidget);
      expect(find.text('the app'), findsNothing);
      final q = a.seen.single.queryParameters;
      expect(q['app'], 'staff');
      expect(q['platform'], 'android');
      expect(q['build_number'], '100');
      expect(a.seen.single.path, contains('get_app_requirement'));
    });

    testWidgets('page is Arabic under an Arabic locale', (t) async {
      final a = RecordingAdapter(200, updateRequiredBody);
      await pump(
        t,
        hostApp(
          dio: dioWith(a),
          id: identity('android'),
          locale: const Locale('ar'),
        ),
      );
      expect(find.text('التحديث مطلوب'), findsOneWidget);
      expect(find.text('تحميل التحديث'), findsOneWidget);
    });

    testWidgets('download button opens the url', (t) async {
      Uri? opened;
      final a = RecordingAdapter(200, updateRequiredBody);
      await pump(
        t,
        hostApp(
          dio: dioWith(a),
          id: identity('android'),
          openUrl: (u) async {
            opened = u;
            return true;
          },
        ),
      );
      await t.tap(find.byKey(const Key('app-update-download')));
      await settle(t);
      expect(opened.toString(), 'https://erp.example/staff/download/');
    });

    testWidgets('Check again lets the user in once the floor is lowered', (
      t,
    ) async {
      final a = RecordingAdapter(200, updateRequiredBody);
      await pump(t, hostApp(dio: dioWith(a), id: identity('android')));
      expect(find.byKey(const Key('app-update-required')), findsOneWidget);

      a.body = '{"message":{"update_required":false}}';
      await t.tap(find.byKey(const Key('app-update-recheck')));
      await settle(t);
      expect(find.text('the app'), findsOneWidget);
    });

    for (final c in <String, RecordingAdapter>{
      'HTTP 500': RecordingAdapter(500, '{"exception":"TypeError"}'),
      'ok:false': RecordingAdapter(
        200,
        '{"message":{"ok":false,"update_required":true}}',
      ),
      'html body': RecordingAdapter(200, '<html>proxy</html>'),
    }.entries) {
      testWidgets('lets the user in on ${c.key}', (t) async {
        await pump(t, hostApp(dio: dioWith(c.value), id: identity('android')));
        expect(find.text('the app'), findsOneWidget);
        expect(find.byKey(const Key('app-update-required')), findsNothing);
      });
    }

    for (final p in ['web']) {
      testWidgets('never blocks $p (no check at all)', (t) async {
        final a = RecordingAdapter(200, updateRequiredBody);
        await pump(t, hostApp(dio: dioWith(a), id: identity(p)));
        expect(find.text('the app'), findsOneWidget);
        expect(a.seen, isEmpty);
      });
    }

    testWidgets('a 426 signal raises the page; ignored on web', (t) async {
      final a = RecordingAdapter(500, '{}');
      await pump(t, hostApp(dio: dioWith(a), id: identity('android')));
      expect(find.text('the app'), findsOneWidget);

      AppUpgradeSignal.instance.report(
        const AppUpgradeRefusal(
          minimumBuild: 130,
          downloadUrl: 'https://erp.example/staff/download/',
          message: 'custom words',
        ),
      );
      await settle(t);
      expect(find.byKey(const Key('app-update-required')), findsOneWidget);
      expect(find.text('custom words'), findsOneWidget);
      expect(find.textContaining('130'), findsOneWidget);
    });

    testWidgets('a 426 signal does not block web', (t) async {
      final a = RecordingAdapter(500, '{}');
      await pump(t, hostApp(dio: dioWith(a), id: identity('web')));
      AppUpgradeSignal.instance.report(
        const AppUpgradeRefusal(minimumBuild: 1, downloadUrl: '', message: ''),
      );
      await settle(t);
      expect(find.text('the app'), findsOneWidget);
    });

    testWidgets('disabled host renders the child and makes no call', (t) async {
      final a = RecordingAdapter(200, updateRequiredBody);
      await pump(
        t,
        hostApp(dio: dioWith(a), id: identity('android'), enabled: false),
      );
      expect(find.text('the app'), findsOneWidget);
      expect(a.seen, isEmpty);
    });

    testWidgets('resume re-checks only after the throttle', (t) async {
      var clock = DateTime(2026, 12, 10, 9);
      final a = RecordingAdapter(200, '{"message":{"update_required":false}}');
      await pump(
        t,
        hostApp(dio: dioWith(a), id: identity('android'), now: () => clock),
      );
      expect(a.seen, hasLength(1));

      t.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await settle(t);
      expect(a.seen, hasLength(1), reason: 'inside 10 minutes');

      clock = clock.add(const Duration(minutes: 11));
      t.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await settle(t);
      expect(a.seen, hasLength(2));
    });

    test('the session interceptor turns a 426 into the signal', () async {
      final dio = Dio(BaseOptions(baseUrl: 'http://localhost'))
        ..httpClientAdapter = RecordingAdapter(
          426,
          '{"minimum_build":140,"download_url":"u","message":"m"}',
        );
      dio.interceptors.add(
        SessionInterceptor(
          MockSessionManager(),
          MockOfflineQueue(),
          '',
          isWebOverride: true,
          sendBuildIdentity: false,
        ),
      );
      await expectLater(dio.get<dynamic>('/api/method/x'), throwsA(anything));
      expect(AppUpgradeSignal.instance.refusal.value?.minimumBuild, 140);
    });
  });

  group('shorebird patch prompt', () {
    testWidgets('downloads then shows a non-blocking restart prompt', (
      t,
    ) async {
      final sb = FakeShorebird([
        ShorebirdPatchStatus.updateAvailable,
        ShorebirdPatchStatus.restartRequired,
      ]);
      var exited = false;
      final a = RecordingAdapter(200, '{"message":{"update_required":false}}');
      await pump(
        t,
        hostApp(
          dio: dioWith(a),
          id: identity('android'),
          shorebird: sb,
          processExit: () => exited = true,
        ),
      );
      expect(sb.downloads, 1);
      expect(find.text('the app'), findsOneWidget);
      expect(find.byKey(const Key('app-patch-ready-banner')), findsOneWidget);

      await t.tap(find.byKey(const Key('app-patch-dismiss')));
      await settle(t);
      expect(find.byKey(const Key('app-patch-ready-banner')), findsNothing);
      expect(exited, isFalse);
    });

    testWidgets('no prompt when up to date or unavailable', (t) async {
      final a = RecordingAdapter(200, '{"message":{"update_required":false}}');
      for (final s in [
        ShorebirdPatchStatus.upToDate,
        ShorebirdPatchStatus.unavailable,
        ShorebirdPatchStatus.unknown,
      ]) {
        final sb = FakeShorebird([s]);
        await pump(
          t,
          hostApp(dio: dioWith(a), id: identity('android'), shorebird: sb),
        );
        expect(sb.downloads, 0);
        expect(find.byKey(const Key('app-patch-ready-banner')), findsNothing);
      }
    });
  });

  group('identity headers', () {
    test(
      'every request carries app, build and platform, never X-Jarz-Build',
      () async {
        final a = RecordingAdapter(200, '{}');
        final dio = dioWith(a)
          ..interceptors.add(
            AppIdentityInterceptor(
              'staff',
              loader: () async => identity('android', build: 107),
            ),
          );
        await dio.get<dynamic>('/api/method/x');
        final h = a.seen.single.headers;
        expect(h[kAppHeader], 'staff');
        expect(h[kAppBuildHeader], '107');
        expect(h[kAppPlatformHeader], 'android');
        expect(h.containsKey(kBuildHeader), isFalse);
      },
    );

    test(
      'a failing identity loader costs the headers, not the request',
      () async {
        final a = RecordingAdapter(200, '{}');
        final dio = dioWith(a)
          ..interceptors.add(
            AppIdentityInterceptor(
              'studio',
              loader: () async => throw StateError('x'),
            ),
          );
        await dio.get<dynamic>('/api/method/x');
        expect(a.seen.single.headers[kAppHeader], 'studio');
        expect(a.seen.single.headers.containsKey(kAppBuildHeader), isFalse);
      },
    );
  });
}
