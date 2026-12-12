import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/theme/studio_tokens.dart';
import '../../../data/models/studio_enums.dart';
import '../../../data/models/studio_models.dart';
import '../../../shared/layout/studio_layout.dart';
import '../../../shared/media/studio_network_image.dart';
import '../../../shared/studio_async_view.dart';
import '../../../shared/studio_mode.dart';
import '../../../shared/studio_tr.dart';
import '../../../shared/view_edit_scaffold.dart';
import '../../shell/more_common.dart';
import '../../shell/more_strings.dart';
import '../../paid_cycle/presentation/link_health_line.dart';
import '../paid_strings.dart';
import '../state/paid_results_state.dart';

/// What ran in paid and what it did, read from the Meta sync (`paid.results`):
/// a period switch, the totals, then each campaign (Winners first) with its
/// ads, each with its creative, spend, purchases, cost per purchase and what
/// happened to it. Results only: nothing here changes anything. The founder's
/// More > Paid is this view; the marketing lead opens it from the overview.
class PaidResultsScreen extends ConsumerWidget {
  const PaidResultsScreen({super.key, this.parentRoute = '/more'});

  /// Where the back arrow goes: More for the founder, the overview for the lead.
  final String parentRoute;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = PaidStrings.of(context);
    final period = ref.watch(paidPeriodProvider);
    final value = ref.watch(paidResultsProvider(period));
    return ViewEditScaffold(
      contentWidth: StudioContentWidth.full,
      title: parentRoute == '/more'
          ? t.title
          : context.tr('Paid results', 'نتايج الـ Paid'),
      parentRoute: parentRoute,
      actions: [
        moreHelpAction(
          context,
          title: context.tr('Paid results', 'نتايج الـ Paid'),
          lines: [
            context.tr(
              'What ran in paid and what it did, campaign by campaign, to steer which creatives get made. Numbers come from Meta, day by day. Results only: the marketing lead runs the ads.',
              'اللي اشتغل في الـ paid واللي حصل، كامبين بكامبين، عشان توجّه الكريتيف اللي يتعمل. الأرقام من Meta يوم بيوم. نتايج بس: مسؤول التسويق هو اللي بيشغّل الإعلانات.',
            ),
            context.tr(
              'Purchases decide. Hook and hold are shown small, for follow-up only.',
              'المشتريات هي اللي بتحسم. الـ hook والـ hold صغيرين، للمتابعة بس.',
            ),
          ],
        ),
      ],
      body: MoreBody(
        maxWidth: StudioContentWidth.full,
        child: StudioAsyncView<PaidResults>(
          emptyOnNotFound: true,
          value: value,
          onRetry: () => ref.invalidate(paidResultsProvider(period)),
          empty: StudioEmptyConfig(
            purpose: context.tr(
              'No paid ad has spent yet in this period.',
              'مفيش إعلان paid صرف في الفترة دي.',
            ),
            firstStep: context.tr(
              'When the marketing lead runs ads, they show here with their results.',
              'أول ما مسؤول التسويق يشغّل إعلانات، هتظهر هنا بنتايجها.',
            ),
            icon: Icons.campaign_outlined,
          ),
          isEmpty: (r) => false,
          builder: (context, r) => RefreshIndicator(
            onRefresh: () async =>
                ref.refresh(paidResultsProvider(period).future),
            child: ListView(
              key: const ValueKey('paid-results'),
              padding: const EdgeInsets.only(bottom: StudioSpacing.xxl),
              children: [
                const LinkHealthLine(),
                const _OpenPaidPieces(),
                const _PeriodSwitch(),
                _Totals(r: r),
                if (r.campaigns.isEmpty)
                  Padding(
                    padding: const EdgeInsets.all(StudioSpacing.gutter),
                    child: Text(
                      key: const ValueKey('paid-results-empty'),
                      context.tr(
                        'No ad spent in this period.',
                        'مفيش إعلان صرف في الفترة دي.',
                      ),
                    ),
                  ),
                for (final c in orderedCampaigns(r.campaigns))
                  _Campaign(campaign: c, winnerLine: r.winnerLine),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// "Creatives for ads": switches this device to the Paid mode and opens the
/// Pieces tab on its paid view (the other half of the link the paid view has
/// back to these results). Only the founder and the lead have the mode.
class _OpenPaidPieces extends ConsumerWidget {
  const _OpenPaidPieces();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (!ref.watch(canUseModeProvider)) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.fromLTRB(
        StudioSpacing.gutter,
        StudioSpacing.sm,
        StudioSpacing.gutter,
        0,
      ),
      child: Align(
        alignment: AlignmentDirectional.centerStart,
        child: TextButton.icon(
          key: const ValueKey('paid-open-pieces-view'),
          icon: const Icon(Icons.view_carousel_outlined, size: 18),
          label: Text(context.tr('Creatives for ads', 'الكريتيف للإعلانات')),
          onPressed: () async {
            await ref
                .read(studioModeChoiceProvider.notifier)
                .set(ContentMode.paid);
            if (context.mounted) context.go('/pieces');
          },
        ),
      ),
    );
  }
}

class _PeriodSwitch extends ConsumerWidget {
  const _PeriodSwitch();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final period = ref.watch(paidPeriodProvider);
    return Padding(
      padding: const EdgeInsets.fromLTRB(
        StudioSpacing.gutter,
        StudioSpacing.sm,
        StudioSpacing.gutter,
        0,
      ),
      child: SegmentedButton<PaidPeriod>(
        key: const ValueKey('paid-period'),
        showSelectedIcon: false,
        segments: [
          ButtonSegment(
            value: PaidPeriod.week,
            label: Text(context.tr('Last 7 days', 'آخر 7 أيام')),
          ),
          ButtonSegment(
            value: PaidPeriod.sinceNov,
            label: Text(context.tr('Since 1 Nov', 'من 1 نوفمبر')),
          ),
        ],
        selected: {period},
        onSelectionChanged: (s) =>
            ref.read(paidPeriodProvider.notifier).state = s.first,
      ),
    );
  }
}

class _Totals extends StatelessWidget {
  const _Totals({required this.r});

  final PaidResults r;

  @override
  Widget build(BuildContext context) {
    final t = PaidStrings.of(context);
    final m = MoreStrings.of(context);
    final theme = Theme.of(context);
    final f = r.totals;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        MoreCard(
          padding: const EdgeInsets.all(StudioSpacing.md),
          child: Row(
            key: const ValueKey('paid-totals'),
            children: [
              _Num(t.spend, m.egp(f.spend)),
              _Num(t.purchases, '${f.purchases}'),
              _Num(
                t.costPerPurchase,
                f.cpa == null ? t.noPurchasesYet : m.egp(f.cpa!),
              ),
            ],
          ),
        ),
        if (r.dataUntil != null)
          Padding(
            padding: const EdgeInsets.symmetric(
              horizontal: StudioSpacing.gutter,
            ),
            child: Text(
              context.tr(
                'Numbers to ${m.date(r.dataUntil)}',
                'الأرقام لحد ${m.date(r.dataUntil)}',
              ),
              key: const ValueKey('paid-data-until'),
              style: theme.textTheme.bodySmall,
            ),
          ),
      ],
    );
  }
}

({Color fg, Color bg}) _outcomeColors(AdOutcome o) => switch (o) {
  AdOutcome.scaled => (fg: Colors.white, bg: StudioColors.success),
  AdOutcome.running => (
    fg: const Color(0xFF1F6B4A),
    bg: const Color(0xFFD7EFE2),
  ),
  AdOutcome.stopped => (
    fg: StudioColors.plumMuted,
    bg: const Color(0xFFF2EFF3),
  ),
  AdOutcome.noPurchases => (
    fg: const Color(0xFF7A5A12),
    bg: const Color(0xFFF5E8CC),
  ),
  AdOutcome.unknown => (fg: StudioColors.deepPlum, bg: StudioColors.softBlush),
};

class _Campaign extends StatelessWidget {
  const _Campaign({required this.campaign, required this.winnerLine});

  final PaidCampaign campaign;
  final int? winnerLine;

  @override
  Widget build(BuildContext context) {
    final m = MoreStrings.of(context);
    final theme = Theme.of(context);
    final f = campaign.figures;
    final line = [
      m.egp(f.spend),
      context.tr('${f.purchases} purchases', '${f.purchases} مشتريات'),
      if (f.cpa != null)
        context.tr('${m.egp(f.cpa!)} each', '${m.egp(f.cpa!)} للشراء'),
    ].join(' · ');
    return Column(
      key: ValueKey('paid-campaign-${campaign.name}'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SectionLabel(
          '${campaign.name} · ${PaidStrings.of(context).campaignKind(campaign.kind)}',
          trailing: MorePill(PaidStrings.of(context).adRun(campaign.run)),
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: StudioSpacing.gutter),
          child: Text(
            '${context.tr('${campaign.ads.length} ads', '${campaign.ads.length} إعلان')} · $line',
            style: theme.textTheme.bodySmall,
          ),
        ),
        for (final ad in campaign.ads)
          _AdResult(ad: ad, winnerLine: winnerLine),
      ],
    );
  }
}

class _AdResult extends StatelessWidget {
  const _AdResult({required this.ad, required this.winnerLine});

