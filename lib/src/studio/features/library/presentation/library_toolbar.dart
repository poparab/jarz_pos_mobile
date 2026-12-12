import 'dart:async';

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/theme/studio_tokens.dart';
import '../../../data/models/studio_enums.dart';
import '../../../data/models/studio_models.dart';
import '../../../shared/hide_stories.dart';
import '../../../shared/studio_chips.dart';
import '../../frame/frame_search.dart';
import '../../paid_cycle/paid_cycle_data.dart' show canDecideAdsProvider;
import '../../paid_cycle/paid_cycle_strings.dart';
import '../../pieces/pieces_strings.dart';
import '../../settings/data/settings_repository.dart';
import '../library_query.dart';
import '../library_strings.dart';

/// The address to hand to someone: on the web the page's own address with the
/// app route after the `#`; elsewhere the route itself.
String libraryShareUrl(String location, {Uri? base}) {
  final b = base ?? (kIsWeb ? Uri.base : null);
  if (b == null) return location;
  final root = Uri(
    scheme: b.scheme,
    host: b.host,
    port: b.hasPort ? b.port : null,
    path: b.path,
  ).toString();
  final clean = root;
  return '$clean#$location';
}

/// View switch, usage chips with counts, the filters, search and the Stories
/// chip. Every choice changes the address (`query.toLocation`), so the list
/// on screen is always the list in the link.
class LibraryToolbar extends ConsumerStatefulWidget {
  const LibraryToolbar({
    super.key,
    required this.query,
    required this.selectedId,
    required this.counts,
  });

  final LibraryQuery query;
  final String? selectedId;

  /// The chip counts of the list on screen, null until it loads.
  final LibraryCounts? counts;

  @override
  ConsumerState<LibraryToolbar> createState() => _LibraryToolbarState();
}

class _LibraryToolbarState extends ConsumerState<LibraryToolbar> {
  /// The last counts seen, so the chips do not blink while a list reloads.
  LibraryCounts? _counts;

