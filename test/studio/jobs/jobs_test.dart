import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:jarz_pos/src/studio/core/config/studio_config.dart';
import 'package:jarz_pos/src/studio/core/frame/studio_frame.dart';
import 'package:jarz_pos/src/studio/core/l10n/studio_locale.dart';
import 'package:jarz_pos/src/studio/core/network/studio_api.dart';
import 'package:jarz_pos/src/studio/core/offline/kv_store.dart';
import 'package:jarz_pos/src/studio/data/fake/fake_studio_api.dart';
import 'package:jarz_pos/src/studio/data/fake/studio_fixtures.g.dart';
import 'package:jarz_pos/src/studio/features/inbox/state/inbox_state.dart';
import 'package:jarz_pos/src/studio/studio_app.dart';

import '../helpers.dart';

const _run = 'JOB-00014';

Future<(ProviderContainer, FakeStudioApi)> _pump(
  WidgetTester tester, {
  String role = 'founder',
  String locale = 'en',
  DateTime? now,
  double width = 1536,
  bool restore = false,
}) async {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = Size(width, 900);
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  final fixtures = {...studioFixtures};
  // The apply of the label job: 1 change made.
  final apply = jsonDecode(fixtures['jobs.apply']!) as Map<String, dynamic>;
  fixtures['jobs.apply'] = jsonEncode({
    ...apply,
    'run_id': 'JOB-00015',
    'job': 'label_angle_hook',
    'apply_policy': 'founder',
    'item_count': 1,
    'preview_run': _run,
    'counts': {'rows': 3, 'changed': 1, 'unchanged': 1, 'errors': 1},
  });
  if (restore) {
    final runs = jsonDecode(fixtures['jobs.runs']!) as Map<String, dynamic>;
    final base = Map<String, dynamic>.from((runs['items'] as List).first);
    fixtures['jobs.runs'] = jsonEncode({
      ...runs,
      'items': [
        {
          ...base,
          'run_id': 'JOB-00020',
          'job': 'restore_archived',
          'job_title': 'Restore from archive',
          'at': '2026-12-12T10:30:00+02:00',
          'params': {},
          'counts': {'rows': 2},
          'item_count': 2,
          'items': [
            {
              'piece_id': 'PC-00501',
              'title': 'The Sunday tray',
              'format': 'Reel',
              'stage': 'Archived',
              'use_was': 'Organic',
              'use': 'Paid only',
              'archived': true,
              'verdict': 'RUN',
              'thumb': 'https://example.test/thumb.jpg',
              'changes': [
                {
                  'field': 'archived',
                  'label': 'Archived',
                  'was': 'yes',
                  'now': 'no',
                },
                {
                  'field': 'use',
                  'label': 'Use',
                  'was': null,
                  'now': 'Paid only',
                },
              ],
            },
            {
              'piece_id': 'PC-00502',
              'title': 'Two jars at the door',
              'angle': 'The cost decision',
              'hook': 'The number',
            },
          ],
        },
        ...(runs['items'] as List),
      ],
    });
  }
  final api = FakeStudioApi(
    role: role,
    delay: Duration.zero,
    serverLang: 'en',
    jobsWaiting: true,
    fixtures: fixtures,
  );
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        studioFakeProvider.overrideWithValue(true),
        studioApiProvider.overrideWithValue(api),
        studioKvStoreProvider.overrideWithValue(
          MemoryKvStore({'studio.lang.device': locale}),
        ),
        studioNowProvider.overrideWithValue(
          () => now ?? DateTime(2026, 12, 12, 11),
        ),
        studioFakeRoleProvider.overrideWithValue(role),
        studioLocaleProvider.overrideWith((ref) => Locale(locale)),
        studioFrameOverrideProvider.overrideWithValue(false),
      ],
      child: const StudioApp(),
    ),
  );
  await tester.pumpAndSettle();
  final c = ProviderScope.containerOf(tester.element(find.byType(StudioApp)));
  return (c, api);
}

