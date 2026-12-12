import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/theme/studio_tokens.dart';
import '../../../data/models/studio_enums.dart';
import '../../../data/models/studio_models.dart';
import '../../../shared/media/studio_network_image.dart';
import '../../../shared/studio_chips.dart';
import '../paid_cycle_data.dart';
import '../paid_cycle_strings.dart';

/// The group-by choices, in the order the chips show.
const winningGroupings = [
  WinningBy.angle,
  WinningBy.hook,
  WinningBy.format,
  WinningBy.flavour,
  WinningBy.persona,
  WinningBy.origin,
];

/// What's winning (`/library?view=winning`): a group-by chip row, a days chip
/// row and one card per group with its figures and its top 3 creatives.
/// [by] and [days] live in the address; a chip calls [onChange].
class WinningPane extends ConsumerWidget {
  const WinningPane({
    super.key,
    required this.by,
    required this.days,
    required this.onChange,
    required this.onOpenPiece,
  });

  final WinningBy by;
  final int days;
  final void Function(WinningBy by, int days) onChange;
  final void Function(String pieceId) onOpenPiece;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = PaidCycleStrings.of(context);
    final value = ref.watch(winningProvider((days: days, by: by)));
    return ListView(
      key: const ValueKey('winning-pane'),
      padding: const EdgeInsets.fromLTRB(
        StudioSpacing.gutter,
        StudioSpacing.sm,
        StudioSpacing.gutter,
        StudioSpacing.xl,
      ),
      children: [
        Text(
          t.winningIntro,
          key: const ValueKey('winning-intro'),
          style: Theme.of(context).textTheme.bodySmall,
        ),
        const SizedBox(height: StudioSpacing.sm),
        Text(t.groupBy, style: Theme.of(context).textTheme.labelMedium),
        const SizedBox(height: StudioSpacing.xs),
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Row(
            children: [
              for (final g in winningGroupings)
                Padding(
                  padding: const EdgeInsetsDirectional.only(
                    end: StudioSpacing.sm,
                  ),
                  child: StudioChoiceChip(
                    key: ValueKey('winning-by-${g.wire}'),
                    label: Text(t.by(g)),
                    selected: by == g,
                    onSelected: (_) => onChange(g, days),
                  ),
                ),
            ],
          ),
        ),
        const SizedBox(height: StudioSpacing.sm),
        Text(t.daysLabel, style: Theme.of(context).textTheme.labelMedium),
        const SizedBox(height: StudioSpacing.xs),
        Wrap(
          spacing: StudioSpacing.sm,
          children: [
            for (final d in winningDays)
              StudioChoiceChip(
                key: ValueKey('winning-days-$d'),
                label: Text(t.days(d)),
                selected: days == d,
                onSelected: (_) => onChange(by, d),
              ),
          ],
        ),
        const SizedBox(height: StudioSpacing.md),
        value.when(
          loading: () => const Padding(
            padding: EdgeInsets.all(StudioSpacing.xl),
            child: Center(child: CircularProgressIndicator()),
          ),
          error: (e, _) => Padding(
            padding: const EdgeInsets.all(StudioSpacing.xl),
            child: Column(
              children: [
                Text(
                  t.winningLoadFailed,
                  key: const ValueKey('winning-error'),
                  textAlign: TextAlign.center,
                ),
                TextButton(
                  onPressed: () =>
                      ref.invalidate(winningProvider((days: days, by: by))),
                  child: Text(t.retry),
                ),
              ],
            ),
          ),
          data: (v) => _groups(context, t, v),
        ),
      ],
    );
  }

  Widget _groups(BuildContext context, PaidCycleStrings t, Winning v) {
    if (v.groups.isEmpty) {
      return Padding(
        padding: const EdgeInsets.all(StudioSpacing.xl),
        child: Center(
          child: Text(
            t.winningEmpty,
            key: const ValueKey('winning-empty'),
            textAlign: TextAlign.center,
          ),
        ),
      );
    }
    final unset = v.groups.every((g) => g.key == 'none');
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if ((by == WinningBy.angle || by == WinningBy.hook) && unset)
          Padding(
            padding: const EdgeInsets.only(bottom: StudioSpacing.sm),
            child: Text(
              t.notSetHint,
              key: const ValueKey('winning-not-set'),
              style: Theme.of(
                context,
              ).textTheme.bodyMedium?.copyWith(color: StudioColors.warning),
            ),
          ),
        for (final g in v.groups)
          _GroupCard(group: g, onOpenPiece: onOpenPiece),
      ],
    );
  }
}

