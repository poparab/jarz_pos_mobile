import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../core/theme/studio_tokens.dart';
import 'media_strings.dart';

/// Scrolling for the Studio on a laptop: a mouse or trackpad drags a carousel
/// or a list the way a finger does. Used by the Studio app only.
class StudioScrollBehavior extends MaterialScrollBehavior {
  const StudioScrollBehavior();

  @override
  Set<PointerDeviceKind> get dragDevices => {
    ...super.dragDevices,
    PointerDeviceKind.mouse,
    PointerDeviceKind.trackpad,
  };
}

/// What a Left or Right arrow key means for a pager: -1 previous, +1 next, 0
/// not a pager key. In Arabic the pages run right to left, so Left is "next".
int studioPagerStep(TextDirection dir, LogicalKeyboardKey key) {
  final rtl = dir == TextDirection.rtl;
  if (key == LogicalKeyboardKey.arrowLeft) return rtl ? 1 : -1;
  if (key == LogicalKeyboardKey.arrowRight) return rtl ? -1 : 1;
  return 0;
}

/// Moves a [PageController] to page [i] (no-op while it has no pages yet).
void studioPagerGo(PageController c, int i) {
  if (!c.hasClients) return;
  c.animateToPage(
    i,
    duration: const Duration(milliseconds: 220),
    curve: Curves.easeOut,
  );
}

/// Wraps media that has [count] slides: previous and next arrows over the
/// media (always on the web, on hover elsewhere), and Left / Right keys while
/// it has focus. It does not own the slides: [onGo] moves to a slide, so it
/// works for a PageView, a story frame or a card slide alike.
class StudioPagerNav extends StatefulWidget {
  const StudioPagerNav({
    super.key,
    required this.count,
    required this.index,
    required this.onGo,
    required this.child,
    this.autofocus = false,
    this.handleKeys = true,
    this.onKey,
    bool? alwaysShowArrows,
  }) : alwaysShowArrows = alwaysShowArrows ?? kIsWeb;

  final int count;
  final int index;
  final ValueChanged<int> onGo;
  final Widget child;
  final bool autofocus;

  /// False when a parent already handles Left / Right (the rating queue).
  final bool handleKeys;

  /// Runs first on every key press; return `handled` to stop it there.
  final KeyEventResult Function(KeyEvent event)? onKey;
  final bool alwaysShowArrows;

  @override
  State<StudioPagerNav> createState() => _StudioPagerNavState();
}

class _StudioPagerNavState extends State<StudioPagerNav> {
  final FocusNode _focus = FocusNode(debugLabel: 'studio-pager');
  bool _hover = false;

  @override
  void dispose() {
    _focus.dispose();
    super.dispose();
  }

  KeyEventResult _key(FocusNode _, KeyEvent e) {
    final first = widget.onKey?.call(e);
    if (first == KeyEventResult.handled) return first!;
    if (!widget.handleKeys || e is KeyUpEvent || widget.count < 2) {
      return KeyEventResult.ignored;
    }
    final step = studioPagerStep(Directionality.of(context), e.logicalKey);
    final to = widget.index + step;
    if (step == 0 || to < 0 || to >= widget.count) {
      return KeyEventResult.ignored;
    }
    widget.onGo(to);
    return KeyEventResult.handled;
  }

  @override
  Widget build(BuildContext context) {
    final rtl = Directionality.of(context) == TextDirection.rtl;
    final t = MediaStrings.of(context);
    final multi = widget.count > 1;
    final show = multi && (widget.alwaysShowArrows || _hover);
    return Focus(
      focusNode: _focus,
      autofocus: widget.autofocus,
      onKeyEvent: _key,
      child: MouseRegion(
        onEnter: (_) => setState(() => _hover = true),
        onExit: (_) => setState(() => _hover = false),
        child: Listener(
          behavior: HitTestBehavior.translucent,
          onPointerDown: (_) => _focus.requestFocus(),
          child: Stack(
            fit: StackFit.passthrough,
            children: [
              widget.child,
              if (show && widget.index > 0)
                PositionedDirectional(
                  start: StudioSpacing.sm,
                  top: 0,
                  bottom: 0,
                  child: Center(
                    child: _PagerArrow(
                      key: const ValueKey('pager-prev'),
                      tooltip: t.previous,
                      icon: rtl ? Icons.chevron_right : Icons.chevron_left,
                      onPressed: () => widget.onGo(widget.index - 1),
                    ),
                  ),
                ),
              if (show && widget.index < widget.count - 1)
                PositionedDirectional(
                  end: StudioSpacing.sm,
                  top: 0,
                  bottom: 0,
                  child: Center(
                    child: _PagerArrow(
                      key: const ValueKey('pager-next'),
                      tooltip: t.next,
                      icon: rtl ? Icons.chevron_left : Icons.chevron_right,
                      onPressed: () => widget.onGo(widget.index + 1),
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _PagerArrow extends StatelessWidget {
  const _PagerArrow({
    super.key,
    required this.tooltip,
    required this.icon,
    required this.onPressed,
  });

  final String tooltip;
  final IconData icon;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) => IconButton(
    tooltip: tooltip,
    onPressed: onPressed,
    icon: Icon(icon, size: 28),
    style: IconButton.styleFrom(
      backgroundColor: const Color(0x99000000),
      foregroundColor: Colors.white,
    ),
  );
}

/// Dots (each one clickable) and a "2 of 4" counter for a pager.
class StudioPagerDots extends StatelessWidget {
  const StudioPagerDots({
    super.key,
    required this.count,
    required this.index,
    required this.onSelected,
    this.dark = false,
  });

  final int count;
  final int index;
  final ValueChanged<int> onSelected;

  /// True on a black background (the rating queue).
  final bool dark;

  @override
  Widget build(BuildContext context) {
    if (count < 2) return const SizedBox.shrink();
    final t = MediaStrings.of(context);
    return Row(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        for (var i = 0; i < count; i++)
          InkResponse(
            key: ValueKey('pager-dot-$i'),
            onTap: () => onSelected(i),
            radius: 14,
            child: Padding(
              padding: const EdgeInsets.all(6),
              child: Container(
                width: 8,
                height: 8,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: i == index
                      ? StudioColors.berryPink
                      : (dark ? Colors.white38 : StudioColors.border),
                ),
              ),
            ),
          ),
        const SizedBox(width: StudioSpacing.sm),
        Text(
          t.itemOf(index + 1, count),
          key: const ValueKey('pager-counter'),
          style: TextStyle(
            fontSize: 12,
            color: dark ? Colors.white70 : StudioColors.plumMuted,
          ),
        ),
      ],
    );
  }
}
