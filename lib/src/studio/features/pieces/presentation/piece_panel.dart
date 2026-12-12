import 'package:flutter/widgets.dart';

import 'piece_panel_parts.dart';
import 'piece_screen.dart';

export 'piece_panel_parts.dart' show PanelHost, PanelStrings, UseChip;

/// The piece detail as a panel (spec 3.6): the same widget in Make, Library
/// and Plan. A tab opens it in a side panel at 1024 px and up (see
/// `TabWorkspace`) and as a full page below; it only needs the piece id and a
/// [PanelHost], which keeps every link inside the tab that opened it.
///
/// Tap = view, pencil = edit. A piece In review shows "Waiting for: founder"
/// and one button, Open in Review. There is no Approve here.
class PiecePanel extends StatelessWidget {
  const PiecePanel({super.key, required this.pieceId, required this.host});

  final String pieceId;
  final PanelHost host;

  @override
  Widget build(BuildContext context) => PieceScreen(
    key: ValueKey('piece-panel-$pieceId'),
    pieceId: pieceId,
    panel: host,
  );
}