void main() {
  for (final width in [1536.0, 390.0]) {
    group('Jobs at $width', () {
      testWidgets('founder sees Apply on a waiting preview', (tester) async {
        final (c, _) = await _pump(tester, width: width);
        await goTo(tester, c, '/more/jobs/$_run');
        expect(find.byKey(const ValueKey('job-apply')), findsOneWidget);
        // The item: id, title, before -> after, evidence; the expiry line.
        expect(find.textContaining('Why one jar costs'), findsOneWidget);
        expect(find.text('Angle: — → The cost decision'), findsOneWidget);
        expect(find.text('Hook: — → The number'), findsOneWidget);
        expect(find.textContaining('Priced against'), findsOneWidget);
        expect(find.text('Usable until 12:00'), findsOneWidget);
        // The row the preview refused is listed apart.
        expect(find.text("Won't be applied"), findsOneWidget);
        expect(find.text('PC-09999'), findsOneWidget);
      });

      testWidgets('lead does not get Apply', (tester) async {
        final (c, _) = await _pump(tester, role: 'lead', width: width);
        await goTo(tester, c, '/more/jobs/$_run');
        expect(find.byKey(const ValueKey('job-status')), findsOneWidget);
        expect(find.byKey(const ValueKey('job-apply')), findsNothing);
        expect(find.text('Only the founder applies a job.'), findsOneWidget);
      });

      testWidgets('the waiting group sits on top', (tester) async {
        final (c, _) = await _pump(tester, width: width);
        await goTo(tester, c, '/more/jobs');
        expect(find.text('Waiting for your OK'), findsOneWidget);
        final waiting = tester.getTopLeft(
          find.byKey(const ValueKey('jobs-waiting')),
        );
        final recent = tester.getTopLeft(
          find.byKey(const ValueKey('jobs-recent')),
        );
        expect(waiting.dy, lessThan(recent.dy));
        // The pending preview is in the top group only.
        expect(
          find.descendant(
            of: find.byKey(const ValueKey('jobs-waiting')),
            matching: find.byKey(const ValueKey('job-run-$_run')),
          ),
          findsOneWidget,
        );
        // A bot-policy preview is not waiting on the founder.
        expect(
          find.descendant(
            of: find.byKey(const ValueKey('jobs-waiting')),
            matching: find.byKey(const ValueKey('job-run-JOB-00012')),
          ),
          findsNothing,
        );
      });

      testWidgets('an expired preview cannot be applied', (tester) async {
        final (c, _) = await _pump(
          tester,
          now: DateTime(2026, 12, 12, 13),
          width: width,
        );
        await goTo(tester, c, '/more/jobs');
        expect(find.text('Waiting for your OK'), findsNothing);
        await goTo(tester, c, '/more/jobs/$_run');
        expect(find.byKey(const ValueKey('job-apply')), findsNothing);
        expect(
          find.text('This preview expired. Ask Claude to run it again.'),
          findsOneWidget,
        );
        expect(find.text('Expired at 12:00'), findsOneWidget);
      });

      testWidgets('the server refusing an expired preview says so', (
        tester,
      ) async {
        final (c, api) = await _pump(tester, width: width);
        await goTo(tester, c, '/more/jobs/$_run');
        api.failNext(
          'jobs.apply',
          'VALIDATION',
          message: 'expired',
          field: 'preview_run_id',
        );
        await tester.tap(find.byKey(const ValueKey('job-apply')));
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const ValueKey('jobs-confirm-apply')));
        await tester.pumpAndSettle();
        expect(
          find.text('This preview expired. Ask Claude to run it again.'),
          findsOneWidget,
        );
        expect(find.byKey(const ValueKey('job-result')), findsNothing);
      });

      testWidgets('apply confirms, sends the preview and shows the result', (
        tester,
      ) async {
        final (c, api) = await _pump(tester, width: width);
        await goTo(tester, c, '/more/jobs/$_run');
        await tester.tap(find.byKey(const ValueKey('job-apply')));
        await tester.pumpAndSettle();
        expect(find.text('Apply 1 change?'), findsOneWidget);
        // Cancel changes nothing.
        await tester.tap(find.byKey(const ValueKey('jobs-confirm-cancel')));
        await tester.pumpAndSettle();
        expect(api.calls.where((k) => k == 'jobs.apply'), isEmpty);
        await tester.tap(find.byKey(const ValueKey('job-apply')));
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const ValueKey('jobs-confirm-apply')));
        await tester.pumpAndSettle();
        final call = api.callLog.lastWhere((e) => e.key == 'jobs.apply');
        expect(call.params['job'], 'label_angle_hook');
        expect(call.params['preview_run_id'], _run);
        expect(call.params['params'], isNotNull);
        expect(find.byKey(const ValueKey('job-result')), findsOneWidget);
        expect(find.text('Applied: 1 change made.'), findsWidgets);
      });
    });
  }

  for (final width in [1536.0, 390.0]) {
    testWidgets('restore_archived items at $width', (tester) async {
      final (c, _) = await _pump(tester, width: width, restore: true);
      await goTo(tester, c, '/more/jobs/JOB-00020');
      expect(find.text('Restore from archive'), findsWidgets);
      // changes: one line each, a missing was shows the dash.
      expect(find.text('PC-00501  The Sunday tray'), findsOneWidget);
      expect(find.text('Archived: yes → no'), findsOneWidget);
      expect(find.text('Use: — → Paid only'), findsOneWidget);
      // The other item fields are not turned into lines.
      expect(find.textContaining('Reel'), findsNothing);
      // The thumbnail is 56 px; an item without one has none.
      final thumb = find.byKey(const ValueKey('job-thumb-PC-00501'));
      expect(thumb, findsOneWidget);
      expect(tester.getSize(thumb).width, 56);
      expect(find.byKey(const ValueKey('job-thumb-PC-00502')), findsNothing);
      // Without changes the angle/hook rendering stays.
      expect(find.text('angle: — → The cost decision'), findsOneWidget);
      expect(find.text('hook: — → The number'), findsOneWidget);
      expect(find.text('Apply 2 changes?'), findsNothing);
      await tester.tap(find.byKey(const ValueKey('job-apply')));
      await tester.pumpAndSettle();
      expect(find.text('Apply 2 changes?'), findsOneWidget);
    });
  }

  testWidgets('restore_archived name in Arabic', (tester) async {
    final (c, _) = await _pump(tester, locale: 'ar', restore: true);
    await goTo(tester, c, '/more/jobs/JOB-00020');
    expect(find.text('رجوع من الأرشيف'), findsWidgets);
  });

  testWidgets('phone: the list opens a page', (tester) async {
    final (c, _) = await _pump(tester, width: 390);
    await goTo(tester, c, '/more/jobs');
    expect(find.byKey(const ValueKey('job-panel')), findsNothing);
    await tester.tap(find.byKey(const ValueKey('job-run-$_run')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('job-panel')), findsOneWidget);
  });

  testWidgets('wide: the list stays with the side panel', (tester) async {
    final (c, _) = await _pump(tester);
    await goTo(tester, c, '/more/jobs');
    await tester.tap(find.byKey(const ValueKey('job-run-$_run')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('jobs-list')), findsOneWidget);
    expect(find.byKey(const ValueKey('job-panel')), findsOneWidget);
  });

  testWidgets('Today says 1 job is waiting for the founder', (tester) async {
    final (c, _) = await _pump(tester);
    await goTo(tester, c, '/today');
    expect(find.text('1 job waiting for your OK'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('today-jobs-waiting')));
    await tester.pumpAndSettle();
    expect(currentLocation(c), '/more/jobs');
  });

  testWidgets('Today has no such line for the lead or when expired', (
    tester,
  ) async {
    final (c, _) = await _pump(tester, role: 'lead');
    await goTo(tester, c, '/today');
    expect(find.byKey(const ValueKey('today-jobs-waiting')), findsNothing);
  });

  testWidgets('Today line hides once the preview expires', (tester) async {
    final (c, _) = await _pump(tester, now: DateTime(2026, 12, 12, 13));
    await goTo(tester, c, '/today');
    expect(find.byKey(const ValueKey('today-jobs-waiting')), findsNothing);
  });

  testWidgets('Arabic', (tester) async {
    final (c, _) = await _pump(tester, locale: 'ar');
    await goTo(tester, c, '/more/jobs/$_run');
    expect(find.text('مستنية موافقتك'), findsOneWidget);
    expect(find.text('طبّق'), findsOneWidget);
  });

  testWidgets('More lists Jobs for founder and lead only', (tester) async {
    for (final role in ['founder', 'lead', 'creator']) {
      final (c, _) = await _pump(tester, role: role);
      await goTo(tester, c, '/more');
      expect(
        find.byKey(const ValueKey('more-jobs')),
        role == 'creator' ? findsNothing : findsOneWidget,
        reason: role,
      );
      if (role == 'creator') {
        await goTo(tester, c, '/more/jobs');
        expect(currentLocation(c), '/today');
      }
      await tester.pumpWidget(const SizedBox());
    }
  });
}