  final PaidAdResult ad;
  final int? winnerLine;

  @override
  Widget build(BuildContext context) {
    final t = PaidStrings.of(context);
    final m = MoreStrings.of(context);
    final theme = Theme.of(context);
    final f = ad.figures;
    final piece = ad.creative.piece;
    // no piece: the Library file the ad was made from, when we know it
    final asset = piece == null ? ad.creative.asset : null;
    final colors = _outcomeColors(ad.outcome);
    final dates = [
      if (ad.firstSpend != null) m.date(ad.firstSpend),
      if (ad.lastSpend != null) m.date(ad.lastSpend),
    ].join(' – ');
    final diag = [
      if (ad.hook3 != null)
        context.tr('Hook ${ad.hook3}%', 'الـ hook ${ad.hook3}%'),
      if (ad.hold != null)
        context.tr('hold ${ad.hold}%', 'الـ hold ${ad.hold}%'),
    ].join(' · ');
    return MoreCard(
      onTap: piece != null
          ? () => context.push('/pieces/${piece.id}')
          : asset == null
          ? null
          : () => context.push('/assets/${asset.id}'),
      padding: const EdgeInsets.all(StudioSpacing.md),
      child: Row(
        key: ValueKey('paid-ad-${ad.id}'),
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 56,
            height: 56,
            child: ClipRRect(
              borderRadius: BorderRadius.circular(StudioRadii.sm),
              child: StudioNetworkImage(
                url: ad.creative.thumbUrl,
                width: 56,
                height: 56,
              ),
            ),
          ),
          const SizedBox(width: StudioSpacing.md),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  piece?.title ?? asset?.title ?? ad.name,
                  style: theme.textTheme.titleSmall,
                ),
                // the ad code, so the founder can match it to Meta
                if (piece != null || asset != null)
                  Text(
                    ad.name,
                    key: ValueKey('paid-ad-code-${ad.id}'),
                    style: theme.textTheme.bodySmall,
                  ),
                const SizedBox(height: StudioSpacing.xs),
                Wrap(
                  spacing: StudioSpacing.sm,
                  runSpacing: StudioSpacing.xs,
                  children: [
                    MorePill(
                      key: ValueKey('paid-outcome-${ad.id}'),
                      t.adOutcome(ad.outcome),
                      foreground: colors.fg,
                      background: colors.bg,
                    ),
                    if (ad.line != null && winnerLine != null)
                      MorePill(
                        key: ValueKey('paid-line-${ad.id}'),
                        t.cppLine(ad.line!, m.egp(winnerLine!)),
                      ),
                  ],
                ),
                const SizedBox(height: StudioSpacing.sm),
                Row(
                  children: [
                    _Num(t.spend, m.egp(f.spend)),
                    _Num(t.purchases, '${f.purchases}'),
                    _Num(
                      t.costPerPurchase,
                      f.cpa == null ? t.noPurchasesYet : m.egp(f.cpa!),
                    ),
                  ],
                ),
                if (dates.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.only(top: StudioSpacing.xs),
                    child: Text(dates, style: theme.textTheme.bodySmall),
                  ),
                if (ad.fromLifetime)
                  Text(
                    context.tr(
                      'Lifetime numbers (no daily numbers for this ad)',
                      'أرقام الإعلان كله (مفيش أرقام يومية للإعلان ده)',
                    ),
                    key: ValueKey('paid-lifetime-${ad.id}'),
                    style: theme.textTheme.bodySmall,
                  ),
                if (diag.isNotEmpty)
                  Text(diag, style: theme.textTheme.bodySmall),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _Num extends StatelessWidget {
  const _Num(this.label, this.value);

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Expanded(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(label, style: theme.textTheme.bodySmall),
          Text(value, style: theme.textTheme.titleSmall),
        ],
      ),
    );
  }
}

