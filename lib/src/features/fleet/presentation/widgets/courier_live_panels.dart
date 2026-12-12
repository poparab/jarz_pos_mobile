import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/localization/localization_extensions.dart';
import '../../../../core/localization/localized_formatters.dart';
import '../../../../theme/pos_theme.dart';
import '../../data/models/courier_tracking_models.dart';
import '../../data/models/fleet_models.dart';
import '../courier_tracking_labels.dart';
import '../fleet_labels.dart';
import 'courier_tracking_widgets.dart';

/// Busy couriers first, offline last, then by name.
List<CourierPosition> sortCouriersForList(List<CourierPosition> couriers) {
  int rank(CourierPosition c) => switch (c.effectiveStatus) {
    CourierLiveStatus.atCustomer => 0,
    CourierLiveStatus.moving => 1,
    CourierLiveStatus.stopped => 2,
    CourierLiveStatus.atBranch => 3,
    null => 4,
    CourierLiveStatus.offline => 5,
  };
  final sorted = [...couriers];
  sorted.sort((a, b) {
    final r = rank(a).compareTo(rank(b));
    if (r != 0) return r;
    final o = b.orders.length.compareTo(a.orders.length);
    if (o != 0) return o;
    return a.displayName.toLowerCase().compareTo(b.displayName.toLowerCase());
  });
  return sorted;
}

/// How long the current status has lasted, by the server's clock.
Duration? courierStatusAge(CourierPosition courier, DateTime now) {
  final since = courier.statusSince;
  if (since != null) {
    final asOf = courier.branchAsOf;
    final elapsed = now.difference(courier.fetchedAt);
    final age = asOf != null
        ? asOf.difference(since) +
              (elapsed.isNegative ? Duration.zero : elapsed)
        : now.difference(since);
    return age.isNegative ? Duration.zero : age;
  }
  // Offline with no status_since: the last ping's age is the honest figure.
  if (courier.effectiveStatus == CourierLiveStatus.offline) {
    return courier.ageAt(now);
  }
  return null;
}

/// The courier's state chip: the server's status when it sent one, else the
/// old freshness bucket (an older server), else "offline".
class CourierStateBadge extends StatelessWidget {
  const CourierStateBadge({
    super.key,
    required this.courier,
    required this.now,
  });

  final CourierPosition courier;
  final DateTime now;

  @override
  Widget build(BuildContext context) {
    final status = courier.status;
    if (status != null) {
      return CourierStatusChip(
        status: status,
        since: courierStatusAge(courier, now),
      );
    }
    final freshness = courier.freshnessAt(now);
    if (courier.hasFix && freshness != null) {
      return TrackingPill(
        label: fleetFreshnessLabel(context.l10n, freshness),
        color: fleetFreshnessColor(freshness),
      );
    }
    return CourierStatusChip(
      status: CourierLiveStatus.offline,
      since: courier.ageAt(now),
    );
  }
}

/// Every courier in scope, located or not.
class CourierListPanel extends StatelessWidget {
  const CourierListPanel({
    super.key,
    required this.couriers,
    required this.now,
    required this.onSelect,
    this.scrollController,
    this.header,
  });

  final List<CourierPosition> couriers;
  final DateTime now;
  final void Function(CourierPosition courier) onSelect;
  final ScrollController? scrollController;

  /// Drawn above the list inside the same scroll view (the sheet handle).
  final Widget? header;

  @override
  Widget build(BuildContext context) {
    final labels = CourierTrackingLabels.of(context);
    final theme = Theme.of(context);
    final sorted = sortCouriersForList(couriers);

    return ListView(
      controller: scrollController,
      padding: const EdgeInsets.only(bottom: 16),
      children: [
        ?header,
        Padding(
          padding: const EdgeInsetsDirectional.fromSTEB(16, 4, 16, 6),
          child: Row(
            children: [
              Text(
                labels.couriers,
                style: theme.textTheme.titleSmall?.copyWith(
                  fontWeight: FontWeight.w800,
                  color: PosBrand.plum,
                ),
              ),
              const SizedBox(width: 8),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 1),
                decoration: BoxDecoration(
                  color: PosBrand.blush,
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Text(
                  '${sorted.length}',
                  style: theme.textTheme.labelSmall?.copyWith(
                    fontWeight: FontWeight.w800,
                    color: PosBrand.berryDeep,
                  ),
                ),
              ),
            ],
          ),
        ),
        if (sorted.isEmpty)
          Padding(
            padding: const EdgeInsets.all(24),
            child: Text(
              labels.noCouriers,
              textAlign: TextAlign.center,
              style: theme.textTheme.bodyMedium,
            ),
          ),
        for (final courier in sorted)
          _CourierRow(
            courier: courier,
            now: now,
            onTap: () => onSelect(courier),
          ),
      ],
    );
  }
}

