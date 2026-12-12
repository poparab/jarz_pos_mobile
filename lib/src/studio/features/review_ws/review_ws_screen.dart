import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/roles/studio_role.dart';
import '../../core/theme/studio_tokens.dart';
import '../../data/models/studio_enums.dart';
import '../../data/models/studio_models.dart';
import '../../shared/media/studio_pager.dart';
import '../../shared/person_text.dart';
import '../../shared/studio_async_view.dart';
import '../../shared/studio_toast.dart';
import '../inbox/presentation/inbox_strings.dart';
import '../inbox/presentation/ui_helpers.dart';
import '../pieces/data/pieces_repository.dart';
import '../review/data/review_repository.dart';
import '../review/presentation/review_helpers.dart';
import '../review/presentation/review_sheets.dart';
import '../review/presentation/version_sections.dart';
import '../review/review_strings.dart';
import '../review/state/action_outcome.dart';
import '../session/state/studio_session_notifier.dart';
import 'review_ws_creative.dart';
import 'review_ws_data.dart';
import 'review_ws_decision.dart';
import 'review_ws_other.dart';
import 'review_ws_queue.dart';
import 'review_ws_strings.dart';

/// The address of a Review item: `/review?queue=approve&item=<id>` on a wide
/// window (the workspace swaps the item in place) and `/review/v/<id>` (or
/// `d`, `i`, `a`) as a full page on a phone. [args] carry the filters so the
/// neighbours match the list.
String reviewLocation(
  ReviewQueueKey queue, {
  String? item,
  ReviewKind kind = ReviewKind.version,
  ReviewQueueArgs? args,
  bool page = false,
}) {
  final q = <String, String>{
    'queue': queue.wire,
    if (!page && item != null) 'item': item,
    if (args?.sort != null) 'sort': args!.sort!,
    if (args?.parked ?? false) 'parked': '1',
    if (args?.ratedByMe ?? false) 'mine': '1',
  };
  final path = page && item != null
      ? '/review/${switch (kind) {
          ReviewKind.decision => 'd',
          ReviewKind.idea => 'i',
          ReviewKind.asset => 'a',
          _ => 'v',
        }}/$item'
      : '/review';
  return Uri(path: path, queryParameters: q).toString();
}

/// Review (restructure C, spec 3.2): one workspace for what waits on a person.
///
/// 1440 px and up: queue (360) | creative | decision (400). 1024 to 1439: the
/// creative and the decision column, the queue in a drawer. Under 1024: the
/// queue list, then a full page per item with a sticky Approve / Send back bar.
class ReviewWorkspace extends ConsumerStatefulWidget {
  const ReviewWorkspace({
    super.key,
    this.queue,
    this.itemId,
    this.kind = ReviewKind.version,
    this.sort,
    this.parked = false,
    this.ratedByMe = false,
    this.page = false,
  });

  final ReviewQueueKey? queue;
  final String? itemId;
  final ReviewKind kind;
  final String? sort;
  final bool parked;
  final bool ratedByMe;

  /// The route was a full-page one (`/review/v/:id`): on a phone it is the
  /// item page, on a wide window the same workspace.
  final bool page;

  @override
  ConsumerState<ReviewWorkspace> createState() => _ReviewWorkspaceState();
}

enum _Layout { three, two, phone }

class _ReviewWorkspaceState extends ConsumerState<ReviewWorkspace> {
  final _focus = FocusNode(debugLabel: 'review-workspace');
  final _comment = FocusNode(debugLabel: 'review-comment');
  final _rateKey = GlobalKey<RatePaneState>();
  final _scaffoldKey = GlobalKey<ScaffoldState>();

  LangMode _mode = LangMode.both;
  int _slide = 0;
  bool _playing = false;
  bool _busy = false;
  late String? _sort = widget.sort;
  late bool _parked = widget.parked;
  late bool _mine = widget.ratedByMe;

  /// Rows handled in this visit, newest last: what "Previous" returns to in
  /// Rate mode.
  final _trail = <String>[];

  ReviewItemData? _data;
  ReviewRow? _row;

  @override
  void dispose() {
    _focus.dispose();
    _comment.dispose();
    super.dispose();
  }

  @override
  void didUpdateWidget(ReviewWorkspace old) {
    super.didUpdateWidget(old);
    if (old.itemId != widget.itemId) {
      _slide = 0;
      _playing = false;
    }
    if (old.queue != widget.queue) {
      _trail.clear();
      _sort = widget.sort;
      _parked = widget.parked;
      _mine = widget.ratedByMe;
    }
  }

  // ------------------------------------------------------------- derived

  bool get _isFounder =>
      ref.read(studioSessionProvider).valueOrNull?.primaryRole ==
      StudioRole.founder;

  List<ReviewQueueKey> get _queues => _isFounder
      ? const [
          ReviewQueueKey.approve,
          ReviewQueueKey.decisions,
          ReviewQueueKey.ideas,
          ReviewQueueKey.rate,
        ]
      : const [ReviewQueueKey.rate];

  ReviewQueueKey get _queue {
    final q = widget.queue;
    if (q != null && q != ReviewQueueKey.unknown && _queues.contains(q)) {
      return q;
    }
    return _queues.first;
  }

  ReviewQueueArgs get _args => ReviewQueueArgs(
    _queue,
    sort: _queue == ReviewQueueKey.rate || _queue == ReviewQueueKey.approve
        ? _sort
        : null,
    parked: _queue == ReviewQueueKey.rate && _parked,
    ratedByMe: _queue == ReviewQueueKey.rate && _mine,
  );

