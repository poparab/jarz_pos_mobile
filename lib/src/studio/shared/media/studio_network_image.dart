import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../core/theme/studio_tokens.dart';
import 'media_strings.dart';

/// A network picture that never throws: a soft placeholder while it loads and
/// a grey box with an icon when it cannot load (no network, bad link, tests).
///
/// On the web the picture may come from another domain without CORS headers,
/// so it falls back to a plain `<img>` element when the canvas fetch fails.
class StudioNetworkImage extends StatelessWidget {
  const StudioNetworkImage({
    super.key,
    required this.url,
    this.fit = BoxFit.cover,
    this.width,
    this.height,
    this.showErrorLabel = false,
    this.errorIcon = Icons.image_outlined,
    this.maxDecodePx = studioDefaultMaxDecodePx,
  });

  final String? url;
  final BoxFit fit;
  final double? width;
  final double? height;

  /// Say "this picture will not load" under the icon (large views only).
  final bool showErrorLabel;
  final IconData errorIcon;

  /// The most pixels the longer side of the picture is decoded to. A tile
  /// never needs the original: the browser would hold it decoded at full size
  /// (a 4K picture is 33 MB or more), which is what killed iPhone tabs.
  final int maxDecodePx;

  @override
  Widget build(BuildContext context) {
    final u = url;
    // A video file is never an image: the decoder would pull the whole file.
    if (u == null || u.isEmpty || studioIsVideoUrl(u)) {
      return _placeholder(context);
    }
    return LayoutBuilder(
      builder: (context, box) {
        final cache = studioDecodeWidth(
          width: width,
          height: height,
          maxWidth: box.maxWidth,
          maxHeight: box.maxHeight,
          devicePixelRatio: MediaQuery.devicePixelRatioOf(context),
          maxDecodePx: maxDecodePx,
        );
        return Image.network(
          u,
          fit: fit,
          width: width,
          height: height,
          cacheWidth: cache,
          webHtmlElementStrategy: WebHtmlElementStrategy.fallback,
          gaplessPlayback: true,
          errorBuilder: (context, _, _) => _placeholder(context),
          frameBuilder: (context, child, frame, sync) {
            if (sync || frame != null) return child;
            return _box(const SizedBox.shrink());
          },
        );
      },
    );
  }

  Widget _box(Widget child) => SizedBox(
    width: width,
    height: height,
    child: ColoredBox(
      color: const Color(0xFFEDE8EC),
      child: Center(child: child),
    ),
  );

  Widget _placeholder(BuildContext context) {
    final label = showErrorLabel ? MediaStrings.of(context).couldNotShow : null;
    return _box(
      Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(errorIcon, color: StudioColors.plumMuted),
          if (label != null) ...[
            const SizedBox(height: StudioSpacing.sm),
            Text(
              label,
              textAlign: TextAlign.center,
              style: const TextStyle(color: StudioColors.plumMuted),
            ),
          ],
        ],
      ),
    );
  }
}

/// Default cap for the longer side of a decoded picture, in pixels.
const studioDefaultMaxDecodePx = 1024;

const _videoExtensions = {'.mp4', '.mov', '.m4v', '.webm', '.mkv', '.avi'};

/// True when [url] names a video file (by its path, not its query).
bool studioIsVideoUrl(String url) {
  final path = (Uri.tryParse(url)?.path ?? url).toLowerCase();
  final dot = path.lastIndexOf('.');
  return dot >= 0 && _videoExtensions.contains(path.substring(dot));
}

/// The width in pixels to decode a picture shown in a box of [width] x
/// [height] (logical; null means the box is whatever the parent allows,
/// [maxWidth] x [maxHeight]). Uses the longer side of the box so a cover crop
/// stays sharp, at most 2x the screen density, never above [maxDecodePx].
/// Null (decode as is) only when the box has no finite size at all.
int? studioDecodeWidth({
  required double? width,
  required double? height,
  required double maxWidth,
  required double maxHeight,
  required double devicePixelRatio,
  int maxDecodePx = studioDefaultMaxDecodePx,
}) {
  // A box may be asked for as double.infinity (fill the parent).
  final w = (width != null && width.isFinite)
      ? width
      : (maxWidth.isFinite ? maxWidth : null);
  final h = (height != null && height.isFinite)
      ? height
      : (maxHeight.isFinite ? maxHeight : null);
  final side = [?w, ?h].fold<double>(0, math.max);
  if (side <= 0) return maxDecodePx;
  final px = (side * math.min(devicePixelRatio, 2.0)).ceil();
  return math.min(px, maxDecodePx);
}