class _CourierRow extends StatelessWidget {
  const _CourierRow({
    required this.courier,
    required this.now,
    required this.onTap,
  });

  final CourierPosition courier;
  final DateTime now;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final labels = CourierTrackingLabels.of(context);
    final theme = Theme.of(context);
    final status = courier.effectiveStatus;
    final dotColor = status != null
        ? courierStatusColor(status)
        : fleetFreshnessColor(courier.freshnessAt(now) ?? FleetFreshness.stale);
    final today = courier.today;
    final name = courier.displayName.isEmpty
        ? context.l10n.commonNotSpecified
        : courier.displayName;

    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 9),
        child: Row(
          children: [
            CircleAvatar(
              radius: 18,
              backgroundColor: dotColor.withValues(alpha: 0.12),
              child: Text(
                name.characters.first.toUpperCase(),
                style: TextStyle(color: dotColor, fontWeight: FontWeight.w800),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.bodyMedium?.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Wrap(
                    spacing: 8,
                    runSpacing: 4,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      CourierStateBadge(courier: courier, now: now),
                      if (today != null)
                        Text(
                          '${labels.delivered(today.delivered)} · '
                          '${labels.failed(today.failed)} · '
                          '${labels.km(today.distanceMeters)}',
                          style: theme.textTheme.labelSmall?.copyWith(
                            color: theme.colorScheme.outline,
                          ),
                        ),
                    ],
                  ),
                ],
              ),
            ),
            if (courier.orders.isNotEmpty) ...[
              const SizedBox(width: 8),
              Tooltip(
                message: labels.ordersInHandCount(courier.orders.length),
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 4,
                  ),
                  decoration: BoxDecoration(
                    color: PosBrand.blush,
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Icon(
                        Icons.shopping_bag_outlined,
                        size: 14,
                        color: PosBrand.berryDeep,
                      ),
                      const SizedBox(width: 4),
                      Text(
                        '${courier.orders.length}',
                        style: theme.textTheme.labelMedium?.copyWith(
                          color: PosBrand.berryDeep,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ],
            const SizedBox(width: 4),
            Icon(
              Directionality.of(context) == TextDirection.rtl
                  ? Icons.chevron_left
                  : Icons.chevron_right,
              size: 18,
              color: theme.colorScheme.outline,
            ),
          ],
        ),
      ),
    );
  }
}

/// The selected courier: who, state, today, path status, orders in hand.
class CourierDetailPanel extends StatelessWidget {
  const CourierDetailPanel({
    super.key,
    required this.courier,
    required this.now,
    required this.route,
    required this.onClose,
    this.onReplay,
    this.onOrderTap,
    this.scrollController,
    this.header,
  });

  final CourierPosition courier;
  final DateTime now;

  /// Today's path; null when the server is too old to provide one.
  final AsyncValue<CourierRoute>? route;
  final VoidCallback onClose;
  final VoidCallback? onReplay;
  final void Function(CourierOrderInHand order)? onOrderTap;
  final ScrollController? scrollController;
  final Widget? header;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final labels = CourierTrackingLabels.of(context);
    final theme = Theme.of(context);
    final accuracy = courier.accuracyMeters;
    final age = courier.ageAt(now);
    final freshness = courier.freshnessAt(now);
    final today = courier.today;
    final orders = courier.ordersInRouteOrder;
    final summary = courier.routeSummary;