  _Layout _layoutFor(BuildContext context) {
    final w = MediaQuery.sizeOf(context).width;
    if (w >= 1440) return _Layout.three;
    if (w >= 1024) return _Layout.two;
    return _Layout.phone;
  }

  bool get _wide => _layoutFor(context) != _Layout.phone;

  List<ReviewRow> _visible(ReviewQueue q) {
    final hidden = ref.read(reviewHiddenProvider);
    return [
      for (final r in q.items)
        if (!hidden.contains(reviewRowKey(r))) r,
    ];
  }

  List<ReviewRow> get _rowsNow {
    final q = ref.read(reviewQueueProvider(_args)).valueOrNull;
    return q == null ? const [] : _visible(q);
  }

  // ----------------------------------------------------------- navigation

  void _go(ReviewRow r, {bool replace = true}) {
    final router = GoRouter.of(context);
    if (_wide) {
      router.go(reviewLocation(_queue, item: r.id, args: _args));
    } else {
      final loc = reviewLocation(
        _queue,
        item: r.id,
        kind: r.kind,
        args: _args,
        page: true,
      );
      if (replace && widget.page) {
        router.pushReplacement(loc);
      } else {
        router.push(loc);
      }
    }
  }

  void _goList() {
    final router = GoRouter.of(context);
    if (_wide) {
      router.go(reviewLocation(_queue, args: _args));
    } else if (router.canPop()) {
      router.pop();
    } else {
      router.go(reviewLocation(_queue, args: _args));
    }
  }

  void _pickQueue(ReviewQueueKey q) {
    GoRouter.of(context).go(reviewLocation(q));
  }

  void _setFilters(ReviewQueueArgs a) {
    setState(() {
      _sort = a.sort;
      _parked = a.parked;
      _mine = a.ratedByMe;
    });
    final id = widget.itemId;
    GoRouter.of(context).go(reviewLocation(a.queue, args: a));
    if (id != null) _trail.clear();
  }

  /// The row after [id] in the visible list, else the one before, else null.
  ReviewRow? _neighbour(String id, {bool forward = true}) {
    final rows = _rowsNow;
    final i = rows.indexWhere((r) => r.id == id);
    if (i < 0) return rows.isEmpty ? null : (forward ? rows.first : rows.last);
    final j = forward ? i + 1 : i - 1;
    if (j >= 0 && j < rows.length) return rows[j];
    return null;
  }

  String? get _currentId {
    if (widget.itemId != null) return widget.itemId;
    if (!_wide) return null;
    final rows = _rowsNow;
    return rows.isEmpty ? null : rows.first.id;
  }

  void _step(int dir) {
    final id = _currentId;
    if (id == null) {
      final rows = _rowsNow;
      if (rows.isNotEmpty) _go(rows.first);
      return;
    }
    final n = _neighbour(id, forward: dir > 0);
    if (n != null) _go(n);
  }

  /// Rate mode: Previous returns to what I just handled, then walks back.
  void _previous() {
    if (_queue == ReviewQueueKey.rate && _trail.isNotEmpty) {
      final key = _trail.removeLast();
      final set = {...ref.read(reviewHiddenProvider)}..remove(key);
      ref.read(reviewHiddenProvider.notifier).state = set;
      final id = key.substring(key.indexOf(':') + 1);
      final q = ref.read(reviewQueueProvider(_args)).valueOrNull;
      final row = q?.items.where((r) => r.id == id).firstOrNull;
      if (row != null) {
        _go(row);
        return;
      }
    }
    _step(-1);
  }

  bool get _canPrevious =>
      (_queue == ReviewQueueKey.rate && _trail.isNotEmpty) ||
      (_currentId != null && _neighbour(_currentId!, forward: false) != null);

  void _versionStep(ReviewItemData d, List<PieceVersion> all, int dir) {
    final sorted = [...all]..sort((a, b) => a.versionNo - b.versionNo);
    final i = sorted.indexWhere((v) => v.id == d.version.id);
    final j = i + dir;
    if (i < 0 || j < 0 || j >= sorted.length) return;
    _openVersion(sorted[j].id);
  }

  void _openVersion(String id) {
    final router = GoRouter.of(context);
    if (_wide) {
      router.go(reviewLocation(_queue, item: id, args: _args));
    } else {
      router.pushReplacement(
        reviewLocation(_queue, item: id, args: _args, page: true),
      );
    }
  }

  // --------------------------------------------------------------- actions

  void _hide(ReviewQueueKey q, String id) {
    final key = '${q.wire}:$id';
    ref.read(reviewHiddenProvider.notifier).state = {
      ...ref.read(reviewHiddenProvider),
      key,
    };
    _trail.add(key);
  }

  void _unhide(ReviewQueueKey q, String id) {
    final key = '${q.wire}:$id';
    ref.read(reviewHiddenProvider.notifier).state = {
      ...ref.read(reviewHiddenProvider),
    }..remove(key);
    _trail.remove(key);
  }

  /// After a decision on [id]: it leaves the list, the next item opens.
  void _moveOn(ReviewQueueKey q, String id) {
    final next = _neighbour(id) ?? _neighbour(id, forward: false);
    _hide(q, id);
    if (next != null) {
      _go(next);
    } else {
      _goList();
    }
  }

  Future<void> _failure(ActionOutcome out) async {
    if (!mounted) return;
    if (out.failure == ActionFailure.gateFailed) {
      await showGateProblems(context, ReviewStrings.of(context), out.problems);
    } else {
      _toast(failureText(context, out), duration: studioErrorToastDuration);
    }
  }

  final _barKey = GlobalKey();

