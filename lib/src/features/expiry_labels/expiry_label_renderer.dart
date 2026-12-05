import 'dart:convert';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/painting.dart';

import 'expiry_label_settings.dart';

/// Draws the label as a bitmap and wraps it in printer bytes.
///
/// The label is always a picture, never printer fonts: the same pixels go to
/// a TSPL label printer and an ESC/POS receipt printer, and the preview on
/// screen is drawn from the same code.
class ExpiryLabelRenderer {
  const ExpiryLabelRenderer._();

  static const int _w = ExpiryLabelSettings.widthDots;
  static const int _h = ExpiryLabelSettings.heightDots;

  /// Side margin inside the label, so a slightly off-centre roll does not
  /// clip the first or last letter.
  static const double _sideMargin = 10;

  static final RegExp _arabic = RegExp('[؀-ۿ]');

  /// Paints the four lines upright into a [_w] x [_h] box at the canvas
  /// origin. [frame] adds the label outline, for the alignment test.
  ///
  /// The first [spacedLines] lines (the expiry dates) get a little letter
  /// spacing; free-text labels pass 0. Arabic lines are laid out right to
  /// left in the bundled Tajawal font.
  static void paintContent(
    Canvas canvas,
    List<String> lines, {
    bool frame = false,
    int spacedLines = 2,
  }) {
    if (lines.isEmpty) lines = const [' '];
    final rowH = _h / lines.length;
    const maxW = _w - 2 * _sideMargin;
    for (var i = 0; i < lines.length; i++) {
      // The two date lines are the ones that matter; they get the heaviest
      // weight and a little letter spacing, as on the labels in use today.
      final isDate = i < spacedLines;
      final isArabic = _arabic.hasMatch(lines[i]);
      var size = rowH - 1;
      late TextPainter tp;
      while (true) {
        tp = TextPainter(
          text: TextSpan(
            text: lines[i],
            style: TextStyle(
              color: const Color(0xFF000000),
              // Inter ships inside the app, so every phone draws the same
              // glyphs whatever its system font.
              fontFamily: isArabic ? 'Tajawal' : 'Inter',
              fontFamilyFallback: const ['Tajawal', 'Inter'],
              fontSize: size,
              height: 1.0,
              fontWeight: FontWeight.w700,
              letterSpacing: isDate ? 1.2 : 0,
            ),
          ),
          textDirection: isArabic ? TextDirection.rtl : TextDirection.ltr,
          maxLines: 1,
        )..layout();
        if (tp.width <= maxW || size <= 8) break;
        size -= 0.5;
      }
      final x = (_w - tp.width) / 2;
      final y = i * rowH + (rowH - tp.height) / 2;
      tp.paint(canvas, Offset(x, y));
    }
    if (frame) {
      final p = Paint()
        ..color = const Color(0xFF000000)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2;
      canvas.drawRect(const Rect.fromLTWH(1, 1, _w - 2.0, _h - 2.0), p);
    }
  }

  /// Renders a [canvasW] x [canvasH] monochrome bitmap, 1 = black, rows
  /// padded to whole bytes. The label box sits at ([boxX], [boxY]) in head
  /// coordinates and is rotated 180° about its own centre when [flip].
  static Future<Uint8List> renderMono({
    required List<String> lines,
    required int canvasW,
    required int canvasH,
    required int boxX,
    required int boxY,
    bool flip = false,
    bool frame = false,
    int spacedLines = 2,
  }) async {
    final recorder = ui.PictureRecorder();
    final canvas = Canvas(recorder);
    canvas.drawRect(
      Rect.fromLTWH(0, 0, canvasW.toDouble(), canvasH.toDouble()),
      Paint()..color = const Color(0xFFFFFFFF),
    );
    canvas.save();
    canvas.translate(boxX.toDouble(), boxY.toDouble());
    if (flip) {
      canvas.translate(_w.toDouble(), _h.toDouble());
      canvas.rotate(math.pi);
    }
    paintContent(canvas, lines, frame: frame, spacedLines: spacedLines);
    canvas.restore();
    final img = await recorder.endRecording().toImage(canvasW, canvasH);
    final data = await img.toByteData(format: ui.ImageByteFormat.rawRgba);
    return packMono(data!.buffer.asUint8List(), canvasW, canvasH);
  }

  /// RGBA -> 1 bit per dot, MSB first, 1 = black.
  static Uint8List packMono(Uint8List rgba, int w, int h) {
    final rowBytes = (w + 7) >> 3;
    final out = Uint8List(rowBytes * h);
    for (var y = 0; y < h; y++) {
      for (var x = 0; x < w; x++) {
        final i = (y * w + x) * 4;
        final a = rgba[i + 3];
        // Transparent counts as paper; blend against white before the cut.
        final lum =
            255 -
            ((255 -
                        (0.299 * rgba[i] +
                            0.587 * rgba[i + 1] +
                            0.114 * rgba[i + 2])) *
                    a /
                    255)
                .round();
        if (lum < 150) {
          out[y * rowBytes + (x >> 3)] |= 0x80 >> (x & 7);
        }
      }
    }
    return out;
  }

