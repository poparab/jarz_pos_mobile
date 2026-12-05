import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart' show DateFormat;

import '../../core/constants/app_routes.dart';
import '../printing/pos_printer_provider.dart';
import '../printing/pos_printer_service.dart'
    if (dart.library.html) '../printing/pos_printer_service_web.dart';
import 'expiry_label_renderer.dart';
import 'expiry_label_rules.dart';
import 'expiry_label_settings.dart';
import 'expiry_label_strings.dart';

/// Prints 40 x 12 mm expiry labels on the shop's Bluetooth printer.
///
/// The operator chooses three things — product type, production day (from
/// yesterday / today / tomorrow) and a count. Nothing is typed: the expiry
/// date and its year are computed, which is what stopped labels reading
/// 2026 for a 2027 expiry.
class ExpiryLabelScreen extends ConsumerStatefulWidget {
  const ExpiryLabelScreen({super.key, this.store, this.now});

  /// Test seams.
  final ExpiryLabelSettingsStore? store;
  final DateTime Function()? now;

  static Route<void> route() =>
      MaterialPageRoute(builder: (_) => const ExpiryLabelScreen());

  @override
  ConsumerState<ExpiryLabelScreen> createState() => _ExpiryLabelScreenState();
}

class _ExpiryLabelScreenState extends ConsumerState<ExpiryLabelScreen> {
  late final ExpiryLabelSettingsStore _store =
      widget.store ?? ExpiryLabelSettingsStore();

  ExpiryLabelSettings _settings = const ExpiryLabelSettings();
  ExpiryProduct _product = ExpiryProduct.standard;
  int _dayShift = 0; // -1 yesterday, 0 today, +1 tomorrow
  int _count = 10;
  bool _printing = false;

  // Free-text mode: labels for stored items (cake bases, Savoyardi, ...).
  bool _freeText = false;
  final List<TextEditingController> _lineCtrls = List.generate(
    4,
    (_) => TextEditingController(),
  );
  bool _addDate = false;
  List<List<String>> _recent = const [];

  @override
  void initState() {
    super.initState();
    for (final c in _lineCtrls) {
      c.addListener(_onTextChanged);
    }
    _store.load().then((s) {
      if (!mounted) return;
      setState(() {
        _settings = s;
        _count = s.lastCount;
      });
    });
    _store.loadRecent().then((r) {
      if (!mounted) return;
      setState(() => _recent = r);
    });
  }

  @override
  void dispose() {
    for (final c in _lineCtrls) {
      c.dispose();
    }
    super.dispose();
  }

  void _onTextChanged() => setState(() {});

  /// With a date line, only three text lines fit.
  int get _textLineCount => _addDate ? 3 : 4;

  List<String> get _typedLines => [
    for (final c in _lineCtrls.take(_textLineCount))
      if (c.text.trim().isNotEmpty) c.text.trim(),
  ];

  List<String> get _freeLines => [
    ..._typedLines,
    if (_addDate)
      'Date: ${formatLabelDate(_today.add(Duration(days: _dayShift)))}',
  ];

  List<String> get _lines => _freeText ? _freeLines : _content.lines;
  int get _spacedLines => _freeText ? 0 : 2;

  void _useRecent(List<String> lines) {
    for (var i = 0; i < _lineCtrls.length; i++) {
      _lineCtrls[i].text = i < lines.length ? lines[i] : '';
    }
  }

  void _clearText() {
    for (final c in _lineCtrls) {
      c.clear();
    }
  }

  void _remember(List<String> typed) {
    if (typed.isEmpty) return;
    final key = typed.join('\n');
    final next = [
      typed,
      for (final r in _recent)
        if (r.join('\n') != key) r,
    ].take(ExpiryLabelSettingsStore.maxRecent).toList();
    setState(() => _recent = next);
    _store.saveRecent(next);
  }

  DateTime get _today => dateOnly((widget.now ?? DateTime.now)());

  ExpiryLabelContent get _content => ExpiryLabelContent.forProduct(
    _product,
    _today.add(Duration(days: _dayShift)),
  );

  void _updateSettings(ExpiryLabelSettings s) {
    setState(() => _settings = s);
    _store.save(s);
  }

  void _setCount(int n) {
    setState(() => _count = n.clamp(1, ExpiryLabelSettings.maxCount).toInt());
  }