  @override
  Widget build(BuildContext context) {
    _counts = widget.counts ?? _counts;
    final t = LibraryStrings.of(context);
    final q = widget.query;
    final ads = q.view == LibraryView.ads;
    final winning = q.view == LibraryView.winning;
    final canWin = ref.watch(canDecideAdsProvider);
    final pc = PaidCycleStrings.of(context);
    void go(LibraryQuery next) =>
        context.go(next.toLocation(pieceId: widget.selectedId));

    final chips = <Widget>[
      for (final f in LibraryFlag.values)
        Padding(
          padding: const EdgeInsetsDirectional.only(end: StudioSpacing.sm),
          child: StudioChoiceChip(
            key: ValueKey('library-chip-${f.name}'),
            label: Text(
              _counts == null ? t.flag(f) : '${t.flag(f)} ${f.count(_counts!)}',
            ),
            selected: q.flag == f,
            onSelected: (_) => go(q.copyWith(flag: f)),
          ),
        ),
    ];

    return Padding(
      padding: const EdgeInsets.fromLTRB(
        StudioSpacing.gutter,
        StudioSpacing.sm,
        StudioSpacing.gutter,
        0,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: SegmentedButton<LibraryView>(
              key: const ValueKey('library-view'),
              showSelectedIcon: false,
              segments: [
                ButtonSegment(
                  value: LibraryView.all,
                  label: Text(
                    t.viewAll,
                    key: const ValueKey('library-view-all'),
                  ),
                ),
                ButtonSegment(
                  value: LibraryView.ads,
                  label: Text(
                    t.viewAds,
                    key: const ValueKey('library-view-ads'),
                  ),
                ),
                if (canWin || winning)
                  ButtonSegment(
                    value: LibraryView.winning,
                    label: Text(
                      pc.viewWinning,
                      key: const ValueKey('library-view-winning'),
                    ),
                  ),
              ],
              selected: {q.view},
              onSelectionChanged: (v) => go(
                q.copyWith(
                  view: v.first,
                  flag: q.flag == LibraryFlag.refused ? LibraryFlag.all : null,
                ),
              ),
            ),
          ),
          if (winning) ...[
            const SizedBox(height: StudioSpacing.xs),
          ] else if (!ads) ...[
            const SizedBox(height: StudioSpacing.sm),
            SingleChildScrollView(
              key: const ValueKey('library-chips'),
              scrollDirection: Axis.horizontal,
              child: Row(children: chips),
            ),
          ] else
            Padding(
              padding: const EdgeInsets.only(top: StudioSpacing.xs),
              child: Text(
                t.adsIntro,
                key: const ValueKey('library-ads-intro'),
                style: Theme.of(context).textTheme.bodySmall,
              ),
            ),
          if (winning)
            const SizedBox.shrink()
          else ...[
            const SizedBox(height: StudioSpacing.sm),
            Wrap(
              spacing: StudioSpacing.sm,
              runSpacing: StudioSpacing.xs,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                SizedBox(
                  width: 240,
                  child: LibrarySearchField(
                    query: q.q,
                    onSubmit: (v) => go(q.copyWith(q: v)),
                  ),
                ),
                if (!ads) _useMenu(context, q, go),
                _formatMenu(context, q, go),
                _flavourMenu(context, q, go),
                _langMenu(context, q, go),
                if (ads)
                  StudioChoiceChip(
                    key: const ValueKey('library-refused'),
                    label: Text(
                      _counts == null
                          ? pc.refusedFilter
                          : '${pc.refusedFilter} ${LibraryFlag.refused.count(_counts!)}',
                    ),
                    selected: q.flag == LibraryFlag.refused,
                    onSelected: (on) => go(
                      q.copyWith(
                        flag: on ? LibraryFlag.refused : LibraryFlag.all,
                      ),
                    ),
                  ),
                StudioChoiceChip(
                  key: const ValueKey('library-stories'),
                  label: Text(t.stories),
                  selected: !ref.watch(hideStoriesProvider),
                  onSelected: (on) =>
                      ref.read(hideStoriesProvider.notifier).set(!on),
                ),
                if (q.hasFilters)
                  TextButton(
                    key: const ValueKey('library-clear'),
                    onPressed: () => go(
                      LibraryQuery(view: q.view, defaultAds: q.defaultAds),
                    ),
                    child: Text(t.clearFilters),
                  ),
              ],
            ),
          ],
        ],
      ),
    );
  }

  Widget _menu<T>({
    required String key,
    required String label,
    required String? value,
    required List<(T?, String)> options,
    required void Function(T?) onPick,
  }) {
    return PopupMenuButton<int>(
      key: ValueKey('library-$key'),
      tooltip: label,
      onSelected: (i) => onPick(options[i].$1),
      itemBuilder: (_) => [
        for (final (i, o) in options.indexed)
          PopupMenuItem<int>(
            key: ValueKey('library-$key-$i'),
            value: i,
            child: Text(o.$2),
          ),
      ],
      child: Chip(
        label: Text(value == null ? label : '$label: $value'),
        avatar: const Icon(Icons.arrow_drop_down, size: 18),
        backgroundColor: value == null ? null : StudioColors.softBlush,
      ),
    );
  }

  Widget _useMenu(
    BuildContext context,
    LibraryQuery q,
    void Function(LibraryQuery) go,
  ) {
    final t = LibraryStrings.of(context);
    final s = PiecesStrings.of(context);
    const uses = [
      PieceUse.feedOnly,
      PieceUse.feedPaid,
      PieceUse.trialOnly,
      PieceUse.trialPaid,
      PieceUse.paidOnly,
      PieceUse.storiesOnly,
    ];
    return _menu<PieceUse>(
      key: 'use',
      label: t.useLabel,
      value: q.use == null ? null : s.use(q.use!),
      options: [(null, t.anyOption), for (final u in uses) (u, s.use(u))],
      onPick: (u) => go(q.copyWith(use: u)),
    );
  }

  Widget _formatMenu(
    BuildContext context,
    LibraryQuery q,
    void Function(LibraryQuery) go,
  ) {
    final t = LibraryStrings.of(context);
    final s = PiecesStrings.of(context);
    const formats = [
      PieceFormat.reel,
      PieceFormat.trial,
      PieceFormat.staticValue,
      PieceFormat.carousel,
      PieceFormat.story,
    ];
    return _menu<PieceFormat>(
      key: 'format',
      label: t.formatLabel,
      value: q.format == null ? null : s.format(q.format!),
      options: [(null, t.anyOption), for (final f in formats) (f, s.format(f))],
      onPick: (f) => go(q.copyWith(format: f)),
    );
  }

  Widget _flavourMenu(
    BuildContext context,
    LibraryQuery q,
    void Function(LibraryQuery) go,
  ) {
    final t = LibraryStrings.of(context);
    final flavours = ref.watch(flavoursProvider).valueOrNull ?? const [];
    String? name;
    for (final f in flavours) {
      if (f.id == q.flavourId) name = f.name;
    }
    return _menu<String>(
      key: 'flavour',
      label: t.flavourLabel,
      value: q.flavourId == null ? null : (name ?? q.flavourId),
      options: [(null, t.anyOption), for (final f in flavours) (f.id, f.name)],
      onPick: (id) => go(q.copyWith(flavourId: id)),
    );
  }

  Widget _langMenu(
    BuildContext context,
    LibraryQuery q,
    void Function(LibraryQuery) go,
  ) {
    final t = LibraryStrings.of(context);
    return _menu<LibraryLang>(
      key: 'lang',
      label: t.langLabel,
      value: q.lang == LibraryLang.any ? null : t.lang(q.lang),
      options: [
        for (final l in LibraryLang.values)
          (l == LibraryLang.any ? null : l, t.lang(l)),
      ],
      onPick: (l) => go(q.copyWith(lang: l ?? LibraryLang.any)),
    );
  }
}

