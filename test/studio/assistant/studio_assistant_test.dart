import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:jarz_pos/src/studio/core/config/studio_config.dart';
import 'package:jarz_pos/src/studio/core/frame/studio_frame.dart';
import 'package:jarz_pos/src/studio/core/l10n/studio_locale.dart';
import 'package:jarz_pos/src/studio/core/network/studio_api.dart';
import 'package:jarz_pos/src/studio/core/offline/kv_store.dart';
import 'package:jarz_pos/src/studio/data/fake/fake_studio_api.dart';
import 'package:jarz_pos/src/studio/features/assistant/data/assistant_lookups.dart';
import 'package:jarz_pos/src/studio/features/assistant/data/assistant_models.dart';
import 'package:jarz_pos/src/studio/features/assistant/data/assistant_repository.dart';
import 'package:jarz_pos/src/studio/features/assistant/state/assistant_notifier.dart';
import 'package:jarz_pos/src/studio/studio_app.dart';

import '../helpers.dart';

class FakeRepo extends StudioAssistantRepository {
  FakeRepo({this.kinds}) : super(null);

  Map<String, bool>? kinds;
  final calls = <String>[];
  Map<String, dynamic> extraBootstrap = {};
  final langs = <String?>[];
  final briefings = <String>[];
  StudioAssistantResult? briefingResult;
  Map<String, dynamic>? lastInterpret;
  Map<String, dynamic>? confirmedDraft;
  StudioAssistantResult Function(String request, Map<String, dynamic> draft)?
  onConfirm;
  List<StudioAssistantResult> next = [];
  List<AssistantThreadSummary> history = [];
  String? discarded;
  List<StudioAssistantResult> threadTurns = [];
  Future<void>? discardGate;
  Future<StudioAssistantResult> Function()? interpretHook;

  @override
  Future<StudioAssistantBootstrap> bootstrap({String? lang}) async {
    langs.add(lang);
    return StudioAssistantBootstrap.fromJson({
      ...extraBootstrap,
      'kinds':
          kinds ??
          {
            'idea': true,
            'task': true,
            'task_done': true,
            'shoot': true,
            'shot_note': true,
            'comment': true,
            'reference': true,
            'ask': true,
            'briefing': true,
          },
      'today': '2026-12-04',
      'me': {'key': 'abdelrahman', 'name': 'Abdelrahman', 'role': 'Founder'},
      'people': [
        {'key': 'abdelrahman', 'name': 'Abdelrahman'},
        {'key': 'kareem', 'name': 'Kareem'},
      ],
      'flavours': [
        {'id': 'mango', 'name': 'Mango'},
      ],
    });
  }

  @override
  Future<StudioAssistantResult> interpret({
    String? text,
    String? audioData,
    String? audioMime,
    List<AssistantPhoto> photos = const [],
    String? kind,
    String? thread,
    String? followUpOf,
    String? lang,
  }) async {
    calls.add('interpret');
    langs.add(lang);
    lastInterpret = {
      'text': text,
      'audio': audioData,
      'photos': photos.length,
      'kind': kind,
      'thread': thread,
      'follow_up_of': followUpOf,
    };
    if (interpretHook != null) return interpretHook!();
    final r = next.removeAt(0);
    return r;
  }

  @override
  Future<StudioAssistantResult> briefing({
    String? date,
    String? kind,
    String? lang,
  }) async {
    briefings.add('${kind ?? 'day'}/$lang');
    return briefingResult ??
        StudioAssistantResult.fromJson({'kind': 'briefing', 'say': 'x'});
  }

  @override
  Future<StudioAssistantResult> confirm(
    String request,
    Map<String, dynamic> draft,
  ) async {
    calls.add('confirm');
    confirmedDraft = draft;
    return onConfirm!(request, draft);
  }

  @override
  Future<StudioAssistantResult> discard(String request) async {
    calls.add('discard');
    await discardGate;
    discarded = request;
    return StudioAssistantResult.fromJson({
      'request': request,
      'status': 'Discarded',
    });
  }

  @override
  Future<AssistantThreadPage> threads({
    int limit = 30,
    int start = 0,
    String search = '',
  }) async => AssistantThreadPage(threads: history);

  @override
  Future<AssistantThreadDetail> getThread(String thread) async =>
      AssistantThreadDetail(thread: thread, turns: threadTurns);
}

class FakeUploader implements AssistantImageUploader {
  final order = <String>[];
  bool fail = false;
  @override
  Future<String> upload(Uint8List bytes, String mime) async {
    order.add('upload');
    if (fail) throw StateError('x');
    return 'MED-1';
  }
}

