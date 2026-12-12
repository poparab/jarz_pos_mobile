import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/network/studio_api.dart';
import '../../../data/models/studio_enums.dart';
import '../../../data/models/studio_models.dart';
import '../../../data/paging.dart';

class IdeasRepository {
  IdeasRepository(this._api);
  final StudioApi _api;

  Future<StudioIdeaPage> list({
    String? status,
    String? source,
    bool? mine,
    String? after,
  }) =>
      _api.ideasList(status: status, source: source, mine: mine, after: after);

  Future<StudioIdea> get(String id) => _api.ideasGet(ideaId: id);

  Future<StudioIdea> propose({
    required String title,
    String? titleAr,
    String? hook,
    String? format,
    String? angle,
    String? sourceReferenceId,
    List<String>? flavourIds,
    String? requestId,
  }) => _api.ideasPropose(
    title: title,
    titleAr: titleAr,
    hook: hook,
    format: format,
    angle: angle,
    sourceReferenceId: sourceReferenceId,
    flavourIds: flavourIds,
    requestId: requestId,
  );

  Future<StudioIdea> update(
    String id,
    Map<String, dynamic> fields, {
    String? baseModified,
  }) =>
      _api.ideasUpdate(ideaId: id, fields: fields, baseModified: baseModified);

  /// [use] is the wire value of the piece's use (`Feed only`, `Paid only` ...).
  /// The server takes it as optional now and will require it: a kept idea
  /// becomes a piece, and a piece has a use from creation. The typed call has
  /// no `use` parameter yet, so with one the raw call is made.
  Future<IdeaKeepResult> keep(
    String id, {
    String? assignee,
    String? use,
    String? requestId,
  }) async {
    if (use == null) {
      return _api.ideasKeep(
        ideaId: id,
        assignee: assignee,
        requestId: requestId,
      );
    }
    final d = await _api.call(
      'jarz_social.api.studio.ideas.keep',
      params: {
        'idea_id': id,
        if (assignee != null) 'assignee': assignee,
        'use': use,
        'request_id': requestId ?? newRequestId(),
      },
    );
    return IdeaKeepResult.fromJson(Map<String, dynamic>.from(d as Map));
  }

  Future<StudioIdea> drop(String id, String reason, {String? requestId}) =>
      _api.ideasDrop(ideaId: id, reason: reason, requestId: requestId);
}

final ideasRepositoryProvider = Provider<IdeasRepository>(
  (ref) => IdeasRepository(ref.watch(studioApiProvider)),
);

/// `Open` (default), `Kept`, `Dropped` or null for all.
final ideasStatusFilterProvider = StateProvider<String?>((ref) => 'Open');

final ideasProvider =
    AsyncNotifierProvider<IdeasNotifier, PagedState<StudioIdea>>(
      IdeasNotifier.new,
    );

class IdeasNotifier extends PagedNotifier<StudioIdea> {
  IdeasRepository get _repo => ref.read(ideasRepositoryProvider);

  @override
  Future<StudioIdeaPage> fetchPage(String? after) =>
      _repo.list(status: ref.watch(ideasStatusFilterProvider), after: after);

  StudioIdea? _parse(Object? j) => j == null
      ? null
      : StudioIdea.fromJson(Map<String, dynamic>.from(j as Map));

  /// Keep: the idea shows as kept at once. Returns the piece it became (null when it
  /// was already kept).
  Future<PieceSummary?> keep(
    String id, {
    String? assignee,
    String? use,
    String? requestId,
  }) async {
    final r = await mutate<IdeaKeepResult>(
      match: (i) => i.id == id,
      optimistic: (i) => i.copyWith(status: IdeaStatus.kept, actions: const []),
      call: () =>
          _repo.keep(id, assignee: assignee, use: use, requestId: requestId),
      toItem: (r) => r.idea,
      fromCurrent: _parse,
    );
    return r?.piece;
  }

  Future<void> drop(String id, String reason, {String? requestId}) async {
    await mutate<StudioIdea>(
      match: (i) => i.id == id,
      optimistic: (i) => i.copyWith(
        status: IdeaStatus.dropped,
        dropReason: reason,
        actions: const [],
      ),
      call: () => _repo.drop(id, reason, requestId: requestId),
      toItem: (i) => i,
      fromCurrent: _parse,
    );
  }

  /// Adds a new idea at the top of the list.
  Future<StudioIdea> propose({
    required String title,
    String? titleAr,
    String? hook,
    String? requestId,
  }) async {
    final idea = await _repo.propose(
      title: title,
      titleAr: titleAr,
      hook: hook,
      requestId: requestId,
    );
    final cur = state.valueOrNull;
    if (cur != null) {
      state = AsyncData(
        PagedState(items: [idea, ...cur.items], next: cur.next),
      );
    }
    return idea;
  }
}

/// The ideas the signed-in person raised, every status (`mine=true`,
/// `status=all`). Refreshed by every idea write (`write_refresh.dart`).
final myIdeasProvider =
    AsyncNotifierProvider<MyIdeasNotifier, PagedState<StudioIdea>>(
      MyIdeasNotifier.new,
    );

class MyIdeasNotifier extends PagedNotifier<StudioIdea> {
  @override
  Future<StudioIdeaPage> fetchPage(String? after) => ref
      .read(ideasRepositoryProvider)
      .list(status: 'all', mine: true, after: after);
}

final ideaProvider = FutureProvider.autoDispose.family<StudioIdea, String>(
  (ref, id) => ref.watch(ideasRepositoryProvider).get(id),
);
