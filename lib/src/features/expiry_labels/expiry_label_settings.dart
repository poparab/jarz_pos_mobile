import 'package:hive_flutter/hive_flutter.dart';

/// How the label bytes are spoken to the printer.
///
/// `tspl` is the label language most gap-sensing Bluetooth label printers
/// understand: the printer itself finds each gap and repeats the label, so
/// a long run never drifts. `escpos` is the receipt language, kept as a
/// fallback for a printer that ignores TSPL; it advances by a fixed pitch
/// (label height + gap) and can drift over a long run.
enum LabelPrinterLanguage { tspl, escpos }

/// Per-device label settings. Saved on the phone, not on the server: the
/// offsets describe how THIS printer holds the roll.
class ExpiryLabelSettings {
  const ExpiryLabelSettings({
    this.language = LabelPrinterLanguage.tspl,
    this.offsetXmm = 0,
    this.offsetYmm = 0,
    this.gapMm = 2,
    this.flip = false,
    this.lastCount = 10,
  });

  /// Fixed label size. Every expiry label is 40 x 12 mm.
  static const double widthMm = 40;
  static const double heightMm = 12;

  /// 203 dpi thermal heads print 8 dots per millimetre.
  static const int dotsPerMm = 8;
  static const int widthDots = 320; // 40 mm
  static const int heightDots = 96; // 12 mm

  static const double offsetStepMm = 0.5;
  static const double maxOffsetXmm = 8;
  static const double maxOffsetYmm = 4;
  static const int maxCount = 500;

  final LabelPrinterLanguage language;

  /// Positive moves the writing right; negative moves it left.
  final double offsetXmm;

  /// Positive moves the writing down; negative moves it up.
  final double offsetYmm;

  /// The blank gap between two labels on the roll.
  final double gapMm;

  /// Rotate the print 180° for a printer that feeds the roll the other way.
  final bool flip;

  /// The count used last time, offered again next time.
  final int lastCount;

  int get offsetXDots => (offsetXmm * dotsPerMm).round();
  int get offsetYDots => (offsetYmm * dotsPerMm).round();
  int get gapDots => (gapMm * dotsPerMm).round();

  ExpiryLabelSettings copyWith({
    LabelPrinterLanguage? language,
    double? offsetXmm,
    double? offsetYmm,
    double? gapMm,
    bool? flip,
    int? lastCount,
  }) {
    return ExpiryLabelSettings(
      language: language ?? this.language,
      offsetXmm: _clampD(
        offsetXmm ?? this.offsetXmm,
        -maxOffsetXmm,
        maxOffsetXmm,
      ),
      offsetYmm: _clampD(
        offsetYmm ?? this.offsetYmm,
        -maxOffsetYmm,
        maxOffsetYmm,
      ),
      gapMm: _clampD(gapMm ?? this.gapMm, 0, 10),
      flip: flip ?? this.flip,
      lastCount: (lastCount ?? this.lastCount).clamp(1, maxCount).toInt(),
    );
  }

  Map<String, dynamic> toJson() => {
    'language': language.name,
    'offsetXmm': offsetXmm,
    'offsetYmm': offsetYmm,
    'gapMm': gapMm,
    'flip': flip,
    'lastCount': lastCount,
  };

  factory ExpiryLabelSettings.fromJson(Map<dynamic, dynamic>? json) {
    if (json == null) return const ExpiryLabelSettings();
    double d(Object? v, double f) => v is num ? v.toDouble() : f;
    return const ExpiryLabelSettings().copyWith(
      language: json['language'] == 'escpos'
          ? LabelPrinterLanguage.escpos
          : LabelPrinterLanguage.tspl,
      offsetXmm: d(json['offsetXmm'], 0),
      offsetYmm: d(json['offsetYmm'], 0),
      gapMm: d(json['gapMm'], 2),
      flip: json['flip'] == true,
      lastCount: json['lastCount'] is int ? json['lastCount'] as int : 10,
    );
  }

  static double _clampD(double v, double lo, double hi) =>
      v < lo ? lo : (v > hi ? hi : v);
}

/// Hive-backed store for [ExpiryLabelSettings]. Feature-local box so this
/// feature ships without touching the app's core constants.
class ExpiryLabelSettingsStore {
  static const _boxName = 'expiry_label_prefs';
  static const _key = 'settings_v1';

  Future<Box> _box() async =>
      Hive.isBoxOpen(_boxName) ? Hive.box(_boxName) : Hive.openBox(_boxName);

  Future<ExpiryLabelSettings> load() async {
    try {
      final raw = (await _box()).get(_key);
      return ExpiryLabelSettings.fromJson(raw is Map ? raw : null);
    } catch (_) {
      return const ExpiryLabelSettings();
    }
  }

  static const _recentKey = 'recent_free_text_v1';
  static const maxRecent = 12;

  /// Free-text labels printed before, newest first, so "Savoyardi" is one tap
  /// rather than retyped every time.
  Future<List<List<String>>> loadRecent() async {
    try {
      final raw = (await _box()).get(_recentKey);
      if (raw is! List) return [];
      return [
        for (final e in raw)
          if (e is List) [for (final l in e) l.toString()],
      ];
    } catch (_) {
      return [];
    }
  }

  Future<void> saveRecent(List<List<String>> recent) async {
    try {
      await (await _box()).put(_recentKey, recent.take(maxRecent).toList());
    } catch (_) {}
  }

  Future<void> save(ExpiryLabelSettings s) async {
    try {
      await (await _box()).put(_key, s.toJson());
    } catch (_) {
      // Settings are a convenience; failing to save must never block a print.
    }
  }
}
