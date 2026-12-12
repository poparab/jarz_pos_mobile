import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/l10n/studio_strings.dart';
import '../../../core/router/studio_screen.dart';
import '../../../core/theme/studio_tokens.dart';
import '../../../data/paging.dart';
import '../../../data/models/studio_models.dart';
import '../../../shared/studio_async_view.dart';
import '../../../shared/studio_chips.dart';
import '../../pieces/presentation/piece_widgets.dart';
import '../make_strings.dart';
import '../state/make_state.dart';
import 'make_board.dart';

/// The List: the same pieces as a flat list with a stage chip row (All, then
/// the four making stages). All shows the first page of each stage; a stage
/// chip pages through that stage.
class MakeList extends ConsumerWidget {
  const MakeList({super.key, required this.selectedId, required this.onOpen});

  final String? selectedId;
  final void Function(String id) onOpen;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = MakeStrings.of(context);
    final copy = StudioStrings.of(context).screen(StudioScreen.pieces);
    final stage = ref.watch(makeListStageProvider);
    final use = ref.watch(makeUseProvider);
    final value = ref.watch(makeListProvider);

    return Column(
      children: [
        SizedBox(
          height: 48,
          child: SingleChildScrollView(
            key: const ValueKey('make-list-stages'),
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(
              horizontal: StudioSpacing.gutter,
            ),
            child: Row(
              children: [
                Padding(
                  padding: const EdgeInsetsDirectional.only(
                    end: StudioSpacing.sm,
                  ),
                  child: StudioChoiceChip(
                    key: const ValueKey('make-list-stage-all'),
                    label: Text(t.allStages),
                    selected: stage == null,
                    onSelected: (_) =>
                        ref.read(makeListStageProvider.notifier).state = null,
                  ),
                ),
                for (final s in makeStages)
                  Padding(
                    padding: const EdgeInsetsDirectional.only(
                      end: StudioSpacing.sm,
                    ),
                    child: StudioChoiceChip(
                      key: ValueKey('make-list-stage-${s.wire}'),
                      label: Text(stageName(context, s)),
                      selected: stage == s,
                      onSelected: (_) =>
                          ref.read(makeListStageProvider.notifier).state = s,
                    ),
                  ),
              ],
            ),
          ),
        ),
        Expanded(
          child: StudioAsyncView<PagedState<PieceSummary>>(
            value: value,
            onRetry: () => ref.invalidate(makeListProvider),
            isEmpty: (d) => d.items.isEmpty,
            empty: StudioEmptyConfig(
              purpose: copy.purpose,
              firstStep: copy.firstStep,
            ),
            builder: (context, d) {
              final items = [
                for (final p in d.items)
                  if (matchesUse(p.use, use) && isMakeStage(p.stage)) p,
              ];
              return ListView(
                key: const ValueKey('make-list'),
                padding: const EdgeInsets.fromLTRB(
                  StudioSpacing.gutter,
                  StudioSpacing.sm,
                  StudioSpacing.gutter,
                  StudioSpacing.xl,
                ),
                children: [
                  if (items.isEmpty)
                    Padding(
                      padding: const EdgeInsets.all(StudioSpacing.xl),
                      child: Center(
                        child: Text(
                          t.nothingHere,
                          key: const ValueKey('make-list-empty'),
                        ),
                      ),
                    ),
                  for (final p in items)
                    MakePieceCard(
                      piece: p,
                      selected: p.id == selectedId,
                      onOpen: () => onOpen(p.id),
                    ),
                  if (d.hasMore)
                    Center(
                      child: TextButton(
                        key: const ValueKey('make-list-more'),
                        onPressed: d.loadingMore
                            ? null
                            : () => ref
                                  .read(makeListProvider.notifier)
                                  .loadMore(),
                        child: Text(t.showMore),
                      ),
                    ),
                ],
              );
            },
          ),
        ),
      ],
    );
  }
}