  Future<void> _print({bool alignmentTest = false}) async {
    final s = ExpiryLabelStrings.of(context);
    final printer = ref.read(posPrinterServiceProvider);
    final messenger = ScaffoldMessenger.of(context);
    if (!printer.isConnected && !printer.isClassicConnected) {
      messenger.showSnackBar(SnackBar(content: Text(s.notConnected)));
      return;
    }
    final count = alignmentTest ? 1 : _count;
    var lines = _lines;
    if (lines.isEmpty) {
      if (!alignmentTest) {
        messenger.showSnackBar(SnackBar(content: Text(s.emptyText)));
        return;
      }
      lines = _content.lines;
    }
    final typed = _freeText ? _typedLines : const <String>[];
    final spaced = _spacedLines;
    if (!alignmentTest && count > 100) {
      final ok = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: Text(s.bigRunConfirm(count)),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: Text(s.cancel),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: Text(s.confirm),
            ),
          ],
        ),
      );
      if (ok != true || !mounted) return;
    }

    setState(() => _printing = true);
    var result = PrintResult.success;
    try {
      if (_settings.language == LabelPrinterLanguage.tspl) {
        final bytes = await ExpiryLabelRenderer.buildTsplJob(
          lines: lines,
          settings: _settings,
          count: count,
          frame: alignmentTest,
          spacedLines: spaced,
        );
        result = await printer.printRawJob(bytes);
      } else {
        // ESC/POS repeats the raster per label, so send it in small batches
        // rather than one multi-megabyte job.
        const batch = 20;
        for (var sent = 0; sent < count && result == PrintResult.success;) {
          final n = (count - sent).clamp(1, batch).toInt();
          final bytes = await ExpiryLabelRenderer.buildEscPosJob(
            lines: lines,
            settings: _settings,
            count: n,
            headWidthDots: printer.rasterWidthDots,
            frame: alignmentTest,
            spacedLines: spaced,
          );
          result = await printer.printRawJob(bytes);
          sent += n;
        }
      }
    } catch (_) {
      result = PrintResult.failed;
    }
    if (!mounted) return;
    setState(() => _printing = false);
    if (result == PrintResult.success) {
      if (!alignmentTest) {
        _updateSettings(_settings.copyWith(lastCount: count));
        _remember(typed);
      }
      messenger.showSnackBar(SnackBar(content: Text(s.printed(count))));
    } else {
      messenger.showSnackBar(
        SnackBar(
          content: Text(
            result == PrintResult.disconnected ? s.notConnected : s.printFailed,
          ),
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = ExpiryLabelStrings.of(context);
    final printer = ref.watch(posPrinterServiceProvider);
    final connected = printer.isConnected || printer.isClassicConnected;
    final content = _content;
    final theme = Theme.of(context);
    final dateFmt = DateFormat('d MMM yyyy', 'en');

    return Scaffold(
      appBar: AppBar(
        title: Text(s.title),
        actions: [
          IconButton(
            key: const ValueKey('expiry-label-settings'),
            tooltip: s.settingsTitle,
            icon: const Icon(Icons.tune),
            onPressed: _openSettings,
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
        children: [
          if (!connected)
            Card(
              color: Colors.red.withValues(alpha: 0.08),
              child: ListTile(
                leading: const Icon(Icons.print, color: Colors.red),
                title: Text(s.notConnected),
                trailing: TextButton(
                  onPressed: () => context.push(AppRoutes.printers),
                  child: Text(s.connectPrinter),
                ),
              ),
            ),
          const SizedBox(height: 4),
          SegmentedButton<bool>(
            key: const ValueKey('label-mode'),
            segments: [
              ButtonSegment(
                value: false,
                icon: const Icon(Icons.event_available),
                label: Text(s.modeExpiry),
              ),
              ButtonSegment(
                value: true,
                icon: const Icon(Icons.label_outline),
                label: Text(s.modeFreeText),
              ),
            ],
            selected: {_freeText},
            showSelectedIcon: false,
            onSelectionChanged: (v) => setState(() => _freeText = v.first),
          ),
          if (_freeText)
            ..._freeTextSection(s, theme)
          else ...[
            _Heading(s.productHeading),
            SegmentedButton<ExpiryProduct>(
              key: const ValueKey('expiry-label-product'),
              segments: [
                for (final p in ExpiryProduct.values)
                  ButtonSegment(value: p, label: Text(s.product(p))),
              ],
              selected: {_product},
              showSelectedIcon: false,
              onSelectionChanged: (v) {
                setState(() => _product = v.first);
              },
            ),
            Padding(
              padding: const EdgeInsets.only(top: 4),
              child: Text(
                s.productHint(_product),
                style: theme.textTheme.bodySmall,
              ),
            ),
            _Heading(s.productionDayHeading),
            SegmentedButton<int>(
              key: const ValueKey('expiry-label-day'),
              segments: [
                ButtonSegment(value: -1, label: Text(s.yesterday)),
                ButtonSegment(value: 0, label: Text(s.today)),
                ButtonSegment(value: 1, label: Text(s.tomorrow)),
              ],
              selected: {_dayShift},
              showSelectedIcon: false,
              onSelectionChanged: (v) {
                setState(() => _dayShift = v.first);
              },
            ),
          ],
          _Heading(s.previewHeading),
          _LabelPreview(
            lines: _lines,
            spacedLines: _spacedLines,
            offsetXmm: _settings.offsetXmm,
            offsetYmm: _settings.offsetYmm,
          ),
          const SizedBox(height: 8),
          if (!_freeText)
            Text(
              s.checkLine(
                dateFmt.format(content.productionDate),
                dateFmt.format(content.expiryDate),
              ),
              key: const ValueKey('expiry-label-check-line'),
              textAlign: TextAlign.center,
              style: theme.textTheme.titleSmall?.copyWith(
                fontWeight: FontWeight.w700,
              ),
            ),
          _Heading(s.positionHeading),
          Text(s.positionHint, style: theme.textTheme.bodySmall),
          const SizedBox(height: 8),
          // Physical directions: keep left on the left in Arabic too.
          Directionality(
            textDirection: TextDirection.ltr,
            child: Column(
              children: [
                _Nudger(
                  label: s.horizontal,
                  value: s.mm(_settings.offsetXmm),
                  lessIcon: Icons.chevron_left,
                  lessTooltip: s.left,
                  moreIcon: Icons.chevron_right,
                  moreTooltip: s.right,
                  onLess: () => _updateSettings(
                    _settings.copyWith(
                      offsetXmm:
                          _settings.offsetXmm -
                          ExpiryLabelSettings.offsetStepMm,
                    ),
                  ),
                  onMore: () => _updateSettings(
                    _settings.copyWith(
                      offsetXmm:
                          _settings.offsetXmm +
                          ExpiryLabelSettings.offsetStepMm,
                    ),
                  ),
                ),
                _Nudger(
                  label: s.vertical,
                  value: s.mm(_settings.offsetYmm),
                  lessIcon: Icons.remove,
                  lessTooltip: s.up,
                  moreIcon: Icons.add,
                  moreTooltip: s.down,
                  onLess: () => _updateSettings(
                    _settings.copyWith(
                      offsetYmm:
                          _settings.offsetYmm -
                          ExpiryLabelSettings.offsetStepMm,
                    ),
                  ),
                  onMore: () => _updateSettings(
                    _settings.copyWith(
                      offsetYmm:
                          _settings.offsetYmm +
                          ExpiryLabelSettings.offsetStepMm,
                    ),
                  ),
                ),
              ],
            ),
          ),
          if (_settings.offsetXmm != 0 || _settings.offsetYmm != 0)
            Align(
              alignment: AlignmentDirectional.centerEnd,
              child: TextButton.icon(
                onPressed: () => _updateSettings(
                  _settings.copyWith(offsetXmm: 0, offsetYmm: 0),
                ),
                icon: const Icon(Icons.restart_alt),
                label: Text(s.reset),
              ),
            ),
          _Heading(s.countHeading),
          Directionality(
            textDirection: TextDirection.ltr,
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                OutlinedButton(
                  onPressed: () => _setCount(_count - 10),
                  child: const Text('-10'),
                ),
                IconButton.outlined(
                  onPressed: () => _setCount(_count - 1),
                  icon: const Icon(Icons.remove),
                ),
                SizedBox(
                  width: 72,
                  child: Text(
                    '$_count',
                    key: const ValueKey('expiry-label-count'),
                    textAlign: TextAlign.center,
                    style: theme.textTheme.headlineMedium?.copyWith(
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ),
                IconButton.outlined(
                  onPressed: () => _setCount(_count + 1),
                  icon: const Icon(Icons.add),
                ),
                OutlinedButton(
                  onPressed: () => _setCount(_count + 10),
                  child: const Text('+10'),
                ),
              ],
            ),
          ),
          const SizedBox(height: 8),
          Wrap(
            alignment: WrapAlignment.center,
            spacing: 8,
            children: [
              for (final n in const [10, 20, 50, 100])
                ChoiceChip(
                  label: Text('$n'),
                  selected: _count == n,
                  onSelected: (_) => _setCount(n),
                ),
            ],
          ),
        ],
      ),
      bottomNavigationBar: SafeArea(
        minimum: const EdgeInsets.fromLTRB(16, 8, 16, 12),
        child: SizedBox(
          height: 56,
          child: FilledButton.icon(
            key: const ValueKey('expiry-label-print'),
            onPressed: _printing ? null : () => _print(),
            icon: _printing
                ? const SizedBox(
                    width: 20,
                    height: 20,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : const Icon(Icons.print),
            label: Text(
              _printing ? s.printing : s.printButton(_count),
              style: const TextStyle(fontSize: 18),
            ),
          ),
        ),
      ),
    );
  }

  List<Widget> _freeTextSection(ExpiryLabelStrings s, ThemeData theme) {
    return [
      if (_recent.isNotEmpty) ...[
        _Heading(s.recentHeading),
        Wrap(
          spacing: 8,
          runSpacing: 4,
          children: [
            for (final r in _recent)
              ActionChip(
                label: Text(r.join(' · '), overflow: TextOverflow.ellipsis),
                onPressed: () => _useRecent(r),
              ),
          ],
        ),
      ],
      _Heading(s.textHeading),
      for (var i = 0; i < _textLineCount; i++)
        Padding(
          padding: const EdgeInsets.only(bottom: 8),
          child: TextField(
            key: ValueKey('label-line-$i'),
            controller: _lineCtrls[i],
            maxLength: 40,
            textInputAction: i < _textLineCount - 1
                ? TextInputAction.next
                : TextInputAction.done,
            decoration: InputDecoration(
              labelText: s.lineHint(i + 1),
              border: const OutlineInputBorder(),
              isDense: true,
              counterText: '',
            ),
          ),
        ),
      Row(
        children: [
          Expanded(child: Text(s.textHint, style: theme.textTheme.bodySmall)),
          TextButton(onPressed: _clearText, child: Text(s.clearText)),
        ],
      ),
      SwitchListTile(
        key: const ValueKey('label-add-date'),
        contentPadding: EdgeInsets.zero,
        value: _addDate,
        title: Text(s.addDate),
        onChanged: (v) => setState(() => _addDate = v),
      ),
      if (_addDate)
        SegmentedButton<int>(
          segments: [
            ButtonSegment(value: -1, label: Text(s.yesterday)),
            ButtonSegment(value: 0, label: Text(s.today)),
            ButtonSegment(value: 1, label: Text(s.tomorrow)),
          ],
          selected: {_dayShift},
          showSelectedIcon: false,
          onSelectionChanged: (v) => setState(() => _dayShift = v.first),
        ),
    ];
  }

  Future<void> _openSettings() async {
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setSheet) {
          final s = ExpiryLabelStrings.of(ctx);
          void apply(ExpiryLabelSettings next) {
            _updateSettings(next);
            setSheet(() {});
          }

          return SafeArea(
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    s.settingsTitle,
                    style: Theme.of(ctx).textTheme.titleLarge,
                  ),
                  _Heading(s.languageHeading),
                  for (final l in LabelPrinterLanguage.values)
                    RadioListTile<LabelPrinterLanguage>(
                      value: l,
                      // ignore: deprecated_member_use
                      groupValue: _settings.language,
                      title: Text(s.language(l)),
                      contentPadding: EdgeInsets.zero,
                      // ignore: deprecated_member_use
                      onChanged: (v) => apply(_settings.copyWith(language: v)),
                    ),
                  Text(
                    s.languageHint,
                    style: Theme.of(ctx).textTheme.bodySmall,
                  ),
                  const SizedBox(height: 8),
                  SwitchListTile(
                    value: _settings.flip,
                    contentPadding: EdgeInsets.zero,
                    title: Text(s.flip),
                    subtitle: Text(s.flipHint),
                    onChanged: (v) => apply(_settings.copyWith(flip: v)),
                  ),
                  _Heading(s.gapHeading),
                  Directionality(
                    textDirection: TextDirection.ltr,
                    child: _Nudger(
                      label: s.gapHeading,
                      value: s.mm(_settings.gapMm).replaceFirst('+', ''),
                      lessIcon: Icons.remove,
                      lessTooltip: '-',
                      moreIcon: Icons.add,
                      moreTooltip: '+',
                      onLess: () => apply(
                        _settings.copyWith(gapMm: _settings.gapMm - 0.5),
                      ),
                      onMore: () => apply(
                        _settings.copyWith(gapMm: _settings.gapMm + 0.5),
                      ),
                    ),
                  ),
                  const SizedBox(height: 12),
                  OutlinedButton.icon(
                    key: const ValueKey('expiry-label-test-print'),
                    onPressed: () => _print(alignmentTest: true),
                    icon: const Icon(Icons.print_outlined),
                    label: Text(s.testPrint),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    s.testPrintHint,
                    style: Theme.of(ctx).textTheme.bodySmall,
                  ),
                  const SizedBox(height: 12),
                  FilledButton(
                    onPressed: () => Navigator.pop(ctx),
                    child: Text(s.done),
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }
}

class _Heading extends StatelessWidget {
  const _Heading(this.text);
  final String text;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(top: 18, bottom: 8),
    child: Text(
      text,
      style: Theme.of(
        context,
      ).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700),
    ),
  );
}

/// The label drawn to scale, with the writing shifted by the saved offsets
/// and clipped at the label's edges, so what is cut off on screen is what the
/// printer will cut off.
class _LabelPreview extends StatelessWidget {
  const _LabelPreview({
    required this.lines,
    required this.spacedLines,
    required this.offsetXmm,
    required this.offsetYmm,
  });

  final List<String> lines;
  final int spacedLines;
  final double offsetXmm;
  final double offsetYmm;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 380),
        child: AspectRatio(
          aspectRatio:
              ExpiryLabelSettings.widthMm / ExpiryLabelSettings.heightMm,
          child: LayoutBuilder(
            builder: (context, c) {
              final pxPerMm = c.maxWidth / ExpiryLabelSettings.widthMm;
              return Directionality(
                textDirection: TextDirection.ltr,
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(6),
                    border: Border.all(color: Colors.grey.shade500, width: 1.5),
                    boxShadow: const [
                      BoxShadow(color: Color(0x22000000), blurRadius: 4),
                    ],
                  ),
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(6),
                    // Drawn by the same code that draws the printed bitmap,
                    // synchronously, so it can never show a stale date.
                    child: Transform.translate(
                      offset: Offset(offsetXmm * pxPerMm, offsetYmm * pxPerMm),
                      child: CustomPaint(
                        size: Size.infinite,
                        painter: _LabelPainter(lines, spacedLines),
                      ),
                    ),
                  ),
                ),
              );
            },
          ),
        ),
      ),
    );
  }
}