class FakeLookups extends AssistantLookups {
  const FakeLookups();
  @override
  Future<List<AssistantChoice>> pieces({String? q}) async => const [
    AssistantChoice(
      'P-1',
      'Mango reel',
      'idea',
      'P-1-v2',
      '2026-12-04T11:00:00+02:00',
    ),
  ];
  @override
  Future<List<AssistantChoice>> shoots() async => const [
    AssistantChoice('S-1', 'Saturday shoot'),
  ];
  @override
  Future<List<AssistantChoice>> shots(String shootId) async => const [
    AssistantChoice('SH-1', 'Hero pour', null, 'Saturday shoot'),
  ];
  @override
  Future<List<AssistantChoice>> openTasks() async => const [
    AssistantChoice('T-1', 'Edit the reel'),
  ];
}

StudioAssistantResult action(
  String request,
  String kind,
  Map<String, dynamic> draft, {
  String status = 'Draft',
  List<String> warnings = const [],
  String? askBack,
  String? say,
}) => StudioAssistantResult.fromJson({
  'request': request,
  'kind': kind,
  'status': status,
  'draft': draft,
  'warnings': warnings,
  'ask_back': askBack,
  'say': say ?? 'جهزت',
  'thread': 'AST-T1',
  'batch': request,
});

ProviderContainer? _c;
final photo = AssistantPhoto(bytes: Uint8List.fromList([1, 2, 3]));

ProviderContainer container(WidgetTester t) =>
    ProviderScope.containerOf(t.element(find.byType(StudioApp)));

Future<void> pumpAssistant(
  WidgetTester tester,
  FakeRepo repo, {
  FakeUploader? uploader,
  String role = 'founder',
  String locale = 'en',
  List<Override> extraOverrides = const [],
}) async {
  usePhone(tester);
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        studioFakeProvider.overrideWithValue(true),
        studioFrameOverrideProvider.overrideWithValue(false),
        studioApiProvider.overrideWithValue(
          FakeStudioApi(role: role, delay: Duration.zero, serverLang: 'en'),
        ),
        studioKvStoreProvider.overrideWithValue(
          MemoryKvStore({'studio.lang.device': locale}),
        ),
        studioFakeRoleProvider.overrideWithValue(role),
        studioLocaleProvider.overrideWith((ref) => Locale(locale)),
        studioAssistantRepositoryProvider.overrideWithValue(repo),
        assistantLookupsProvider.overrideWithValue(const FakeLookups()),
        ...extraOverrides,
        if (uploader != null)
          assistantImageUploaderProvider.overrideWithValue(uploader),
      ],
      child: const StudioApp(),
    ),
  );
  await tester.pumpAndSettle();
  _c = container(tester);
  await goTo(tester, _c!, '/assistant');
}

StudioAssistantNotifier notifier() =>
    _c!.read(studioAssistantProvider.notifier);
StudioAssistantState st() => _c!.read(studioAssistantProvider);