class _GroupCard extends StatelessWidget {
  const _GroupCard({required this.group, required this.onOpenPiece});

  final WinningGroup group;
  final void Function(String pieceId) onOpenPiece;

  @override
  Widget build(BuildContext context) {
    final t = PaidCycleStrings.of(context);
    final theme = Theme.of(context);
    final cpp = group.costPerPurchase;
    return Card(
      key: ValueKey('winning-group-${group.key}'),
      margin: const EdgeInsets.only(bottom: StudioSpacing.sm),
      child: Padding(
        padding: const EdgeInsets.all(StudioSpacing.md),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    group.label,
                    key: ValueKey('winning-label-${group.key}'),
                    style: theme.textTheme.titleSmall,
                  ),
                ),
                if (group.winners > 0)
                  Container(
                    key: ValueKey('winning-winners-${group.key}'),
                    padding: const EdgeInsets.symmetric(
                      horizontal: StudioSpacing.sm,
                      vertical: 2,
                    ),
                    decoration: BoxDecoration(
                      color: StudioColors.jarzGold,
                      borderRadius: BorderRadius.circular(StudioRadii.pill),
                    ),
                    child: Text(
                      t.winners(group.winners),
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
              ],
            ),
            const SizedBox(height: StudioSpacing.xs),
            Wrap(
              spacing: StudioSpacing.md,
              runSpacing: StudioSpacing.xs,
              children: [
                Text(
                  cpp == null ? t.noCost : t.costPer(egp(cpp)),
                  key: ValueKey('winning-cpp-${group.key}'),
                  style: theme.textTheme.bodyMedium?.copyWith(
                    fontWeight: FontWeight.w600,
                  ),
                ),
                Text(
                  t.purchases(group.purchases),
                  key: ValueKey('winning-purchases-${group.key}'),
                  style: theme.textTheme.bodySmall,
                ),
                Text(
                  t.spent(egp(group.spend)),
                  style: theme.textTheme.bodySmall,
                ),
                Text(
                  t.piecesCount(group.pieces),
                  style: theme.textTheme.bodySmall,
                ),
              ],
            ),
            if (group.topPieces.isNotEmpty) ...[
              const SizedBox(height: StudioSpacing.sm),
              Wrap(
                spacing: StudioSpacing.sm,
                runSpacing: StudioSpacing.sm,
                children: [
                  for (final p in group.topPieces.take(3))
                    InkWell(
                      key: ValueKey('winning-top-${group.key}-${p.pieceId}'),
                      onTap: () => onOpenPiece(p.pieceId),
                      child: SizedBox(
                        width: 96,
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            _TopThumb(url: p.thumb),
                            const SizedBox(height: StudioSpacing.xs),
                            Text(
                              p.title,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: theme.textTheme.bodySmall,
                            ),
                            Text(
                              t.costPer(egp(p.costPerPurchase)),
                              style: theme.textTheme.labelSmall,
                            ),
                          ],
                        ),
                      ),
                    ),
                ],
              ),
            ],
          ],
        ),
      ),
    );
  }
}

/// The picture of a top piece: the server sends one string, shown when it is
/// an address; any other value draws the empty picture box.
class _TopThumb extends StatelessWidget {
  const _TopThumb({required this.url});

  final String? url;

  @override
  Widget build(BuildContext context) {
    final u = url;
    final isUrl =
        u != null && (u.startsWith('http://') || u.startsWith('https://'));
    return ClipRRect(
      borderRadius: BorderRadius.circular(StudioRadii.sm),
      child: StudioNetworkImage(
        url: isUrl ? u : null,
        width: 96,
        height: 120,
        fit: BoxFit.cover,
        errorIcon: Icons.image_outlined,
      ),
    );
  }
}