  /// Every Review toast: bottom-left of the creative pane on a wide window
  /// (right of the 360 queue in three columns), floated above the sticky bar
  /// on a phone, so it never covers the decision buttons.
  void _toast(String text, {Duration? duration, SnackBarAction? action}) {
    final w = MediaQuery.sizeOf(context).width;
    final bar = _barKey.currentContext?.size?.height ?? 0;
    showStudioToast(
      text,
      duration: duration,
      action: action,
      leftInset: w >= 1440 ? 361 : 0,
      bottomInset: w < studioToastWideBreakpoint ? bar : 0,
    );
  }

  // Kept for an Undo tapped after this page is gone (the phone item page is
  // replaced by the list or the next item while the toast is still up).
  ProviderContainer? _container;
  String _undoneText = '';

  void _toastWithUndo(String text, Future<void> Function() undo) {
    final t = ReviewWsStrings.of(context);
    _container = ProviderScope.containerOf(context);
    _undoneText = t.undone;
    _toast(
      text,
      duration: const Duration(seconds: 8),
      action: SnackBarAction(label: t.undo, onPressed: undo),
    );
  }

  Future<void> _undoReview(ReviewQueueKey q, String id) async {
    if (!mounted) {
      final c = _container;
      if (c == null) return;
      final out = await c.read(reviewWsActionsProvider).undo(id);
      if (!out.ok) return;
      c.read(reviewHiddenProvider.notifier).state = {
        ...c.read(reviewHiddenProvider),
      }..remove('${q.wire}:$id');
      c.invalidate(reviewQueueProvider);
      c.invalidate(inboxCountsProvider);
      showStudioToast(_undoneText);
      return;
    }
    final t = ReviewWsStrings.of(context);
    final out = await ref.read(reviewWsActionsProvider).undo(id);
    if (!mounted) return;
    if (!out.ok) {
      await _failure(out);
      return;
    }
    _unhide(q, id);
    ref.invalidate(reviewQueueProvider);
    ref.invalidate(inboxCountsProvider);
    final row = ref
        .read(reviewQueueProvider(_args))
        .valueOrNull
        ?.items
        .where((r) => r.id == id)
        .firstOrNull;
    if (row != null) _go(row);
    _toast(t.undone);
  }

  Future<void> _approve() async {
    final d = _data;
    if (d == null || _busy || !can(d.version, 'approve')) return;
    final t = ReviewWsStrings.of(context);
    setState(() => _busy = true);
    final out = await ref.read(reviewWsActionsProvider).approve(d);
    if (!mounted) return;
    setState(() => _busy = false);
    if (!out.ok) {
      await _failure(out);
      _focus.requestFocus();
      return;
    }
    final id = d.version.id;
    _moveOn(ReviewQueueKey.approve, id);
    _toastWithUndo(t.approved, () => _undoReview(ReviewQueueKey.approve, id));
    _focus.requestFocus();
  }

  Future<void> _sendBack() async {
    final d = _data;
    if (d == null || _busy || !can(d.version, 'fix')) return;
    final t = ReviewWsStrings.of(context);
    final reason = await showSendBackSheet(context);
    if (reason == null || !mounted) {
      _focus.requestFocus();
      return;
    }
    setState(() => _busy = true);
    final out = await ref.read(reviewWsActionsProvider).sendBack(d, reason);
    if (!mounted) return;
    setState(() => _busy = false);
    if (!out.ok) {
      await _failure(out);
      _focus.requestFocus();
      return;
    }
    final id = d.version.id;
    _moveOn(ReviewQueueKey.approve, id);
    _toastWithUndo(t.sentBack, () => _undoReview(ReviewQueueKey.approve, id));
    _focus.requestFocus();
  }

  Future<void> _reject() async {
    final d = _data;
    if (d == null || _busy || !_isFounder) return;
    final t = ReviewWsStrings.of(context);
    final reason = await showDialog<String>(
      context: context,
      builder: (_) => const _RejectDialog(),
    );
    if (reason == null || !mounted) {
      _focus.requestFocus();
      return;
    }
    setState(() => _busy = true);
    final out = await ref
        .read(reviewWsActionsProvider)
        .rejectPiece(d.pieceId, reason);
    if (!mounted) return;
    setState(() => _busy = false);
    if (!out.ok) {
      await _failure(out);
      _focus.requestFocus();
      return;
    }
    _moveOn(ReviewQueueKey.approve, d.version.id);
    _toast(t.rejected);
    _focus.requestFocus();
  }

  void _skip() {
    final id = _currentId;
    if (id == null) return;
    final n = _neighbour(id);
    if (n != null) _go(n);
  }

  ReviewRow _rowFor(String id) =>
      _row ??
      ReviewRow(
        queue: ReviewQueueKey.rate,
        kind: ReviewKind.version,
        id: id,
        title: '',
        forAds: false,
      );

  Future<void> _rate(int score, String? comment) async {
    final id = _currentId;
    if (id == null) return;
    final row = _rowFor(id);
    final t = ReviewWsStrings.of(context);
    _moveOn(ReviewQueueKey.rate, id);
    final out = await ref
        .read(reviewWsActionsProvider)
        .rate(row, score, comment: comment);
    if (!mounted) return;
    if (!out.ok) {
      _unhide(ReviewQueueKey.rate, id);
      _go(row);
      _toast(failureText(context, out), duration: studioErrorToastDuration);
      return;
    }
    ref.invalidate(inboxCountsProvider);
    _toast(t.rated(score));
    _focus.requestFocus();
  }