/// The founder's one-line card on Today: "Paid this week: 6 ads ran · 4,200
/// EGP · 14 purchases · 300 EGP each". Folded to that one line; a tap opens
/// the 5 ads that spent most this week and a link to More > Paid. It says
/// nothing while the numbers load or when the server cannot answer.
class PaidWeekCard extends ConsumerStatefulWidget {
  const PaidWeekCard({super.key});

  @override
  ConsumerState<PaidWeekCard> createState() => _PaidWeekCardState();
}

class _PaidWeekCardState extends ConsumerState<PaidWeekCard> {
  bool _open = false;

  @override
  Widget build(BuildContext context) {
    final week = ref.watch(paidResultsProvider(PaidPeriod.week)).valueOrNull;
    if (week == null) return const SizedBox.shrink();
    final m = MoreStrings.of(context);
    final theme = Theme.of(context);
    final totals = week.week;
    final n = adCount(week);
    final lead = context.tr('Paid this week', 'الـ paid الأسبوع ده');
    final line = n == 0
        ? context.tr('$lead: nothing ran', '$lead: مفيش حاجة اشتغلت')
        : [
            context.tr('$lead: $n ads ran', '$lead: $n إعلان اشتغل'),
            m.egp(totals.spend),
            context.tr(
              '${totals.purchases} purchases',
              '${totals.purchases} مشتريات',
            ),
            if (totals.cpa != null)
              context.tr(
                '${m.egp(totals.cpa!)} each',
                '${m.egp(totals.cpa!)} للشراء',
              ),
          ].join(' · ');
    return Padding(
      padding: const EdgeInsets.symmetric(
        horizontal: StudioSpacing.gutter,
        vertical: StudioSpacing.xs,
      ),
      child: Card(
        margin: EdgeInsets.zero,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            ListTile(
              key: const ValueKey('paid-week-card'),
              leading: const Icon(Icons.campaign_outlined),
              title: Text(line),
              trailing: Icon(_open ? Icons.expand_less : Icons.expand_more),
              onTap: () => setState(() => _open = !_open),
            ),
            if (_open) ...[
              for (final a in topAdsBySpend(week))
                ListTile(
                  key: ValueKey('paid-week-ad-${a.id}'),
                  dense: true,
                  title: Text(
                    a.creative.piece?.title ??
                        a.creative.asset?.title ??
                        a.name,
                  ),
                  subtitle: Text(
                    [
                      PaidStrings.of(context).adOutcome(a.outcome),
                      m.egp(a.figures.spend),
                      context.tr(
                        '${a.figures.purchases} purchases',
                        '${a.figures.purchases} مشتريات',
                      ),
                    ].join(' · '),
                    style: theme.textTheme.bodySmall,
                  ),
                ),
              Align(
                alignment: AlignmentDirectional.centerStart,
                child: TextButton(
                  key: const ValueKey('paid-week-open'),
                  onPressed: () => context.go('/more/paid'),
                  child: Text(
                    context.tr('Open Paid results', 'افتح نتايج الـ Paid'),
                  ),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
