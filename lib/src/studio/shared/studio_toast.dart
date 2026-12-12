import 'package:flutter/material.dart';

/// THE one `ScaffoldMessenger` of the Studio app (`MaterialApp.scaffoldMessengerKey`).
///
/// Every toast goes through [showStudioToast] / [showStudioSnackBar], so it does
/// not matter whether the screen that asked for it is still on screen: a toast
/// shown as a screen closes is not lost and never throws on a dead context.
final GlobalKey<ScaffoldMessengerState> studioMessengerKey =
    GlobalKey<ScaffoldMessengerState>(debugLabel: 'studio-messenger');

/// Windows this wide get the compact bottom-left toast; narrower ones a
/// full-width toast floated above [bottomInset].
const studioToastWideBreakpoint = 1024.0;

/// Max width of the compact toast on a wide window.
const studioToastMaxWidth = 420.0;

/// Margin that anchors a floating toast. Wide: bottom-left, at most
/// [studioToastMaxWidth] wide, starting [leftInset] px from the left edge (the
/// creative pane in Review), so it never reaches a right-hand decision column
/// or side panel. Phone: full width, [bottomInset] above the bottom (a sticky
/// action bar).
EdgeInsets studioToastMargin(
  double windowWidth, {
  double leftInset = 0,
  double bottomInset = 0,
}) {
  if (windowWidth < studioToastWideBreakpoint) {
    return EdgeInsets.fromLTRB(16, 0, 16, bottomInset + 12);
  }
  final left = leftInset + 16;
  final right = (windowWidth - left - studioToastMaxWidth).clamp(
    16.0,
    double.infinity,
  );
  return EdgeInsets.fromLTRB(left, 0, right, bottomInset + 16);
}

/// Shows [bar] on the root messenger, replacing the one on screen.
void showStudioSnackBar(SnackBar bar) {
  studioMessengerKey.currentState
    ?..hideCurrentSnackBar()
    ..showSnackBar(bar);
}

/// Shows [text] as a floating toast anchored by [studioToastMargin];
/// [duration] longer for an error, [action] for a link or Undo.
void showStudioToast(
  String text, {
  Duration? duration,
  SnackBarAction? action,
  double leftInset = 0,
  double bottomInset = 0,
}) {
  final ctx = studioMessengerKey.currentContext;
  final width = ctx == null ? 1280.0 : MediaQuery.sizeOf(ctx).width;
  showStudioSnackBar(
    SnackBar(
      content: Text(text),
      action: action,
      behavior: SnackBarBehavior.floating,
      margin: studioToastMargin(
        width,
        leftInset: leftInset,
        bottomInset: bottomInset,
      ),
      duration: duration ?? const Duration(milliseconds: 4000),
    ),
  );
}

/// How long an error toast stays.
const studioErrorToastDuration = Duration(seconds: 6);
