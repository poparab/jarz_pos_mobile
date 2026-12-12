import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import 'master_detail.dart';
import 'studio_layout.dart';

/// The shared list | detail workspace of a tab (spec section 3).
///
/// * 1024 px and up: the list in a 360 px column, the opened item filling the
///   rest. The rail is never hidden (the workspace lives inside the shell).
/// * Under 1024 px: the list; an opened item is a full page with a back arrow.
///
/// The opened item is the route's: [detailPath] gives the address of an id
/// (e.g. `/library/piece/PC-00380`), so a link, a reload and the back key all
/// work. Build the routes with [tabWorkspacePage] so a click on a wide screen
/// swaps the panel without rebuilding the list.
class TabWorkspace extends StatelessWidget {
  const TabWorkspace({
    super.key,
    required this.listBuilder,
    required this.detailBuilder,
    required this.detailPath,
    this.selectedId,
    this.emptyDetail,
    this.detailWidth,
  });

  /// The list. Call `open(id)` from a row.
  final Widget Function(
    BuildContext context,
    String? selectedId,
    void Function(String id) open,
  )
  listBuilder;

  /// The opened item.
  final Widget Function(BuildContext context, String id) detailBuilder;

  /// The address that opens [id] (under the tab).
  final String Function(String id) detailPath;

  /// The id in the current route, null on the list route.
  final String? selectedId;

  final Widget? emptyDetail;

  /// Board mode. When set, the list takes all the room and the opened item is
  /// a side panel of this width (clamped so the list keeps room), shown only
  /// while an item is open. The list stays in the same place in the tree, so
  /// opening an item does not rebuild it. Null: the 360 px list column.
  final double? detailWidth;

  static const double listWidth = 360;

  void _open(BuildContext context, String id) {
    final router = GoRouter.of(context);
    // Wide: replace, the panel swaps. Narrow: push, so Back returns to the list.
    if (context.isWideScreen) {
      router.go(detailPath(id));
    } else {
      router.push(detailPath(id));
    }
  }

  @override
  Widget build(BuildContext context) {
    void open(String id) => _open(context, id);
    if (!context.isWideScreen) {
      final id = selectedId;
      return id == null
          ? listBuilder(context, null, open)
          : detailBuilder(context, id);
    }
    final panelWidth = detailWidth;
    if (panelWidth != null) {
      return LayoutBuilder(
        builder: (context, box) {
          final id = selectedId;
          final w = panelWidth.clamp(0.0, box.maxWidth * 0.6).toDouble();
          return Row(
            key: const ValueKey('tab-workspace-wide'),
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Expanded(child: listBuilder(context, id, open)),
              if (id != null) ...[
                const VerticalDivider(width: 1),
                SizedBox(
                  key: const ValueKey('tab-workspace-panel'),
                  width: w,
                  child: KeyedSubtree(
                    key: ValueKey('panel-$id'),
                    child: detailBuilder(context, id),
                  ),
                ),
              ],
            ],
          );
        },
      );
    }
    return MasterDetail(
      masterWidth: listWidth,
      selectedId: selectedId,
      onSelect: open,
      onPush: open,
      emptyDetail: emptyDetail,
      masterBuilder: listBuilder,
      detailBuilder: detailBuilder,
    );
  }
}

/// The page of a [TabWorkspace] route. On a wide window every route of the
/// workspace shares one page key, so going from one item to the next updates
/// the same page (the list keeps its scroll and state). On a narrow window
/// each route is its own page, so a detail stacks over the list and Back works.
///
/// The list route and the detail route must be siblings in the route table,
/// not parent and child: a child stacks over its parent, and two pages of one
/// key cannot be on the stack.
Page<void> tabWorkspacePage(
  BuildContext context,
  GoRouterState state, {
  required String workspaceKey,
  required Widget child,
}) {
  if (context.isWideScreen) {
    return NoTransitionPage<void>(key: ValueKey(workspaceKey), child: child);
  }
  return MaterialPage<void>(key: state.pageKey, child: child);
}
