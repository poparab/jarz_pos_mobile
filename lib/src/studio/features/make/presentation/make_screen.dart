import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/roles/studio_role.dart';
import '../../../core/router/studio_screen.dart';
import '../../../shared/layout/studio_layout.dart';
import '../../../shared/layout/tab_workspace.dart';
import '../../../shared/view_edit_scaffold.dart';
import '../../frame/frame_strings.dart';
import '../../pieces/pieces_strings.dart';
import '../../pieces/presentation/piece_create_screen.dart';
import '../../pieces/presentation/piece_panel.dart';
import '../state/make_state.dart';
import '../../session/state/studio_session_notifier.dart';
import 'make_board.dart';
import 'make_list.dart';
import 'make_toolbar.dart';

/// Where Make's panel links go: everything stays under `/make`.
PanelHost makePanelHost(WidgetRef ref) => PanelHost(
  closePath: '/make',
  addVersionPath: (id) => '/make/piece/$id/add-version',
  onChanged: () {
    ref.invalidate(makeBoardProvider);
    ref.invalidate(makeListProvider);
  },
);

/// The Make tab: the making pipeline (Idea, Script, To shoot, To edit) as a
/// Board or a List, with the piece panel beside it on a wide window and as a
/// full page on a phone. [selectedId] is the piece in the address.
class MakeScreen extends ConsumerWidget {
  const MakeScreen({super.key, this.selectedId});

  final String? selectedId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final frame = FrameStrings.of(context);
    final s = PiecesStrings.of(context);
    final view = ref.watch(makeViewProvider);
    final role = ref.watch(studioSessionProvider).valueOrNull?.primaryRole;
    final canCreate = role == StudioRole.founder || role == StudioRole.lead;
    final host = makePanelHost(ref);
    final width = MediaQuery.sizeOf(context).width;

    final workspace = TabWorkspace(
      selectedId: selectedId,
      detailPath: (id) => '/make/piece/$id',
      detailWidth: width >= 1440 ? 600 : (width >= 1200 ? 520 : 440),
      listBuilder: (context, selected, open) => view == MakeView.board
          ? MakeBoard(selectedId: selected, onOpen: open)
          : MakeList(selectedId: selected, onOpen: open),
      detailBuilder: (context, id) => PiecePanel(pieceId: id, host: host),
    );

    // A phone with a piece open: the piece is the whole page.
    if (!context.isWideScreen && selectedId != null) {
      return Scaffold(body: SafeArea(child: workspace));
    }

    return ViewEditScaffold(
      contentWidth: StudioContentWidth.full,
      title: frame.make,
      rootTab: true,
      screen: StudioScreen.pieces,
      showLanguageSwitch: true,
      actions: [
        if (canCreate)
          IconButton(
            key: const ValueKey('new-piece'),
            tooltip: s.newPiece,
            icon: const Icon(Icons.add_circle_outline),
            onPressed: () async {
              final id = await Navigator.of(context, rootNavigator: true)
                  .push<String>(
                    MaterialPageRoute(
                      builder: (_) => const PieceCreateScreen(),
                    ),
                  );
              ref.invalidate(makeBoardProvider);
              ref.invalidate(makeListProvider);
              if (id != null && context.mounted) {
                context.go('/make/piece/$id');
              }
            },
          ),
      ],
      body: Column(
        children: [
          MakeToolbar(
            sub: view == MakeView.board ? MakeSub.board : MakeSub.list,
          ),
          Expanded(child: workspace),
        ],
      ),
    );
  }
}