void main() {
  group('models', () {
    test('bootstrap parses missing keys', () {
      final b = StudioAssistantBootstrap.fromJson({});
      expect(b.kinds, isEmpty);
      expect(b.allowedKinds, isEmpty);
      expect(b.people, isEmpty);
      expect(b.maxPhotos, 4);
      expect(b.maxAudioSeconds, 120);
      expect(b.briefingAllowed, isFalse);
    });

    test('result parses missing keys and posted', () {
      final r = StudioAssistantResult.fromJson({});
      expect(r.request, '');
      expect(r.draft, isNull);
      expect(r.warnings, isEmpty);
      expect(r.posted, isEmpty);
      expect(r.hasImage, isFalse);
      final p = StudioAssistantResult.fromJson({
        'request': 'R',
        'status': 'Failed',
        'image_count': 2,
        'posted': [
          {'endpoint': 'today.task_create', 'id': 'T', 'label': 'x'},
        ],
      });
      expect(p.posted.single.label, 'x');
      expect(p.hasImage, isTrue);
      expect(p.isFailed, isTrue);
    });

    test('allowedKinds keeps only what the server turned on', () {
      final b = StudioAssistantBootstrap.fromJson({
        'kinds': {'task_done': true, 'comment': true, 'idea': false},
      });
      expect(b.allowedKinds, ['task_done', 'comment']);
    });
  });

  group('notifier', () {
    testWidgets('send with thread and photos, then confirm and discard', (
      tester,
    ) async {
      final repo = FakeRepo();
      await pumpAssistant(tester, repo);
      repo.next = [
        action('R1', 'idea', {'title': 'Mango reel', 'flavour_ids': []}),
      ];
      notifier().addPhotos([photo, photo]);
      await notifier().sendText('make an idea');
      await tester.pump();
      expect(repo.lastInterpret!['photos'], 2);
      expect(repo.lastInterpret!['thread'], isNull);
      expect(st().threadId, 'AST-T1');
      expect(st().attachments, isEmpty);

      repo.next = [
        action('R2', 'idea', {'title': 'b'}),
      ];
      await notifier().sendText('another');
      expect(repo.lastInterpret!['thread'], 'AST-T1');

      repo.onConfirm = (req, d) => StudioAssistantResult.fromJson({
        'request': req,
        'kind': 'idea',
        'status': 'Confirmed',
        'draft': d,
        'result_doctype': 'Studio Idea',
        'result_name': 'IDEA-1',
      });
      await notifier().confirm('R1');
      expect(notifier().card('R1')!.status, AssistantCardStatus.confirmed);
      await notifier().discard('R2');
      expect(repo.discarded, 'R2');
      expect(notifier().card('R2')!.status, AssistantCardStatus.discarded);
    });

    testWidgets('a Failed confirm keeps the draft and the server message', (
      tester,
    ) async {
      final repo = FakeRepo();
      await pumpAssistant(tester, repo);
      repo.next = [
        action('R1', 'comment', {'piece_id': 'P-1', 'body': 'slow'}),
      ];
      await notifier().sendText('comment');
      repo.onConfirm = (req, d) => StudioAssistantResult.fromJson({
        'request': req,
        'kind': 'comment',
        'status': 'Failed',
        'draft': d,
        'error': 'اختار البيس.',
      });
      await notifier().confirm('R1');
      await tester.pump();
      final c = notifier().card('R1')!;
      expect(c.status, AssistantCardStatus.draft);
      expect(c.error, 'اختار البيس.');
      expect(find.text('اختار البيس.'), findsOneWidget);
      expect(find.text('Try again'), findsOneWidget);
    });

    testWidgets('reference uploads the screenshot BEFORE confirm', (
      tester,
    ) async {
      final repo = FakeRepo();
      final up = FakeUploader();
      await pumpAssistant(tester, repo, uploader: up);
      repo.next = [
        action('R1', 'reference', {
          'title': 'Ref',
          'has_screenshot': true,
          'image_media_id': null,
        }),
      ];
      notifier().addPhotos([photo]);
      await notifier().sendText('save this');
      repo.onConfirm = (req, d) {
        // The upload already happened and its id is in the draft.
        expect(up.order, ['upload']);
        return StudioAssistantResult.fromJson({
          'request': req,
          'kind': 'reference',
          'status': 'Confirmed',
          'draft': d,
          'result_doctype': 'Studio Reference',
          'result_name': 'REF-1',
        });
      };
      await notifier().confirm('R1');
      expect(repo.confirmedDraft!['image_media_id'], 'MED-1');
      expect(notifier().card('R1')!.status, AssistantCardStatus.confirmed);
    });

    testWidgets('a failed screenshot upload never reaches confirm', (
      tester,
    ) async {
      final repo = FakeRepo();
      final up = FakeUploader()..fail = true;
      await pumpAssistant(tester, repo, uploader: up);
      repo.next = [
        action('R1', 'reference', {'title': 'Ref', 'has_screenshot': true}),
      ];
      notifier().addPhotos([photo]);
      await notifier().sendText('save this');
      await notifier().confirm('R1');
      expect(repo.calls, isNot(contains('confirm')));
      expect(notifier().card('R1')!.error, AssistantLocalError.uploadFailed);
    });

    testWidgets('a follow-up reply replaces the card it answers', (
      tester,
    ) async {
      final repo = FakeRepo();
      await pumpAssistant(tester, repo);
      repo.next = [
        action('R1', 'comment', {'body': 'x'}, askBack: 'أنهي بيس؟'),
      ];
      await notifier().sendText('comment');
      repo.next = [
        action('R1', 'comment', {'piece_id': 'P-1', 'body': 'x'}),
      ];
      await notifier().sendFollowUp('R1', 'mango reel');
      expect(repo.lastInterpret!['follow_up_of'], 'R1');
      expect(notifier().card('R1')!.draft!['piece_id'], 'P-1');
      expect(st().turns.length, 1);
    });
  });

  group('screen', () {
    testWidgets('mode sheet lists only the allowed kinds', (tester) async {
      final repo = FakeRepo(
        kinds: {'task_done': true, 'comment': true, 'ask': true},
      );
      await pumpAssistant(tester, repo);
      expect(find.byKey(const ValueKey('assistant-empty')), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('assistant-mode-pill')));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('mode-auto')), findsOneWidget);
      expect(find.byKey(const ValueKey('mode-task_done')), findsOneWidget);
      expect(find.byKey(const ValueKey('mode-comment')), findsOneWidget);
      expect(find.byKey(const ValueKey('mode-ask')), findsOneWidget);
      expect(find.byKey(const ValueKey('mode-task')), findsNothing);
      expect(find.byKey(const ValueKey('mode-shoot')), findsNothing);
      expect(find.byKey(const ValueKey('mode-idea')), findsNothing);
      expect(find.byKey(const ValueKey('mode-briefing')), findsNothing);
      await tester.tap(find.byKey(const ValueKey('mode-comment')));
      await tester.pumpAndSettle();
      expect(st().selectedKind, 'comment');
    });

    testWidgets('a task draft from a list, edit and confirm', (tester) async {
      final repo = FakeRepo();
      await pumpAssistant(tester, repo);
      repo.next = [
        action('R1', 'task', {
          'tasks': [
            for (var i = 1; i <= 3; i++)
              {'text': 'Task $i', 'assignee': 'kareem', 'due': '2026-12-05'},
          ],
        }),
      ];
      await tester.enterText(
        find.byKey(const ValueKey('assistant-field')),
        '1\n2\n3',
      );
      await tester.pump();
      await tester.tap(find.byKey(const ValueKey('assistant-send')));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('task-2')), findsOneWidget);
      await tester.enterText(
        find.byKey(const ValueKey('task-0-text')),
        'Edited task',
      );
      await tester.pump();
      expect(
        (st().turns.last.cards.single.draft!['tasks'] as List)[0]['text'],
        'Edited task',
      );
      repo.onConfirm = (req, d) => StudioAssistantResult.fromJson({
        'request': req,
        'kind': 'task',
        'status': 'Confirmed',
        'draft': d,
        'result_doctype': 'Studio Task',
        'result_name': 'T-9',
      });
      await tester.drag(
        find.byKey(const ValueKey('assistant-list')),
        const Offset(0, -2000),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('draft-confirm')));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('done-R1')), findsOneWidget);
      expect(find.byKey(const ValueKey('done-open')), findsOneWidget);
    });

    testWidgets('posted steps hide Discard', (tester) async {
      final repo = FakeRepo();
      await pumpAssistant(tester, repo);
      repo.next = [
        StudioAssistantResult.fromJson({
          'request': 'R1',
          'kind': 'task',
          'status': 'Failed',
          'error': 'boom',
          'thread': 'T',
          'draft': {
            'tasks': [
              {'text': 'A'},
              {'text': 'B'},
            ],
          },
          'posted': [
            {'endpoint': 'today.task_create', 'id': 'T-1', 'label': 'A'},
          ],
        }),
      ];
      await notifier().sendText('x');
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('draft-posted')), findsOneWidget);
      expect(find.byKey(const ValueKey('draft-discard')), findsNothing);
      expect(find.text('boom'), findsOneWidget);
    });

    testWidgets('shoot draft shows its shots', (tester) async {
      final repo = FakeRepo();
      await pumpAssistant(tester, repo);
      repo.next = [
        action('R1', 'shoot', {
          'title': 'Saturday',
          'shoot_date': '2026-12-05',
          'shots': [
            {'what': 'Pour'},
            {'what': 'Spoon', 'len_s': 3.0},
          ],
        }),
      ];
      await notifier().sendText('shoot');
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('shot-1')), findsOneWidget);
    });

    testWidgets('Arabic and RTL render the screen', (tester) async {
      final repo = FakeRepo();
      await pumpAssistant(tester, repo, locale: 'ar');
      expect(find.text('المساعد'), findsWidgets);
      expect(tester.takeException(), isNull);
    });
  });

  group('entry points', () {
    testWidgets('More has Assistant and Today has the mic icon', (
      tester,
    ) async {
      final repo = FakeRepo();
      usePhone(tester);
      final c = await pumpStudio(tester);
      await goTo(tester, c, '/today');
      expect(find.byKey(const ValueKey('today-assistant')), findsOneWidget);
      await goTo(tester, c, '/more');
      expect(find.byKey(const ValueKey('more-assistant')), findsOneWidget);
      expect(repo.calls, isEmpty);
    });
  });
}