    return ListView(
      controller: scrollController,
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 20),
      children: [
        ?header,
        Row(
          children: [
            const Icon(Icons.person_outline, size: 20, color: PosBrand.plum),
            const SizedBox(width: 6),
            Expanded(
              child: Text(
                courier.displayName.isEmpty
                    ? l10n.commonNotSpecified
                    : courier.displayName,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.titleMedium?.copyWith(
                  fontWeight: FontWeight.w800,
                ),
              ),
            ),
            CourierStateBadge(courier: courier, now: now),
            if (onReplay != null)
              IconButton(
                tooltip: labels.replayDay,
                visualDensity: VisualDensity.compact,
                icon: const Icon(
                  Icons.replay_circle_filled_outlined,
                  size: 20,
                  color: PosBrand.plum,
                ),
                onPressed: onReplay,
              ),
            IconButton(
              tooltip: l10n.commonClose,
              visualDensity: VisualDensity.compact,
              icon: const Icon(Icons.close, size: 20),
              onPressed: onClose,
            ),
          ],
        ),
        // One compact line of facts instead of a three-row table, so the
        // orders in hand fit in the sheet's resting height on a phone.
        Wrap(
          spacing: 14,
          runSpacing: 2,
          children: [
            _InfoPair(
              label: l10n.fleetBranchLabel,
              value: courier.branch.isEmpty
                  ? l10n.fleetBranchUnknown
                  : courier.branch,
            ),
            _InfoPair(
              label: l10n.fleetLastFixLabel,
              value: fleetRelativeAge(l10n, age),
              valueColor: freshness == null
                  ? null
                  : fleetFreshnessColor(freshness),
            ),
            _InfoPair(
              label: l10n.fleetAccuracyLabel,
              value: accuracy == null
                  ? l10n.fleetAccuracyUnknown
                  : l10n.fleetAccuracyValue(
                      formatCount(context, accuracy.round()),
                    ),
            ),
          ],
        ),
        if (today != null) ...[
          const SizedBox(height: 8),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              TrackingPill(
                label: labels.delivered(today.delivered),
                color: kTrackingGood,
                icon: Icons.check_circle_outline,
              ),
              TrackingPill(
                label: labels.failed(today.failed),
                color: today.failed > 0 ? kTrackingBad : kFleetUnknownColor,
                icon: Icons.cancel_outlined,
              ),
              TrackingPill(
                label: labels.km(today.distanceMeters),
                color: PosBrand.plum,
                icon: Icons.route_outlined,
              ),
            ],
          ),
        ],
        if (summary != null) ...[
          const SizedBox(height: 8),
          Row(
            children: [
              const Icon(Icons.alt_route, size: 16, color: PosBrand.plum),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  labels.routeSummary(
                    summary.totalDuration,
                    summary.finishAt,
                    approximate: summary.isApproximate,
                  ),
                  key: const ValueKey('courier-route-summary'),
                  style: theme.textTheme.bodySmall?.copyWith(
                    fontWeight: FontWeight.w700,
                    color: PosBrand.plum,
                  ),
                ),
              ),
            ],
          ),
        ],
        const SizedBox(height: 12),
        Text(
          '${labels.ordersInHand} (${courier.orders.length})',
          style: theme.textTheme.titleSmall?.copyWith(
            fontWeight: FontWeight.w800,
            color: PosBrand.plum,
          ),
        ),
        const SizedBox(height: 4),
        if (courier.orders.isEmpty)
          Text(
            labels.noOrdersInHand,
            style: theme.textTheme.bodySmall?.copyWith(
              color: theme.colorScheme.outline,
            ),
          ),
        for (var i = 0; i < orders.length; i++)
          _OrderInHandTile(
            number: orders[i].routePosition ?? i + 1,
            order: orders[i],
            now: now,
            onTap: onOrderTap == null ? null : () => onOrderTap!(orders[i]),
          ),
        const SizedBox(height: 12),
        _RouteStatusLine(route: route),
        if (onReplay != null) ...[
          const SizedBox(height: 10),
          FilledButton.tonalIcon(
            onPressed: onReplay,
            icon: const Icon(Icons.replay_circle_filled_outlined, size: 18),
            label: Text(labels.replayDay),
          ),
        ],
      ],
    );
  }
}

class _RouteStatusLine extends StatelessWidget {
  const _RouteStatusLine({required this.route});

  final AsyncValue<CourierRoute>? route;