  Future<void> _defer() async {
    final id = _currentId;
    if (id == null || _row?.kind == ReviewKind.asset) return;
    final t = ReviewWsStrings.of(context);
    final out = await ref.read(reviewWsActionsProvider).defer(id);
    if (!mounted) return;
    if (!out.ok) {
      await _failure(out);
      return;
    }
    _moveOn(ReviewQueueKey.rate, id);
    ref.invalidate(reviewQueueProvider);
    _toastWithUndo(t.notNowDone, () async {
      final u = await ref.read(reviewWsActionsProvider).defer(id, undo: true);
      if (!mounted) return;
      if (!u.ok) {
        await _failure(u);
        return;
      }
      _unhide(ReviewQueueKey.rate, id);
      ref.invalidate(reviewQueueProvider);
    });
    _focus.requestFocus();
  }

  // ------------------------------------------------------------------ keys

  bool get _typing {
    final focus = FocusManager.instance.primaryFocus;
    final ctx = focus?.context;
    if (ctx == null) return false;
    return ctx.widget is EditableText ||
        ctx.findAncestorWidgetOfExactType<EditableText>() != null;
  }

  KeyEventResult _onKey(FocusNode node, KeyEvent e) {
    if (e is KeyUpEvent || _typing) return KeyEventResult.ignored;
    final kb = HardwareKeyboard.instance;
    if (kb.isControlPressed || kb.isMetaPressed || kb.isAltPressed) {
      return KeyEventResult.ignored;
    }
    final k = e.logicalKey;
    final shift = kb.isShiftPressed;
    final rate = _queue == ReviewQueueKey.rate;
    final version =
        _queue == ReviewQueueKey.approve || _queue == ReviewQueueKey.rate;

    bool is_(LogicalKeyboardKey a) => k == a;

    if (e.character == '?' ||
        is_(LogicalKeyboardKey.question) ||
        (shift && is_(LogicalKeyboardKey.slash))) {
      _showShortcuts();
      return KeyEventResult.handled;
    }
    if (is_(LogicalKeyboardKey.keyJ) ||
        (!shift && is_(LogicalKeyboardKey.arrowDown))) {
      _step(1);
      return KeyEventResult.handled;
    }
    if (is_(LogicalKeyboardKey.keyK) ||
        (!shift && is_(LogicalKeyboardKey.arrowUp))) {
      rate ? _previous() : _step(-1);
      return KeyEventResult.handled;
    }
    if (rate && is_(LogicalKeyboardKey.keyZ)) {
      _previous();
      return KeyEventResult.handled;
    }
    if (is_(LogicalKeyboardKey.bracketLeft) ||
        is_(LogicalKeyboardKey.bracketRight)) {
      final d = _data;
      if (d != null && version) {
        _versionStep(
          d,
          _versionsOf(d),
          is_(LogicalKeyboardKey.bracketLeft) ? -1 : 1,
        );
      }
      return KeyEventResult.handled;
    }
    final step = studioPagerStep(Directionality.of(context), k);
    if (step != 0 && version) {
      final d = _data;
      if (shift && d != null) {
        _versionStep(d, _versionsOf(d), step);
      } else {
        final n = _slideCount;
        final to = _slide + step;
        if (to >= 0 && to < n) setState(() => _slide = to);
      }
      return KeyEventResult.handled;
    }
    if (is_(LogicalKeyboardKey.space) && version) {
      setState(() => _playing = !_playing);
      return KeyEventResult.handled;
    }
    if (is_(LogicalKeyboardKey.keyC) && version) {
      _comment.requestFocus();
      return KeyEventResult.handled;
    }
    if (rate) {
      final score = {
        LogicalKeyboardKey.digit1: 1,
        LogicalKeyboardKey.digit2: 2,
        LogicalKeyboardKey.digit3: 3,
        LogicalKeyboardKey.digit4: 4,
        LogicalKeyboardKey.digit5: 5,
      }[k];
      if (score != null) {
        final st = _rateKey.currentState;
        if (st != null) {
          st.rate(score);
        } else {
          _rate(score, null);
        }
        return KeyEventResult.handled;
      }
      return KeyEventResult.ignored;
    }
    if (_queue == ReviewQueueKey.approve) {
      if (is_(LogicalKeyboardKey.digit1) ||
          is_(LogicalKeyboardKey.digit2) ||
          is_(LogicalKeyboardKey.digit3)) {
        setState(
          () => _mode = is_(LogicalKeyboardKey.digit1)
              ? LangMode.ar
              : (is_(LogicalKeyboardKey.digit2) ? LangMode.en : LangMode.both),
        );
        return KeyEventResult.handled;
      }
      if (is_(LogicalKeyboardKey.keyA)) {
        _approve();
        return KeyEventResult.handled;
      }
      if (is_(LogicalKeyboardKey.keyF)) {
        _sendBack();
        return KeyEventResult.handled;
      }
      if (is_(LogicalKeyboardKey.keyX)) {
        _reject();
        return KeyEventResult.handled;
      }
      if (is_(LogicalKeyboardKey.keyS)) {
        _skip();
        return KeyEventResult.handled;
      }
      if (is_(LogicalKeyboardKey.keyE)) {
        _editUseSlot();
        return KeyEventResult.handled;
      }
    }
    return KeyEventResult.ignored;
  }

  int get _slideCount {
    final d = _data;
    if (d == null) return 0;
    final panes = _panesOf(d);
    return panes.fold<int>(
      0,
      (m, p) => p.media.length > m ? p.media.length : m,
    );
  }

  void _editUseSlot() {
    final d = _data;
    if (d == null) return;
    final post = d.firstPost;
    GoRouter.of(context).push(
      post == null ? '/library/piece/${d.pieceId}' : '/plan/post/${post.id}',
    );
  }