/// The search box. It registers with the frame (`/` focuses it) and puts its
/// text in the address after a short pause.
class LibrarySearchField extends ConsumerStatefulWidget {
  const LibrarySearchField({
    super.key,
    required this.query,
    required this.onSubmit,
  });

  final String query;
  final ValueChanged<String> onSubmit;

  @override
  ConsumerState<LibrarySearchField> createState() => _LibrarySearchFieldState();
}

class _LibrarySearchFieldState extends ConsumerState<LibrarySearchField> {
  final _focus = FocusNode();
  late final TextEditingController _controller;
  Timer? _debounce;

  @override
  void initState() {
    super.initState();
    _controller = TextEditingController(text: widget.query);
  }

  @override
  void didUpdateWidget(LibrarySearchField old) {
    super.didUpdateWidget(old);
    // The address changed from outside (Clear filters, a link): follow it.
    if (widget.query != old.query && widget.query != _controller.text.trim()) {
      _controller.text = widget.query;
    }
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _controller.dispose();
    _focus.dispose();
    super.dispose();
  }

  void _push(String v) {
    final next = v.trim();
    if (next == widget.query) return;
    widget.onSubmit(next);
  }

  @override
  Widget build(BuildContext context) {
    final t = LibraryStrings.of(context);
    return FrameSearchRegistration(
      focusNode: _focus,
      child: TextField(
        key: const ValueKey('library-search'),
        controller: _controller,
        focusNode: _focus,
        textInputAction: TextInputAction.search,
        decoration: InputDecoration(
          isDense: true,
          hintText: t.searchHint,
          prefixIcon: const Icon(Icons.search, size: 20),
          suffixIcon: _controller.text.isEmpty
              ? null
              : IconButton(
                  key: const ValueKey('library-search-clear'),
                  tooltip: t.searchClear,
                  icon: const Icon(Icons.close, size: 18),
                  onPressed: () {
                    _controller.clear();
                    _push('');
                    setState(() {});
                  },
                ),
        ),
        onChanged: (v) {
          setState(() {});
          _debounce?.cancel();
          _debounce = Timer(const Duration(milliseconds: 350), () => _push(v));
        },
        onSubmitted: (v) {
          _debounce?.cancel();
          _push(v);
        },
      ),
    );
  }
}