class _Nudger extends StatelessWidget {
  const _Nudger({
    required this.label,
    required this.value,
    required this.lessIcon,
    required this.lessTooltip,
    required this.moreIcon,
    required this.moreTooltip,
    required this.onLess,
    required this.onMore,
  });

  final String label;
  final String value;
  final IconData lessIcon;
  final String lessTooltip;
  final IconData moreIcon;
  final String moreTooltip;
  final VoidCallback onLess;
  final VoidCallback onMore;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 2),
      child: Row(
        children: [
          Expanded(child: Text(label)),
          IconButton.outlined(
            tooltip: lessTooltip,
            onPressed: onLess,
            icon: Icon(lessIcon),
          ),
          SizedBox(
            width: 76,
            child: Text(
              value,
              textAlign: TextAlign.center,
              style: const TextStyle(fontWeight: FontWeight.w700),
            ),
          ),
          IconButton.outlined(
            tooltip: moreTooltip,
            onPressed: onMore,
            icon: Icon(moreIcon),
          ),
        ],
      ),
    );
  }
}

class _LabelPainter extends CustomPainter {
  _LabelPainter(this.lines, this.spacedLines);
  final List<String> lines;
  final int spacedLines;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.scale(size.width / ExpiryLabelSettings.widthDots);
    ExpiryLabelRenderer.paintContent(canvas, lines, spacedLines: spacedLines);
  }

  @override
  bool shouldRepaint(_LabelPainter old) =>
      old.spacedLines != spacedLines || !_sameLines(old.lines, lines);

  static bool _sameLines(List<String> a, List<String> b) {
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (a[i] != b[i]) return false;
    }
    return true;
  }
}
