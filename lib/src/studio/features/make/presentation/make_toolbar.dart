import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/theme/studio_tokens.dart';
import '../../../shared/studio_chips.dart';
import '../../frame/frame_search.dart';
import '../../pieces/presentation/piece_filter_sheet.dart';
import '../../pieces/state/piece_filters.dart';
import '../make_strings.dart';
import '../state/make_state.dart';

/// The four sub-views of Make.
enum MakeSub { board, list, shoots, ideas }

/// Board | List | Shoots | My ideas. Board and List stay on `/make`; Shoots
/// and My ideas are their own addresses.
class MakeSegments extends ConsumerWidget {
  const MakeSegments({super.key, required this.current});

  final MakeSub current;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = MakeStrings.of(context);
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: SegmentedButton<MakeSub>(
        key: const ValueKey('make-segments'),
        showSelectedIcon: false,
        segments: [
          ButtonSegment(
            value: MakeSub.board,
            label: Text(t.board, key: const ValueKey('make-sub-board')),
          ),
          ButtonSegment(
            value: MakeSub.list,
            label: Text(t.list, key: const ValueKey('make-sub-list')),
          ),
          ButtonSegment(
            value: MakeSub.shoots,
            label: Text(t.shoots, key: const ValueKey('make-sub-shoots')),
          ),
          ButtonSegment(
            value: MakeSub.ideas,
            label: Text(t.myIdeas, key: const ValueKey('make-sub-ideas')),
          ),
        ],
        selected: {current},
        onSelectionChanged: (v) {
          final next = v.first;
          switch (next) {
            case MakeSub.board:
              ref.read(makeViewProvider.notifier).state = MakeView.board;
              context.go('/make');
            case MakeSub.list:
              ref.read(makeViewProvider.notifier).state = MakeView.list;
              context.go('/make');
            case MakeSub.shoots:
              context.go('/make/shoots');
            case MakeSub.ideas:
              context.go('/make/ideas');
          }
        },
      ),
    );
  }
}

/// Segments above a screen that has its own scaffold (Shoots, My ideas).
class MakeSubviewFrame extends StatelessWidget {
  const MakeSubviewFrame({super.key, required this.sub, required this.child});

  final MakeSub sub;
  final Widget child;

  @override
  Widget build(BuildContext context) => Column(
    children: [
      Padding(
        padding: const EdgeInsets.fromLTRB(
          StudioSpacing.gutter,
          StudioSpacing.sm,
          StudioSpacing.gutter,
          0,
        ),
        child: Align(
          alignment: AlignmentDirectional.centerStart,
          child: MakeSegments(current: sub),
        ),
      ),
      Expanded(child: child),
    ],
  );
}

/// Segments, the Use chips (All, Ads only, Feed only), the search box and the
/// "More filters" row of the pieces list.
class MakeToolbar extends ConsumerWidget {
  const MakeToolbar({super.key, required this.sub});

  final MakeSub sub;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = MakeStrings.of(context);
    final use = ref.watch(makeUseProvider);
    Widget chip(MakeUse u, String label, String key) => Padding(
      padding: const EdgeInsetsDirectional.only(end: StudioSpacing.sm),
      child: StudioChoiceChip(
        key: ValueKey(key),
        label: Text(label),
        selected: use == u,
        onSelected: (_) => ref.read(makeUseProvider.notifier).state = u,
      ),
    );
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
          Align(
            alignment: AlignmentDirectional.centerStart,
            child: MakeSegments(current: sub),
          ),
          const SizedBox(height: StudioSpacing.sm),
          Wrap(
            spacing: StudioSpacing.sm,
            runSpacing: StudioSpacing.xs,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 240, minWidth: 160),
                child: const SizedBox(width: 240, child: MakeSearchField()),
              ),
              SingleChildScrollView(
                key: const ValueKey('make-use-row'),
                scrollDirection: Axis.horizontal,
                child: Row(
                  children: [
                    Padding(
                      padding: const EdgeInsetsDirectional.only(
                        end: StudioSpacing.sm,
                      ),
                      child: Text(
                        t.useLabel,
                        style: Theme.of(context).textTheme.labelMedium,
                      ),
                    ),
                    chip(MakeUse.all, t.useAll, 'make-use-all'),
                    chip(MakeUse.ads, t.useAds, 'make-use-ads'),
                    chip(MakeUse.feed, t.useFeed, 'make-use-feed'),
                  ],
                ),
              ),
            ],
          ),
          const PieceFilterBar(),
        ],
      ),
    );
  }
}

/// The search box. It registers with the frame, so `/` focuses it; the text
/// goes to the server (`q`) after a short pause.
class MakeSearchField extends ConsumerStatefulWidget {
  const MakeSearchField({super.key});

  @override
  ConsumerState<MakeSearchField> createState() => _MakeSearchFieldState();
}

class _MakeSearchFieldState extends ConsumerState<MakeSearchField> {
  final _focus = FocusNode();
  late final TextEditingController _controller;
  Timer? _debounce;

  @override
  void initState() {
    super.initState();
    _controller = TextEditingController(text: ref.read(pieceFiltersProvider).q);
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _controller.dispose();
    _focus.dispose();
    super.dispose();
  }

  void _push(String q) {
    final f = ref.read(pieceFiltersProvider);
    final next = q.trim();
    if (next == f.q) return;
    ref.read(pieceFiltersProvider.notifier).state = f.copyWith(q: next);
  }

  @override
  Widget build(BuildContext context) {
    final t = MakeStrings.of(context);
    return FrameSearchRegistration(
      focusNode: _focus,
      child: TextField(
        key: const ValueKey('make-search'),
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
                  key: const ValueKey('make-search-clear'),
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
          _debounce = Timer(const Duration(milliseconds: 300), () => _push(v));
        },
        onSubmitted: (v) {
          _debounce?.cancel();
          _push(v);
        },
      ),
    );
  }
}
