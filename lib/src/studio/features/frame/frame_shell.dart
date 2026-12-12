import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../shared/layout/studio_layout.dart';
import '../inbox/state/inbox_state.dart';
import '../review/data/review_repository.dart';
import '../walkthrough/walkthrough_sheet.dart';
import 'frame_search.dart';
import 'frame_strings.dart';

/// What waits for this person: To approve + Decisions + Ideas, each only if
/// their role has that list. Rate has its own count and is never added.
final frameWaitingProvider = Provider<int>((ref) {
  final c = ref.watch(inboxCountsProvider).valueOrNull;
  if (c == null) return 0;
  // Contract 1.14: the server says what waits for this person (never Rate).
  if (c.waitingForMe != null) return c.waitingForMe!;
  var sum = 0;
  for (final s in ref.watch(inboxSectionsProvider)) {
    sum += switch (s) {
      InboxSection.approve => c.toApprove,
      InboxSection.decisions => c.decisions,
      InboxSection.ideas => c.ideas,
      _ => 0,
    };
  }
  return sum;
});

/// The six-tab frame: a rail that is always there from 1024 px up, a bottom
/// bar with five items under it (Library sits inside More there).
class FrameShellScaffold extends ConsumerStatefulWidget {
  const FrameShellScaffold({super.key, required this.navigationShell});

  final StatefulNavigationShell navigationShell;

  static const _icons = [
    (Icons.today_outlined, Icons.today),
    (Icons.task_alt_outlined, Icons.task_alt),
    (Icons.calendar_month_outlined, Icons.calendar_month),
    (Icons.view_kanban_outlined, Icons.view_kanban),
    (Icons.photo_library_outlined, Icons.photo_library_outlined),
    (Icons.more_horiz, Icons.more_horiz),
  ];

  static const _reviewIndex = 1;
  static const _libraryIndex = 4;
  static const _moreIndex = 5;

  /// Branch index of each phone bar item.
  static const _phoneBranches = [0, 1, 2, 3, 5];

  @override
  ConsumerState<FrameShellScaffold> createState() => _FrameShellScaffoldState();
}

class _FrameShellScaffoldState extends ConsumerState<FrameShellScaffold> {
  DateTime? _gAt;

  @override
  void initState() {
    super.initState();
    HardwareKeyboard.instance.addHandler(_onKey);
  }

  @override
  void dispose() {
    HardwareKeyboard.instance.removeHandler(_onKey);
    super.dispose();
  }

  bool get _typing {
    final focus = FocusManager.instance.primaryFocus;
    final ctx = focus?.context;
    if (ctx == null) return false;
    return ctx.widget is EditableText ||
        ctx.findAncestorWidgetOfExactType<EditableText>() != null;
  }

  /// `g r / p / m / l` jump to a tab, `/` focuses the search. Wide only, and
  /// never while a text field has focus.
  bool _onKey(KeyEvent e) {
    if (e is! KeyDownEvent || !mounted) return false;
    if (!context.isWideScreen || _typing) return false;
    final kb = HardwareKeyboard.instance;
    if (kb.isControlPressed || kb.isMetaPressed || kb.isAltPressed) {
      return false;
    }
    final k = e.logicalKey;
    if (k == LogicalKeyboardKey.slash) {
      return ref.read(frameSearchRegistryProvider).focus();
    }
    if (k == LogicalKeyboardKey.keyG) {
      _gAt = DateTime.now();
      return false;
    }
    final at = _gAt;
    _gAt = null;
    if (at == null || DateTime.now().difference(at).inMilliseconds > 1500) {
      return false;
    }
    final branch = switch (k) {
      LogicalKeyboardKey.keyR => 1,
      LogicalKeyboardKey.keyP => 2,
      LogicalKeyboardKey.keyM => 3,
      LogicalKeyboardKey.keyL => 4,
      _ => null,
    };
    if (branch == null) return false;
    _select(branch);
    return true;
  }

  /// A tab tap goes to that tab's root when it is the tab already open, or
  /// when a screen was pushed on top.
  void _select(int branch) {
    final pushed = GoRouter.maybeOf(context)?.canPop() ?? false;
    widget.navigationShell.goBranch(
      branch,
      initialLocation: branch == widget.navigationShell.currentIndex || pushed,
    );
  }

  @override
  Widget build(BuildContext context) {
    final t = FrameStrings.of(context);
    final waiting = ref.watch(frameWaitingProvider);
    final current = widget.navigationShell.currentIndex;

    Widget icon(int i, {required bool selected}) {
      final data = selected
          ? FrameShellScaffold._icons[i].$2
          : FrameShellScaffold._icons[i].$1;
      final child = Icon(data);
      if (i != FrameShellScaffold._reviewIndex || waiting <= 0) return child;
      return Tooltip(
        message: t.waitingForYou,
        child: Badge(
          key: const ValueKey('review-badge'),
          label: Text(waiting > 99 ? '99+' : '$waiting'),
          child: child,
        ),
      );
    }

    Widget label(int i) {
      final en = t.smallEn[i];
      if (en == null) return Text(t.labels[i]);
      // Arabic label, the English word small under it.
      return Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(t.labels[i]),
          Text(
            en,
            key: ValueKey('frame-en-$i'),
            style: const TextStyle(fontSize: 9, height: 1.1),
          ),
        ],
      );
    }

    final wide = context.isWideScreen;
    if (wide) {
      return FirstLoginWalkthrough(
        child: Scaffold(
          body: Row(
            children: [
              NavigationRail(
                key: const ValueKey('frame-rail'),
                selectedIndex: current,
                onDestinationSelected: _select,
                labelType: NavigationRailLabelType.all,
                destinations: [
                  for (var i = 0; i < 6; i++)
                    NavigationRailDestination(
                      icon: icon(i, selected: false),
                      selectedIcon: icon(i, selected: true),
                      label: label(i),
                    ),
                ],
              ),
              const VerticalDivider(width: 1),
              Expanded(child: widget.navigationShell),
            ],
          ),
        ),
      );
    }

    // Phone: Library is not a bar item; while it is open More is lit.
    final barIndex = current == FrameShellScaffold._libraryIndex
        ? FrameShellScaffold._phoneBranches.indexOf(
            FrameShellScaffold._moreIndex,
          )
        : FrameShellScaffold._phoneBranches.indexOf(current);
    return FirstLoginWalkthrough(
      child: Scaffold(
        body: widget.navigationShell,
        bottomNavigationBar: NavigationBar(
          key: const ValueKey('frame-bar'),
          selectedIndex: barIndex < 0 ? 0 : barIndex,
          onDestinationSelected: (i) =>
              _select(FrameShellScaffold._phoneBranches[i]),
          destinations: [
            for (final b in FrameShellScaffold._phoneBranches)
              NavigationDestination(
                icon: icon(b, selected: false),
                selectedIcon: icon(b, selected: true),
                label: t.labels[b],
              ),
          ],
        ),
      ),
    );
  }
}
