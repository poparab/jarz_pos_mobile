import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Where `/` finds a search box. A screen with a search wraps it in
/// [FrameSearchRegistration]; the frame's `/` key focuses the newest one.
class FrameSearchRegistry {
  final List<FocusNode> _nodes = [];

  void add(FocusNode n) => _nodes.add(n);
  void remove(FocusNode n) => _nodes.remove(n);

  /// Focuses the newest registered search. False when no screen has one.
  bool focus() {
    if (_nodes.isEmpty) return false;
    _nodes.last.requestFocus();
    return true;
  }
}

final frameSearchRegistryProvider = Provider<FrameSearchRegistry>(
  (ref) => FrameSearchRegistry(),
);

/// Tells the frame this subtree holds a search box with [focusNode].
class FrameSearchRegistration extends ConsumerStatefulWidget {
  const FrameSearchRegistration({
    super.key,
    required this.focusNode,
    required this.child,
  });

  final FocusNode focusNode;
  final Widget child;

  @override
  ConsumerState<FrameSearchRegistration> createState() =>
      _FrameSearchRegistrationState();
}

class _FrameSearchRegistrationState
    extends ConsumerState<FrameSearchRegistration> {
  late final FrameSearchRegistry _registry;

  @override
  void initState() {
    super.initState();
    _registry = ref.read(frameSearchRegistryProvider)..add(widget.focusNode);
  }

  @override
  void dispose() {
    _registry.remove(widget.focusNode);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