  Future<void> _showShortcuts() {
    final t = ReviewWsStrings.of(context);
    return showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        key: const ValueKey('rv-shortcuts'),
        title: Text(t.shortcutsTitle),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              for (final r in t.shortcutRows)
                _ShortcutRow(keys: r.$1, label: r.$2),
              const SizedBox(height: StudioSpacing.md),
              Text(
                t.shortcutsRateTitle,
                style: Theme.of(ctx).textTheme.titleSmall,
              ),
              for (final r in t.shortcutRateRows)
                _ShortcutRow(keys: r.$1, label: r.$2),
            ],
          ),
        ),
        actions: [
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: Text(t.close),
          ),
        ],
      ),
    ).then((_) => _focus.requestFocus());
  }

  // ------------------------------------------------------- item pieces

  List<PieceVersion> _versionsOf(ReviewItemData d) =>
      ref.read(pieceProvider(d.pieceId)).valueOrNull?.versions ?? [d.version];

  List<LangPane> _panesOf(ReviewItemData d) {
    final all = ref.read(pieceProvider(d.pieceId)).valueOrNull?.versions;
    final sib = all == null
        ? const <PieceVersion>[]
        : [
            for (final v in all)
              if (d.siblings.contains(v.id)) v,
          ];
    return langPanes(d.version, sib);
  }

  // ------------------------------------------------------------------ build

  @override
  Widget build(BuildContext context) {
    final layout = _layoutFor(context);
    final args = _args;
    final queueAsync = ref.watch(reviewQueueProvider(args));
    ref.watch(reviewHiddenProvider);
    final body = StudioAsyncView<ReviewQueue>(
      value: queueAsync,
      onRetry: () => ref.invalidate(reviewQueueProvider(args)),
      isEmpty: (_) => false,
      empty: StudioEmptyConfig(
        purpose: ReviewWsStrings.of(context).loadFailed,
        firstStep: ReviewWsStrings.of(context).loadFailed,
      ),
      builder: (context, q) => _content(context, layout, q),
    );
    return Focus(
      focusNode: _focus,
      autofocus: true,
      onKeyEvent: _onKey,
      child: Scaffold(
        key: _scaffoldKey,
        backgroundColor: StudioColors.warmWhite,
        drawer: layout == _Layout.two
            ? Drawer(
                key: const ValueKey('rv-drawer'),
                width: 380,
                child: SafeArea(
                  child: queueAsync.hasValue
                      ? _queueColumn(context, queueAsync.value!, inDrawer: true)
                      : const SizedBox.shrink(),
                ),
              )
            : null,
        body: SafeArea(bottom: false, child: body),
      ),
    );
  }

  Widget _content(BuildContext context, _Layout layout, ReviewQueue q) {
    final rows = _visible(q);
    final id = _currentId;
    _row = id == null ? null : rows.where((r) => r.id == id).firstOrNull;
    if (layout == _Layout.phone) {
      return widget.itemId == null
          ? _phoneList(context, q, rows)
          : _phoneItem(context, q, rows, widget.itemId!);
    }
    return Column(
      children: [
        _topBar(context, q, rows, layout),
        const Divider(height: 1),
        Expanded(
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (layout == _Layout.three) ...[
                SizedBox(width: 360, child: _queueColumn(context, q)),
                const VerticalDivider(width: 1),
              ],
              ..._itemColumns(context, q, rows, id, layout),
            ],
          ),
        ),
      ],
    );
  }

  // ------------------------------------------------------------- top bar

  Widget _topBar(
    BuildContext context,
    ReviewQueue q,
    List<ReviewRow> rows,
    _Layout layout,
  ) {
    final t = ReviewWsStrings.of(context);
    final id = _currentId;
    final i = id == null ? -1 : rows.indexWhere((r) => r.id == id);
    return Padding(
      padding: const EdgeInsets.symmetric(
        horizontal: StudioSpacing.lg,
        vertical: StudioSpacing.sm,
      ),
      child: Row(
        children: [
          if (layout == _Layout.two)
            IconButton(
              key: const ValueKey('rv-queue-open'),
              tooltip: t.queueDrawerOpen,
              icon: const Icon(Icons.view_list_outlined),
              onPressed: () => _scaffoldKey.currentState?.openDrawer(),
            ),
          Text(t.title, style: Theme.of(context).textTheme.titleLarge),
          const SizedBox(width: StudioSpacing.lg),
          Flexible(
            child: ReviewQueueChips(
              queues: _queues,
              selected: _queue,
              counts: q.counts,
              onSelect: _pickQueue,
            ),
          ),
          const Spacer(),
          if (i >= 0)
            Text(
              t.position(i + 1, rows.length),
              key: const ValueKey('rv-position'),
              style: Theme.of(context).textTheme.bodySmall,
            ),
          IconButton(
            key: const ValueKey('rv-help'),
            tooltip: t.shortcuts,
            icon: const Icon(Icons.help_outline),
            onPressed: _showShortcuts,
          ),
        ],
      ),
    );
  }

  // --------------------------------------------------------- queue column

  Widget _queueColumn(
    BuildContext context,
    ReviewQueue q, {
    bool inDrawer = false,
  }) {
    final rows = _visible(q);
    final id = _currentId;
    return Column(
      children: [
        if (inDrawer)
          Padding(
            padding: const EdgeInsets.all(StudioSpacing.md),
            child: ReviewQueueChips(
              queues: _queues,
              selected: _queue,
              counts: q.counts,
              onSelect: (k) {
                Navigator.of(context).maybePop();
                _pickQueue(k);
              },
            ),
          ),
        if (_queue == ReviewQueueKey.rate)
          Padding(
            padding: const EdgeInsets.fromLTRB(
              StudioSpacing.md,
              StudioSpacing.sm,
              StudioSpacing.md,
              StudioSpacing.sm,
            ),
            child: RateFilters(
              args: _args,
              parkedCount: q.counts.rateParked,
              onChanged: _setFilters,
            ),
          ),
        Expanded(
          child: ReviewQueueList(
            rows: rows,
            selectedId: id,
            capped: q.next != null,
            onOpen: (r) {
              if (inDrawer) Navigator.of(context).maybePop();
              _go(r);
            },
            emptyChild: _emptyQueue(context, q, small: true),
          ),
        ),
      ],
    );
  }

  Widget _emptyQueue(
    BuildContext context,
    ReviewQueue q, {
    bool small = false,
  }) {
    final t = ReviewWsStrings.of(context);
    final inbox = InboxStrings.of(context);
    if (_args.filtered) {
      return Center(
        key: const ValueKey('rq-no-match'),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(t.noMatch),
            TextButton(
              key: const ValueKey('rq-clear-filters'),
              onPressed: () => _setFilters(ReviewQueueArgs(_queue)),
              child: Text(t.clearFilters),
            ),
          ],
        ),
      );
    }
    final text = switch (_queue) {
      ReviewQueueKey.approve => t.emptyApprove,
      ReviewQueueKey.decisions => t.emptyDecisions,
      ReviewQueueKey.ideas => t.emptyIdeas,
      _ => t.emptyRate,
    };
    String? next;
    if (_queue == ReviewQueueKey.approve) {
      final soon = ref.watch(approvedSoonProvider).valueOrNull?.items;
      String? best;
      for (final c in soon ?? const <ApproveCard>[]) {
        for (final p in c.posts) {
          final s = p.slotTime;
          if (s != null && (best == null || s.compareTo(best) < 0)) best = s;
        }
      }
      if (best != null) next = t.nextPost(slotText(inbox, best));
    }
    return Center(
      key: ValueKey('rq-empty-${_queue.wire}'),
      child: Padding(
        padding: const EdgeInsets.all(StudioSpacing.xl),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              text,
              textAlign: TextAlign.center,
              style: Theme.of(context).textTheme.titleMedium,
            ),
            if (next != null) ...[
              const SizedBox(height: StudioSpacing.sm),
              Text(next, textAlign: TextAlign.center),
            ],
            if (_queue == ReviewQueueKey.approve) ...[
              const SizedBox(height: StudioSpacing.sm),
              TextButton(
                key: const ValueKey('rq-open-plan'),
                onPressed: () => GoRouter.of(context).go('/plan'),
                child: Text(t.openPlan),
              ),
            ],
          ],
        ),
      ),
    );
  }

  // ------------------------------------------------------ item columns

  List<Widget> _itemColumns(
    BuildContext context,
    ReviewQueue q,
    List<ReviewRow> rows,
    String? id,
    _Layout layout,
  ) {
    final t = ReviewWsStrings.of(context);
    if (id == null) {
      return [
        Expanded(
          child: Center(
            key: const ValueKey('rv-no-item'),
            child: _emptyQueue(context, q),
          ),
        ),
      ];
    }
    final row = rows.where((r) => r.id == id).firstOrNull;
    final kind = row?.kind ?? widget.kind;
    switch (_queue) {
      case ReviewQueueKey.decisions:
        return [
          Expanded(child: DecisionContextPane(decisionId: id)),
          const VerticalDivider(width: 1),
          SizedBox(
            width: 400,
            child: DecisionAnswerPane(
              decisionId: id,
              onAnswered: () => _afterAnswer(ReviewQueueKey.decisions, id),
            ),
          ),
        ];
      case ReviewQueueKey.ideas:
        return [
          Expanded(child: IdeaContextPane(ideaId: id)),
          const VerticalDivider(width: 1),
          SizedBox(
            width: 400,
            child: IdeaAnswerPane(
              ideaId: id,
              onDecided: () => _afterAnswer(ReviewQueueKey.ideas, id),
            ),
          ),
        ];
      default:
        break;
    }
    if (kind == ReviewKind.asset) {
      return _assetColumns(context, row, id);
    }
    final async = ref.watch(reviewItemProvider(ReviewItemArgs(id, _queue)));
    final cols = async.when(
      loading: () => <Widget>[
        const Expanded(child: Center(child: CircularProgressIndicator())),
      ],
      error: (e, _) => <Widget>[
        Expanded(
          child: Center(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(t.itemGone),
                TextButton(
                  onPressed: () => ref.invalidate(
                    reviewItemProvider(ReviewItemArgs(id, _queue)),
                  ),
                  child: Text(t.retry),
                ),
              ],
            ),
          ),
        ),
      ],
      data: (d) => _versionColumns(context, d, row, rows),
    );
    return cols;
  }

  void _afterAnswer(ReviewQueueKey q, String id) {
    if (!mounted) return;
    ref.invalidate(reviewQueueProvider);
    _moveOn(q, id);
    _focus.requestFocus();
  }

  Widget _creativeFor(ReviewItemData d, {bool compact = false}) {
    final all = ref.watch(pieceProvider(d.pieceId)).valueOrNull?.versions;
    final panes = _panesOf(d);
    final pager = ReviewVersionPager(
      versions: all ?? const [],
      currentId: d.version.id,
      onPick: _openVersion,
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Expanded(
          child: ReviewCreative(
            panes: panes,
            mode: _mode,
            onMode: (m) => setState(() => _mode = m),
            slide: _slide,
            onSlide: (i) => setState(() => _slide = i),
            playing: _playing,
            onPlaying: (v) => setState(() => _playing = v),
            compact: compact,
          ),
        ),
        pager,
      ],
    );
  }

  List<Widget> _versionColumns(
    BuildContext context,
    ReviewItemData d,
    ReviewRow? row,
    List<ReviewRow> rows,
  ) {
    _data = d;
    final all = ref.watch(pieceProvider(d.pieceId)).valueOrNull?.versions;
    final total = all?.length ?? 1;
    final sorted = [...?all]..sort((a, b) => a.versionNo - b.versionNo);
    final versionNo = d.version.versionNo;
    final creative = Padding(
      padding: const EdgeInsets.all(StudioSpacing.lg),
      child: _creativeFor(d),
    );
    Widget right;
    if (_queue == ReviewQueueKey.rate) {
      right = RatePane(
        key: _rateKey,
        title: '${d.pieceId}  ${d.title}',
        myScore: d.version.myRating?.score,
        busy: _busy,
        canDefer: true,
        canPrev: _canPrevious,
        commentFocus: _comment,
        onRate: _rate,
        onDefer: _defer,
        onPrev: _previous,
        child: RatingsSection(version: d.version),
      );
    } else {
      right = Column(
        children: [
          Expanded(
            child: ReviewDecisionBody(
              data: d,
              versionNo: versionNo,
              versionTotal: sorted.isEmpty ? total : sorted.length,
              commentFocus: _comment,
            ),
          ),
          ReviewActionBar(
            version: d.version,
            busy: _busy,
            canReject: _isFounder,
            onApprove: _approve,
            onSendBack: _sendBack,
            onReject: _reject,
            onSkip: _skip,
          ),
        ],
      );
    }
    return [
      Expanded(child: creative),
      const VerticalDivider(width: 1),
      SizedBox(width: 400, child: right),
    ];
  }

  List<Widget> _assetColumns(BuildContext context, ReviewRow? row, String id) {
    final media = row?.asset?.media;
    final pane = LangPane(null, media == null ? const [] : [media]);
    return [
      Expanded(
        child: Padding(
          padding: const EdgeInsets.all(StudioSpacing.lg),
          child: ReviewCreative(
            panes: [pane],
            mode: LangMode.both,
            onMode: (_) {},
            slide: 0,
            onSlide: (_) {},
            playing: _playing,
            onPlaying: (v) => setState(() => _playing = v),
          ),
        ),
      ),
      const VerticalDivider(width: 1),
      SizedBox(
        width: 400,
        child: RatePane(
          key: _rateKey,
          title: row?.title ?? '',
          myScore: null,
          busy: _busy,
          canDefer: false,
          canPrev: _canPrevious,
          commentFocus: _comment,
          onRate: _rate,
          onDefer: _defer,
          onPrev: _previous,
        ),
      ),
    ];
  }

  // ------------------------------------------------------------- phone

  Widget _phoneList(BuildContext context, ReviewQueue q, List<ReviewRow> rows) {
    final t = ReviewWsStrings.of(context);
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(
            StudioSpacing.gutter,
            StudioSpacing.md,
            StudioSpacing.gutter,
            StudioSpacing.sm,
          ),
          child: Row(
            children: [
              Text(t.title, style: Theme.of(context).textTheme.titleLarge),
              const SizedBox(width: StudioSpacing.md),
              Expanded(
                child: ReviewQueueChips(
                  queues: _queues,
                  selected: _queue,
                  counts: q.counts,
                  onSelect: _pickQueue,
                ),
              ),
            ],
          ),
        ),
        if (_queue == ReviewQueueKey.rate)
          Padding(
            padding: const EdgeInsets.symmetric(
              horizontal: StudioSpacing.gutter,
            ),
            child: RateFilters(
              args: _args,
              parkedCount: q.counts.rateParked,
              onChanged: _setFilters,
            ),
          ),
        Expanded(
          child: ReviewQueueList(
            rows: rows,
            selectedId: null,
            capped: q.next != null,
            onOpen: (r) => _go(r, replace: false),
            emptyChild: _emptyQueue(context, q),
          ),
        ),
      ],
    );
  }

  Widget _phoneItem(
    BuildContext context,
    ReviewQueue q,
    List<ReviewRow> rows,
    String id,
  ) {
    final t = ReviewWsStrings.of(context);
    final i = rows.indexWhere((r) => r.id == id);
    final theme = Theme.of(context);
    Widget header(String title) => Padding(
      padding: const EdgeInsets.symmetric(
        horizontal: StudioSpacing.xs,
        vertical: StudioSpacing.xs,
      ),
      child: Row(
        children: [
          IconButton(
            key: const ValueKey('rv-back'),
            tooltip: t.back,
            icon: const Icon(Icons.chevron_left),
            onPressed: _goList,
          ),
          Expanded(
            child: PersonText(
              title,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: theme.textTheme.titleMedium,
            ),
          ),
          if (i >= 0) ...[
            IconButton(
              key: const ValueKey('rv-prev'),
              icon: const Icon(Icons.chevron_left),
              onPressed: i > 0 ? () => _go(rows[i - 1]) : null,
            ),
            Text(
              t.position(i + 1, rows.length),
              key: const ValueKey('rv-position'),
              style: theme.textTheme.bodySmall,
            ),
            IconButton(
              key: const ValueKey('rv-next'),
              icon: const Icon(Icons.chevron_right),
              onPressed: i + 1 < rows.length ? () => _go(rows[i + 1]) : null,
            ),
          ],
        ],
      ),
    );

    switch (_queue) {
      case ReviewQueueKey.decisions:
        return Column(
          children: [
            header(rows.where((r) => r.id == id).firstOrNull?.title ?? id),
            Expanded(
              child: ListView(
                children: [
                  SizedBox(
                    height: 260,
                    child: DecisionContextPane(decisionId: id),
                  ),
                  SizedBox(
                    height: 560,
                    child: DecisionAnswerPane(
                      decisionId: id,
                      onAnswered: () =>
                          _afterAnswer(ReviewQueueKey.decisions, id),
                    ),
                  ),
                ],
              ),
            ),
          ],
        );
      case ReviewQueueKey.ideas:
        return Column(
          children: [
            header(rows.where((r) => r.id == id).firstOrNull?.title ?? id),
            Expanded(
              child: ListView(
                children: [
                  SizedBox(height: 420, child: IdeaContextPane(ideaId: id)),
                  SizedBox(
                    height: 420,
                    child: IdeaAnswerPane(
                      ideaId: id,
                      onDecided: () => _afterAnswer(ReviewQueueKey.ideas, id),
                    ),
                  ),
                ],
              ),
            ),
          ],
        );
      default:
        break;
    }
    final row = rows.where((r) => r.id == id).firstOrNull;
    if ((row?.kind ?? widget.kind) == ReviewKind.asset) {
      return Column(
        children: [
          header(row?.title ?? id),
          Expanded(
            child: ListView(
              children: [
                SizedBox(
                  height: 420,
                  child: Padding(
                    padding: const EdgeInsets.all(StudioSpacing.md),
                    child: ReviewCreative(
                      panes: [
                        LangPane(
                          null,
                          row?.asset?.media == null
                              ? const []
                              : [row!.asset!.media!],
                        ),
                      ],
                      mode: LangMode.both,
                      onMode: (_) {},
                      slide: 0,
                      onSlide: (_) {},
                      playing: _playing,
                      onPlaying: (v) => setState(() => _playing = v),
                    ),
                  ),
                ),
                SizedBox(
                  height: 420,
                  child: RatePane(
                    key: _rateKey,
                    title: row?.title ?? '',
                    myScore: null,
                    busy: _busy,
                    canDefer: false,
                    canPrev: _canPrevious,
                    commentFocus: _comment,
                    onRate: _rate,
                    onDefer: _defer,
                    onPrev: _previous,
                  ),
                ),
              ],
            ),
          ),
        ],
      );
    }
    final async = ref.watch(reviewItemProvider(ReviewItemArgs(id, _queue)));
    return async.when(
      loading: () => Column(
        children: [
          header(id),
          const Expanded(child: Center(child: CircularProgressIndicator())),
        ],
      ),
      error: (_, _) => Column(
        children: [
          header(id),
          Expanded(
            child: Center(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(t.itemGone),
                  TextButton(
                    onPressed: () => ref.invalidate(
                      reviewItemProvider(ReviewItemArgs(id, _queue)),
                    ),
                    child: Text(t.retry),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
      data: (d) {
        _data = d;
        final all = ref.watch(pieceProvider(d.pieceId)).valueOrNull?.versions;
        final h = MediaQuery.sizeOf(context).height;
        return Column(
          children: [
            header('${d.pieceId}  ${d.title}'),
            Expanded(
              child: ListView(
                key: const ValueKey('rv-phone-page'),
                children: [
                  SizedBox(
                    height: (h * 0.5).clamp(300.0, 520.0),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: StudioSpacing.md,
                      ),
                      child: _creativeFor(d, compact: true),
                    ),
                  ),
                  if (_queue == ReviewQueueKey.rate)
                    SizedBox(
                      height: 360,
                      child: RatePane(
                        key: _rateKey,
                        title: '',
                        myScore: d.version.myRating?.score,
                        busy: _busy,
                        canDefer: true,
                        canPrev: _canPrevious,
                        commentFocus: _comment,
                        onRate: _rate,
                        onDefer: _defer,
                        onPrev: _previous,
                      ),
                    )
                  else
                    ReviewDecisionBody(
                      embedded: true,
                      data: d,
                      versionNo: d.version.versionNo,
                      versionTotal: all?.length ?? 1,
                      commentFocus: _comment,
                    ),
                ],
              ),
            ),
            if (_queue == ReviewQueueKey.approve)
              ReviewActionBar(
                key: _barKey,
                sticky: true,
                version: d.version,
                busy: _busy,
                canReject: false,
                onApprove: _approve,
                onSendBack: _sendBack,
                onReject: _reject,
                onSkip: _skip,
              ),
          ],
        );
      },
    );
  }
}

class _ShortcutRow extends StatelessWidget {
  const _ShortcutRow({required this.keys, required this.label});
  final String keys;
  final String label;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 3),
    child: Row(
      children: [
        SizedBox(
          width: 150,
          child: Text(
            keys,
            style: const TextStyle(fontFamily: 'monospace', fontSize: 13),
          ),
        ),
        Expanded(child: Text(label)),
      ],
    ),
  );
}

class _RejectDialog extends StatefulWidget {
  const _RejectDialog();

  @override
  State<_RejectDialog> createState() => _RejectDialogState();
}

class _RejectDialogState extends State<_RejectDialog> {
  final _c = TextEditingController();

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final t = ReviewWsStrings.of(context);
    return AlertDialog(
      key: const ValueKey('rv-reject-dialog'),
      title: Text(t.rejectTitle),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(t.rejectBody),
          const SizedBox(height: StudioSpacing.md),
          TextField(
            key: const ValueKey('rv-reject-reason'),
            controller: _c,
            autofocus: true,
            minLines: 2,
            maxLines: 4,
            decoration: InputDecoration(labelText: t.reasonLabel),
            onChanged: (_) => setState(() {}),
          ),
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text(t.cancel),
        ),
        FilledButton(
          key: const ValueKey('rv-reject-confirm'),
          onPressed: _c.text.trim().isEmpty
              ? null
              : () => Navigator.of(context).pop(_c.text.trim()),
          child: Text(t.reject),
        ),
      ],
    );
  }
}
