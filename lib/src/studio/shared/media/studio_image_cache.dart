import 'package:flutter/painting.dart';

/// Keeps the decoded pictures of the Studio web app small. The Flutter default
/// is 1000 pictures or 100 MB; a phone browser (iOS Safari holds a tab to about
/// 1 to 1.5 GB, CanvasKit included) is killed well before that on a busy Plan
/// week. Oldest pictures leave first and reload on demand.
void capStudioImageCache(
  ImageCache cache, {
  int maxBytes = 48 << 20,
  int maxImages = 120,
}) {
  cache
    ..maximumSizeBytes = maxBytes
    ..maximumSize = maxImages;
}