  @override
  Widget build(BuildContext context) {
    final labels = CourierTrackingLabels.of(context);
    final theme = Theme.of(context);
    final style = theme.textTheme.bodySmall?.copyWith(
      color: theme.colorScheme.outline,
    );
    final value = route;
    if (value == null) {
      return Text(labels.routeUnavailable, style: style);
    }
    final data = value.valueOrNull;
    if (data == null) {
      if (value.hasError) {
        return Row(
          children: [
            const Icon(Icons.error_outline, size: 16, color: kTrackingBad),
            const SizedBox(width: 6),
            Expanded(
              child: Text(
                labels.routeFailed,
                style: style?.copyWith(color: kTrackingBad),
              ),
            ),
          ],
        );
      }
      return Row(
        children: [
          const SizedBox(
            width: 14,
            height: 14,
            child: CircularProgressIndicator(strokeWidth: 2),
          ),
          const SizedBox(width: 8),
          Text(labels.routeLoading, style: style),
        ],
      );
    }
    if (data.points.isEmpty) return Text(labels.routeEmpty, style: style);
    return Row(
      children: [
        Container(
          width: 18,
          height: 4,
          decoration: BoxDecoration(
            color: PosBrand.plum,
            borderRadius: BorderRadius.circular(2),
          ),
        ),
        const SizedBox(width: 8),
        Expanded(
          child: Text(
            '${labels.todayRoute} · ${labels.km(data.totals.distanceMeters)}'
            ' · ${labels.pingRange(data.firstTime, data.lastTime)}',
            style: style,
          ),
        ),
        if (value.isRefreshing || value.isReloading)
          const SizedBox(
            width: 12,
            height: 12,
            child: CircularProgressIndicator(strokeWidth: 1.5),
          ),
      ],
    );
  }
}

class _OrderInHandTile extends StatelessWidget {
  const _OrderInHandTile({
    required this.number,
    required this.order,
    required this.now,
    this.onTap,
  });

  final int number;
  final CourierOrderInHand order;
  final DateTime now;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final labels = CourierTrackingLabels.of(context);
    final theme = Theme.of(context);
    final color = orderPinColor(delivered: false, failed: false);
    final out = order.outSince;
    final arrived = order.arrivedAt;

    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(10),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 6),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            CircleAvatar(
              radius: 12,
              backgroundColor: order.point == null ? kFleetUnknownColor : color,
              child: Text(
                '$number',
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 11,
                  fontWeight: FontWeight.w800,
                ),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    order.customerName.isEmpty
                        ? order.invoice
                        : order.customerName,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.bodyMedium?.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  Text(
                    order.address.isEmpty ? labels.noAddress : order.address,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.bodySmall,
                  ),
                  const SizedBox(height: 4),
                  Wrap(
                    spacing: 6,
                    runSpacing: 4,
                    children: [
                      if (out != null)
                        TrackingPill(
                          label: labels.outFor(now.difference(out)),
                          color: PosBrand.plum,
                          icon: Icons.schedule,
                        ),
                      if (arrived == null && order.hasEta)
                        TrackingPill(
                          key: ValueKey('order-eta-${order.invoice}'),
                          label: order.isLate
                              ? '${labels.eta(order.eta, order.etaMinutes)}'
                                    ' · ${labels.lateBy(order.lateBySeconds)}'
                              : labels.eta(order.eta, order.etaMinutes),
                          color: order.isLate ? kTrackingBad : kTrackingGood,
                          icon: order.isLate
                              ? Icons.warning_amber_rounded
                              : Icons.flag_outlined,
                        ),
                      arrived != null
                          ? TrackingPill(
                              label: labels.arrivedAt(arrived),
                              color: kTrackingCustomer,
                              icon: Icons.place,
                            )
                          : TrackingPill(
                              label: labels.onTheWay,
                              color: kTrackingWarn,
                              icon: Icons.two_wheeler,
                            ),
                      if (order.point == null)
                        TrackingPill(
                          label: labels.unpinned,
                          color: kFleetUnknownColor,
                          icon: Icons.location_off_outlined,
                        ),
                    ],
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// "Label value" on one line, for the compact facts row.
class _InfoPair extends StatelessWidget {
  const _InfoPair({required this.label, required this.value, this.valueColor});

  final String label;
  final String value;
  final Color? valueColor;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          label,
          style: theme.textTheme.bodySmall?.copyWith(
            color: theme.colorScheme.outline,
          ),
        ),
        const SizedBox(width: 4),
        Flexible(
          child: Text(
            value,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: theme.textTheme.bodySmall?.copyWith(
              fontWeight: FontWeight.w700,
              color: valueColor,
            ),
          ),
        ),
      ],
    );
  }
}

/// The grab handle at the top of the phone bottom sheet.
class SheetHandle extends StatelessWidget {
  const SheetHandle({super.key});

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Container(
        margin: const EdgeInsets.only(top: 8, bottom: 8),
        width: 36,
        height: 4,
        decoration: BoxDecoration(
          color: PosBrand.line,
          borderRadius: BorderRadius.circular(2),
        ),
      ),
    );
  }
}