  // ---------------------------------------------------------------------------
  // TSPL
  // ---------------------------------------------------------------------------

  /// Builds a TSPL job printing [count] copies of the label.
  ///
  /// The printer handles the gap and the repeat itself (`PRINT 1,n`), so the
  /// job is a few kilobytes whatever the count, and labels never drift.
  /// Offsets are in head dots: positive ones place the bitmap, negative ones
  /// are already baked into the bitmap (TSPL coordinates cannot be negative).
  static Future<Uint8List> buildTsplJob({
    required List<String> lines,
    required ExpiryLabelSettings settings,
    required int count,
    bool frame = false,
    int spacedLines = 2,
  }) async {
    final hx = settings.flip ? -settings.offsetXDots : settings.offsetXDots;
    final hy = settings.flip ? -settings.offsetYDots : settings.offsetYDots;
    final mono = await renderMono(
      lines: lines,
      canvasW: _w,
      canvasH: _h,
      boxX: math.min(hx, 0),
      boxY: math.min(hy, 0),
      flip: settings.flip,
      frame: frame,
      spacedLines: spacedLines,
    );
    return tsplBytes(
      mono: mono,
      widthDots: _w,
      heightDots: _h,
      x: math.max(hx, 0),
      y: math.max(hy, 0),
      count: count,
      gapMm: settings.gapMm,
    );
  }

  /// Pure byte assembly, separated so tests can check it without a canvas.
  static Uint8List tsplBytes({
    required Uint8List mono,
    required int widthDots,
    required int heightDots,
    required int x,
    required int y,
    required int count,
    required double gapMm,
  }) {
    final rowBytes = (widthDots + 7) >> 3;
    final b = BytesBuilder();
    void cmd(String s) => b.add(ascii.encode('$s\r\n'));
    cmd(
      'SIZE ${_mm(ExpiryLabelSettings.widthMm)} mm,${_mm(ExpiryLabelSettings.heightMm)} mm',
    );
    cmd('GAP ${_mm(gapMm)} mm,0 mm');
    cmd('DIRECTION 0');
    cmd('REFERENCE 0,0');
    cmd('CLS');
    b.add(ascii.encode('BITMAP $x,$y,$rowBytes,$heightDots,0,'));
    // TSPL bitmaps print a 0 bit as black: invert the 1 = black buffer.
    final inverted = Uint8List(mono.length);
    for (var i = 0; i < mono.length; i++) {
      inverted[i] = (~mono[i]) & 0xFF;
    }
    b.add(inverted);
    b.add(ascii.encode('\r\n'));
    cmd('PRINT 1,$count');
    return b.toBytes();
  }

  // ---------------------------------------------------------------------------
  // ESC/POS (fallback)
  // ---------------------------------------------------------------------------

  /// Builds an ESC/POS job for [count] labels: one raster per label, the
  /// label centred on a [headWidthDots] wide head, then a feed of the gap.
  static Future<Uint8List> buildEscPosJob({
    required List<String> lines,
    required ExpiryLabelSettings settings,
    required int count,
    required int headWidthDots,
    bool frame = false,
    int spacedLines = 2,
  }) async {
    final headW = (headWidthDots ~/ 8) * 8;
    final hx = settings.flip ? -settings.offsetXDots : settings.offsetXDots;
    final hy = settings.flip ? -settings.offsetYDots : settings.offsetYDots;
    final mono = await renderMono(
      lines: lines,
      canvasW: headW,
      canvasH: _h,
      boxX: (headW - _w) ~/ 2 + hx,
      boxY: hy,
      flip: settings.flip,
      frame: frame,
      spacedLines: spacedLines,
    );
    return escPosBytes(
      mono: mono,
      widthDots: headW,
      heightDots: _h,
      count: count,
      gapDots: settings.gapDots,
    );
  }

  static Uint8List escPosBytes({
    required Uint8List mono,
    required int widthDots,
    required int heightDots,
    required int count,
    required int gapDots,
  }) {
    final rowBytes = (widthDots + 7) >> 3;
    final b = BytesBuilder();
    b.add(const [0x1B, 0x40]); // ESC @ reset
    b.add(const [0x1B, 0x33, 0x00]); // ESC 3 0: no extra line spacing
    for (var i = 0; i < count; i++) {
      b.add([
        0x1D, 0x76, 0x30, 0x00, // GS v 0, normal density
        rowBytes & 0xFF, (rowBytes >> 8) & 0xFF,
        heightDots & 0xFF, (heightDots >> 8) & 0xFF,
      ]);
      b.add(mono);
      if (gapDots > 0) b.add([0x1B, 0x4A, gapDots.clamp(0, 255)]); // ESC J n
    }
    b.add(const [0x1B, 0x32]); // ESC 2: default line spacing
    return b.toBytes();
  }

  static String _mm(double v) =>
      v == v.roundToDouble() ? v.toInt().toString() : v.toStringAsFixed(1);
}
