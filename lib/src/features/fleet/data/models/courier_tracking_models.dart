/// Models for the courier-tracking reads of `jarz_courier.api.tracking`:
///
/// * the additive fields `get_live_positions` gained (status, orders in hand,
///   today's totals),
/// * `get_route` (one courier's whole day: points, stops, orders, alerts),
/// * `get_courier_day_summary` (one row per courier for a day).
///
/// Every parser here is tolerant on purpose. These endpoints ship from another
/// app on its own release train, so an older server simply omits fields and a
/// newer one may spell a key slightly differently; either must degrade to a
/// blank, never to a red screen.
library;

import 'package:latlong2/latlong.dart';

// ── live map additions ──────────────────────────────────────────────────────

/// What the courier is doing right now, as the server classifies it.
enum CourierLiveStatus { moving, stopped, atBranch, atCustomer, offline }

/// Null for a missing or unknown value (an older server, or a newer status).
CourierLiveStatus? parseCourierLiveStatus(dynamic value) {
  final text = _normKey(value);
  return switch (text) {
    'moving' => CourierLiveStatus.moving,
    'stopped' || 'stationary' || 'idle' => CourierLiveStatus.stopped,
    'at_branch' || 'branch' => CourierLiveStatus.atBranch,
    'at_customer' || 'customer' => CourierLiveStatus.atCustomer,
    'offline' => CourierLiveStatus.offline,
    _ => null,
  };
}

/// One invoice currently Out for Delivery with a courier.
class CourierOrderInHand {
  const CourierOrderInHand({
    required this.invoice,
    this.customerName = '',
    this.address = '',
    this.point,
    this.outSince,
    this.arrivedAt,
    this.legStartedAt,
    this.routePosition,
    this.eta,
    this.etaMinutes,
    this.lateBySeconds = 0,
  });

  final String invoice;
  final String customerName;
  final String address;

  /// The address pin; null when the address was never pinned.
  final LatLng? point;
  final DateTime? outSince;
  final DateTime? arrivedAt;
  final DateTime? legStartedAt;

  /// 1-based place in the courier's optimised round; null when the order is
  /// unroutable or the server predates route optimisation.
  final int? routePosition;

  /// Predicted arrival; null when the courier's position is unknown.
  final DateTime? eta;
  final int? etaMinutes;

  /// Seconds the [eta] runs past the order's delivery slot; 0 when on time.
  final int lateBySeconds;

  bool get hasArrived => arrivedAt != null;
  bool get isLate => lateBySeconds > 0;
  bool get hasEta => eta != null || etaMinutes != null;

  factory CourierOrderInHand.fromJson(Map<String, dynamic> json) {
    return CourierOrderInHand(
      invoice: firstNonEmpty(json, const ['invoice', 'name', 'sales_invoice']),
      customerName: firstNonEmpty(json, const ['customer_name', 'customer']),
      address: firstNonEmpty(json, const [
        'address',
        'address_line',
        'short_address',
      ]),
      point: parsePoint(json),
      outSince: parseTime(json['out_since'] ?? json['out_at']),
      arrivedAt: parseTime(json['arrived_at']),
      legStartedAt: parseTime(json['leg_started_at']),
      routePosition: _positiveOrNull(parseInt(json['route_position'])),
      eta: parseTime(json['eta']),
      etaMinutes: parseInt(json['eta_minutes']),
      lateBySeconds: _parseSeconds(json['late_by_s']) ?? 0,
    );
  }
}

int? _positiveOrNull(int? v) => (v == null || v < 1) ? null : v;

int? _parseSeconds(dynamic value) {
  final d = parseDouble(value);
  return d?.round();
}

/// The courier's whole-round summary from the route optimiser.
class CourierRouteSummary {
  const CourierRouteSummary({
    this.totalDuration,
    this.finishAt,
    this.engine = '',
    this.saving,
  });

  /// Driving plus handover time, from the courier's position to the last stop.
  final Duration? totalDuration;
  final DateTime? finishAt;
  final String engine;

  /// How much shorter than the old order of the list; null/zero when none.
  final Duration? saving;

  /// True when the server fell back to straight-line distances.
  bool get isApproximate => engine == 'haversine';

  bool get isEmpty => totalDuration == null && finishAt == null;

  static CourierRouteSummary? tryParse(dynamic raw) {
    if (raw is! Map) return null;
    final json = Map<String, dynamic>.from(raw);
    final total = _parseSeconds(json['total_duration_s']);
    final saving = _parseSeconds(json['saving_s']);
    final summary = CourierRouteSummary(
      totalDuration: total == null ? null : Duration(seconds: total),
      finishAt: parseTime(json['finish_at']),
      engine: firstNonEmpty(json, const ['engine']),
      saving: saving == null ? null : Duration(seconds: saving),
    );
    return summary.isEmpty ? null : summary;
  }
}

/// Today's running totals for one courier.
class CourierTodayStats {
  const CourierTodayStats({
    this.delivered = 0,
    this.failed = 0,
    this.distanceMeters = 0,
  });

  final int delivered;
  final int failed;
  final double distanceMeters;

  factory CourierTodayStats.fromJson(Map<String, dynamic> json) {
    return CourierTodayStats(
      delivered: parseInt(json['delivered']) ?? 0,
      failed: parseInt(json['failed']) ?? 0,
      distanceMeters: _distanceMeters(json) ?? 0,
    );
  }
}

// ── get_route ───────────────────────────────────────────────────────────────

/// One GPS fix on a courier's path.
class RoutePoint {
  const RoutePoint({
    required this.time,
    required this.point,
    this.accuracyMeters,
    this.speed,
    this.mocked = false,
  });

  final DateTime? time;
  final LatLng point;
  final double? accuracyMeters;
  final double? speed;

  /// The device reported a mock-location provider for this fix.
  final bool mocked;

  static RoutePoint? tryParse(dynamic raw) {
    if (raw is List) {
      // Compact array forms: [t, lat, lng] or [lat, lng].
      if (raw.length >= 3) {
        final point = asPoint(parseDouble(raw[1]), parseDouble(raw[2]));
        if (point == null) return null;
        return RoutePoint(time: parseTime(raw[0]), point: point);
      }
      if (raw.length == 2) {
        final point = asPoint(parseDouble(raw[0]), parseDouble(raw[1]));
        if (point == null) return null;
        return RoutePoint(time: null, point: point);
      }
      return null;
    }
    if (raw is! Map) return null;
    final json = Map<String, dynamic>.from(raw);
    final point = parsePoint(json);
    if (point == null) return null;
    return RoutePoint(
      time: parseTime(
        json['t'] ?? json['ts'] ?? json['time'] ?? json['recorded_at'],
      ),
      point: point,
      accuracyMeters: parseDouble(json['acc'] ?? json['accuracy']),
      speed: parseDouble(json['speed']),
      mocked: parseBool(json['mocked'] ?? json['is_mocked']) ?? false,
    );
  }
}

/// Day totals from `get_route`.
class RouteTotals {
  const RouteTotals({
    this.distanceMeters = 0,
    this.first,
    this.last,
    this.movingSeconds = 0,
    this.stationarySeconds = 0,
    this.gapSeconds = 0,
  });

  final double distanceMeters;
  final DateTime? first;
  final DateTime? last;
  final int movingSeconds;
  final int stationarySeconds;
  final int gapSeconds;

  factory RouteTotals.fromJson(Map<String, dynamic> json) {
    return RouteTotals(
      distanceMeters: _distanceMeters(json) ?? 0,
      first: parseTime(json['first'] ?? json['first_ping']),
      last: parseTime(json['last'] ?? json['last_ping']),
      movingSeconds: _seconds(json, 'moving') ?? 0,
      stationarySeconds:
          _seconds(json, 'stationary') ?? _seconds(json, 'stopped') ?? 0,
      gapSeconds: _seconds(json, 'gap') ?? 0,
    );
  }
}

/// Where a stop happened, as `get_route` classifies it.
enum RouteStopKind { branch, customer, other }

RouteStopKind parseRouteStopKind(dynamic value) {
  final text = _normKey(value);
  if (text.contains('branch')) return RouteStopKind.branch;
  if (text.contains('customer')) return RouteStopKind.customer;
  return RouteStopKind.other;
}

/// A stretch of time the courier stood still.
class RouteStop {
  const RouteStop({
    required this.start,
    this.end,
    this.minutes,
    this.point,
    this.kind = RouteStopKind.other,
    this.ongoing = false,
  });

  final DateTime? start;
  final DateTime? end;
  final double? minutes;
  final LatLng? point;
  final RouteStopKind kind;

  /// The courier is still standing there.
  final bool ongoing;

  /// Minutes stood still: the server's figure, else end − start.
  double? get durationMinutes {
    if (minutes != null) return minutes;
    final s = start, e = end;
    if (s == null || e == null) return null;
    return e.difference(s).inSeconds / 60;
  }

  factory RouteStop.fromJson(Map<String, dynamic> json) {
    return RouteStop(
      start: parseTime(json['start'] ?? json['started_at'] ?? json['from']),
      end: parseTime(json['end'] ?? json['ended_at'] ?? json['to']),
      minutes: parseDouble(json['minutes'] ?? json['duration_minutes']),
      point: parsePoint(json),
      kind: parseRouteStopKind(json['kind'] ?? json['type']),
      ongoing: parseBool(json['ongoing']) ?? false,
    );
  }
}

/// A recorded Courier Stop Event (arrived at branch, left customer, ...).
class RouteStopEvent {
  const RouteStopEvent({
    required this.type,
    this.start,
    this.end,
    this.point,
    this.invoice,
  });

  /// The raw event type as the server named it.
  final String type;
  final DateTime? start;
  final DateTime? end;
  final LatLng? point;
  final String? invoice;

  factory RouteStopEvent.fromJson(Map<String, dynamic> json) {
    return RouteStopEvent(
      type: firstNonEmpty(json, const [
        'event_type',
        'kind',
        'type',
        'event',
        'stop_type',
        'title',
      ]),
      start: parseTime(
        json['started_at'] ??
            json['start'] ??
            json['at'] ??
            json['timestamp'] ??
            json['arrived_at'] ??
            json['event_time'],
      ),
      end: parseTime(json['ended_at'] ?? json['end'] ?? json['left_at']),
      point: parsePoint(json),
      invoice: nullIfBlank(json['invoice'] ?? json['sales_invoice']),
    );
  }
}

/// A Courier Anomaly (alert) raised during the day.
class RouteAnomaly {
  const RouteAnomaly({
    required this.type,
    this.name,
    this.severity = '',
    this.at,
    this.point,
    this.details,
    this.invoice,
  });

  final String? name;
  final String type;
  final String severity;
  final DateTime? at;
  final LatLng? point;
  final String? details;
  final String? invoice;

  factory RouteAnomaly.fromJson(Map<String, dynamic> json) {
    return RouteAnomaly(
      name: nullIfBlank(json['name']),
      type: firstNonEmpty(json, const ['anomaly_type', 'type', 'kind']),
      severity: firstNonEmpty(json, const ['severity']),
      at: parseTime(
        json['detected_on'] ?? json['at'] ?? json['time'] ?? json['creation'],
      ),
      point: parsePoint(json),
      details: nullIfBlank(json['details'] ?? json['detail']),
      invoice: nullIfBlank(json['invoice']),
    );
  }
}

/// The stages an order passes through on the road.
enum OrderStage { out, arrived, delivered, failed }

/// Maps a stage key / state label to a stage; null when it is not one.
///
/// Order matters: "out_for_delivery" contains "deliver", and "undelivered"
/// contains it too, so failure and out are tested before delivered.
OrderStage? classifyOrderStage(dynamic value) {
  final text = _normKey(value);
  if (text.isEmpty) return null;
  // Scheduling fields are about the promise, not what happened.
  for (final skip in const [
    'date',
    'slot',
    'window',
    'expected',
    'scheduled',
    'eta',
    'leg_start',
  ]) {
    if (text.contains(skip)) return null;
  }
  if (text.contains('fail') ||
      text.contains('return') ||
      text.contains('cancel') ||
      text.contains('undeliver')) {
    return OrderStage.failed;
  }
  if (text.contains('out') ||
      text.contains('ofd') ||
      text.contains('dispatch')) {
    return OrderStage.out;
  }
  if (text.contains('arriv')) return OrderStage.arrived;
  if (text.contains('deliver') || text.contains('complete')) {
    return OrderStage.delivered;
  }
  return null;
}

/// One order the courier carried that day.
class RouteOrder {
  const RouteOrder({
    required this.invoice,
    this.customer = '',
    this.address = '',
    this.point,
    this.stages = const {},
    this.outcome,
  });

  final String invoice;
  final String customer;
  final String address;
  final LatLng? point;

  /// When each stage happened. A stage can be absent.
  final Map<OrderStage, DateTime> stages;

  /// Final state when the server said so without a time.
  final OrderStage? outcome;

  DateTime? get outAt => stages[OrderStage.out];
  DateTime? get arrivedAt => stages[OrderStage.arrived];
  DateTime? get deliveredAt => stages[OrderStage.delivered];
  DateTime? get failedAt => stages[OrderStage.failed];

  bool get isDelivered =>
      deliveredAt != null || outcome == OrderStage.delivered;
  bool get isFailed => failedAt != null || outcome == OrderStage.failed;

  /// Accepts `stages` as a map (`{stage: time}`), a list
  /// (`[{stage, at}]`), or flat `<stage>_at` keys on the order itself.
  factory RouteOrder.fromJson(Map<String, dynamic> json) {
    final stages = <OrderStage, DateTime>{};
    void put(dynamic key, dynamic time) {
      final stage = classifyOrderStage(key);
      final parsed = parseTime(time);
      if (stage == null || parsed == null) return;
      final existing = stages[stage];
      // Keep the earliest arrival / out, the latest outcome.
      if (existing == null) {
        stages[stage] = parsed;
      } else if (stage == OrderStage.out || stage == OrderStage.arrived) {
        if (parsed.isBefore(existing)) stages[stage] = parsed;
      } else if (parsed.isAfter(existing)) {
        stages[stage] = parsed;
      }
    }

    final raw = json['stages'] ?? json['timeline'] ?? json['states'];
    if (raw is Map) {
      raw.forEach((key, value) {
        if (value is Map) {
          put(key, value['at'] ?? value['time'] ?? value['ts'] ?? value['on']);
        } else {
          put(key, value);
        }
      });
    } else if (raw is List) {
      for (final entry in raw.whereType<Map>()) {
        final map = Map<String, dynamic>.from(entry);
        final key =
            map['stage'] ??
            map['state'] ??
            map['status'] ??
            map['to_state'] ??
            map['name'] ??
            map['label'] ??
            map['event'];
        final time =
            map['at'] ??
            map['time'] ??
            map['ts'] ??
            map['on'] ??
            map['timestamp'] ??
            map['changed_on'] ??
            map['creation'];
        put(key, time);
      }
    }
    // Flat keys on the order itself (`delivered_at`, `out_since`, ...).
    json.forEach((key, value) {
      if (key == 'stages' || key == 'timeline' || key == 'states') return;
      final lower = key.toLowerCase();
      if (lower.endsWith('_at') ||
          lower.endsWith('_on') ||
          lower.endsWith('_since') ||
          lower.endsWith('_time')) {
        put(key, value);
      }
    });

    final state = json['state'] ?? json['status'] ?? json['outcome'];
    return RouteOrder(
      invoice: firstNonEmpty(json, const ['invoice', 'name', 'sales_invoice']),
      customer: firstNonEmpty(json, const ['customer_name', 'customer']),
      address: firstNonEmpty(json, const ['address', 'short_address']),
      point: parsePoint(json),
      stages: stages,
      outcome: classifyOrderStage(state),
    );
  }
}

/// A courier's whole day from `get_route`.
class CourierRoute {
  const CourierRoute({
    this.partyType = '',
    this.party = '',
    this.courierName = '',
    this.points = const [],
    this.totals = const RouteTotals(),
    this.stops = const [],
    this.events = const [],
    this.anomalies = const [],
    this.orders = const [],
  });

  final String partyType;
  final String party;
  final String courierName;

  /// Sorted by time; untimed points keep their payload order at the end.
  final List<RoutePoint> points;
  final RouteTotals totals;
  final List<RouteStop> stops;
  final List<RouteStopEvent> events;
  final List<RouteAnomaly> anomalies;
  final List<RouteOrder> orders;

  bool get isEmpty =>
      points.isEmpty && stops.isEmpty && orders.isEmpty && anomalies.isEmpty;

  /// First moment of the day the replay can show.
  DateTime? get firstTime {
    for (final p in points) {
      if (p.time != null) return p.time;
    }
    return totals.first;
  }

  /// Last moment of the day the replay can show.
  DateTime? get lastTime {
    for (final p in points.reversed) {
      if (p.time != null) return p.time;
    }
    return totals.last;
  }

  /// Polyline points, thinned for drawing.
  List<LatLng> pathForDrawing({int maxPoints = kRouteDrawMaxPoints}) =>
      thinPath([for (final p in points) p.point], maxPoints: maxPoints);

  /// The timed fixes, built once per route. The replay asks [positionAt] ten
  /// times a second; rebuilding a day of points each time was pure waste.
  /// An [Expando] rather than a field, because the class stays `const`.
  static final Expando<List<RoutePoint>> _timedCache = Expando(
    'CourierRoute.timedPoints',
  );

  List<RoutePoint> get _timedPoints => _timedCache[this] ??= points
      .where((p) => p.time != null)
      .toList(growable: false);

  /// Where the courier was at [time], interpolated between the two fixes
  /// around it. Before the first fix → first fix; after the last → last.
  LatLng? positionAt(DateTime time) {
    final timed = _timedPoints;
    if (timed.isEmpty) return points.isEmpty ? null : points.last.point;
    if (!time.isAfter(timed.first.time!)) return timed.first.point;
    if (!time.isBefore(timed.last.time!)) return timed.last.point;

    var lo = 0;
    var hi = timed.length - 1;
    while (hi - lo > 1) {
      final mid = (lo + hi) >> 1;
      if (timed[mid].time!.isAfter(time)) {
        hi = mid;
      } else {
        lo = mid;
      }
    }
    final a = timed[lo], b = timed[hi];
    final span = b.time!.difference(a.time!).inMilliseconds;
    if (span <= 0) return b.point;
    final f = time.difference(a.time!).inMilliseconds / span;
    return LatLng(
      a.point.latitude + (b.point.latitude - a.point.latitude) * f,
      a.point.longitude + (b.point.longitude - a.point.longitude) * f,
    );
  }

  factory CourierRoute.fromJson(Map<String, dynamic> json) {
    List<Map<String, dynamic>> maps(dynamic raw) => raw is List
        ? raw.whereType<Map>().map(Map<String, dynamic>.from).toList()
        : const [];

    final rawPoints = json['points'] ?? json['track'] ?? json['path'];
    final points = <RoutePoint>[
      if (rawPoints is List)
        for (final raw in rawPoints) ?RoutePoint.tryParse(raw),
    ];
    // Stable sort: timed points by time, untimed after them in payload order.
    final indexed = points.asMap().entries.toList()
      ..sort((x, y) {
        final a = x.value.time, b = y.value.time;
        if (a == null && b == null) return x.key.compareTo(y.key);
        if (a == null) return 1;
        if (b == null) return -1;
        final c = a.compareTo(b);
        return c != 0 ? c : x.key.compareTo(y.key);
      });

    final totalsRaw = json['totals'] ?? json['summary'];
    return CourierRoute(
      partyType: firstNonEmpty(json, const ['party_type']),
      party: firstNonEmpty(json, const ['party', 'courier']),
      courierName: firstNonEmpty(json, const [
        'party_name',
        'courier_name',
        'employee_name',
      ]),
      points: [for (final e in indexed) e.value],
      totals: totalsRaw is Map
          ? RouteTotals.fromJson(Map<String, dynamic>.from(totalsRaw))
          : const RouteTotals(),
      stops: maps(json['stops']).map(RouteStop.fromJson).toList(),
      events: maps(json['events']).map(RouteStopEvent.fromJson).toList(),
      anomalies: maps(
        json['anomalies'] ?? json['alerts'],
      ).map(RouteAnomaly.fromJson).toList(),
      orders: maps(
        json['orders'],
      ).map(RouteOrder.fromJson).where((o) => o.invoice.isNotEmpty).toList(),
    );
  }
}

/// Polylines above this many points are thinned before drawing.
const int kRouteDrawMaxPoints = 3000;

/// Evenly drops points so at most [maxPoints] remain, always keeping the
/// first and last. A day of 5-second fixes is ~10k points; drawing every one
/// costs frames for no visible gain at street zoom.
List<LatLng> thinPath(
  List<LatLng> path, {
  int maxPoints = kRouteDrawMaxPoints,
}) {
  if (maxPoints < 2 || path.length <= maxPoints) return path;
  final step = (path.length - 1) / (maxPoints - 1);
  return [
    for (var i = 0; i < maxPoints - 1; i++) path[(i * step).floor()],
    path.last,
  ];
}

// ── day timeline ────────────────────────────────────────────────────────────

enum CourierTimelineKind { firstPing, lastPing, stop, event, orderStage, alert }

/// One row in the replay timeline.
class CourierTimelineEntry {
  const CourierTimelineEntry({
    required this.time,
    required this.kind,
    this.point,
    this.stop,
    this.event,
    this.order,
    this.stage,
    this.anomaly,
  });

  final DateTime time;
  final CourierTimelineKind kind;

  /// Where the map should jump; null when the entry has no place of its own
  /// (the scrubber still moves the courier there).
  final LatLng? point;
  final RouteStop? stop;
  final RouteStopEvent? event;
  final RouteOrder? order;
  final OrderStage? stage;
  final RouteAnomaly? anomaly;
}

/// Stops, order stages and alerts of the day, oldest first.
List<CourierTimelineEntry> buildCourierTimeline(CourierRoute route) {
  final entries = <CourierTimelineEntry>[];
  final first = route.firstTime;
  final last = route.lastTime;
  if (first != null) {
    entries.add(
      CourierTimelineEntry(
        time: first,
        kind: CourierTimelineKind.firstPing,
        point: route.points.isEmpty ? null : route.points.first.point,
      ),
    );
  }
  for (final stop in route.stops) {
    final start = stop.start;
    if (start == null) continue;
    entries.add(
      CourierTimelineEntry(
        time: start,
        kind: CourierTimelineKind.stop,
        point: stop.point,
        stop: stop,
      ),
    );
  }
  for (final event in route.events) {
    final start = event.start;
    if (start == null) continue;
    entries.add(
      CourierTimelineEntry(
        time: start,
        kind: CourierTimelineKind.event,
        point: event.point,
        event: event,
      ),
    );
  }
  for (final order in route.orders) {
    order.stages.forEach((stage, time) {
      entries.add(
        CourierTimelineEntry(
          time: time,
          kind: CourierTimelineKind.orderStage,
          // "Out" happens at the branch, not at the customer's pin.
          point: stage == OrderStage.out ? null : order.point,
          order: order,
          stage: stage,
        ),
      );
    });
  }
  for (final anomaly in route.anomalies) {
    final at = anomaly.at;
    if (at == null) continue;
    entries.add(
      CourierTimelineEntry(
        time: at,
        kind: CourierTimelineKind.alert,
        point: anomaly.point,
        anomaly: anomaly,
      ),
    );
  }
  if (last != null && (first == null || last.isAfter(first))) {
    entries.add(
      CourierTimelineEntry(
        time: last,
        kind: CourierTimelineKind.lastPing,
        point: route.points.isEmpty ? null : route.points.last.point,
      ),
    );
  }
  final indexed = entries.asMap().entries.toList()
    ..sort((x, y) {
      final c = x.value.time.compareTo(y.value.time);
      return c != 0 ? c : x.key.compareTo(y.key);
    });
  return [for (final e in indexed) e.value];
}

// ── get_courier_day_summary ─────────────────────────────────────────────────

/// One courier's day, from `get_courier_day_summary`.
class CourierDaySummary {
  const CourierDaySummary({
    required this.partyType,
    required this.party,
    required this.name,
    this.branch = '',
    this.delivered = 0,
    this.failed = 0,
    this.out = 0,
    this.distanceMeters = 0,
    this.first,
    this.last,
    this.movingSeconds = 0,
    this.stoppedSeconds = 0,
    this.alertsByType = const {},
    this.alertTotal = 0,
  });

  final String partyType;
  final String party;
  final String name;
  final String branch;
  final int delivered;
  final int failed;

  /// Still out for delivery.
  final int out;
  final double distanceMeters;
  final DateTime? first;
  final DateTime? last;
  final int movingSeconds;
  final int stoppedSeconds;
  final Map<String, int> alertsByType;
  final int alertTotal;

  String get displayName => name.isNotEmpty ? name : party;

  bool get canReplay => party.isNotEmpty && partyType.isNotEmpty;

  factory CourierDaySummary.fromJson(Map<String, dynamic> json) {
    // Totals may sit on the row or inside one of these sub-objects.
    final scopes = <Map<String, dynamic>>[
      json,
      for (final key in const ['totals', 'today', 'summary', 'counts', 'stats'])
        if (json[key] is Map) Map<String, dynamic>.from(json[key] as Map),
      if (json['orders'] is Map)
        Map<String, dynamic>.from(json['orders'] as Map),
    ];
    dynamic pick(List<String> keys) {
      for (final scope in scopes) {
        for (final key in keys) {
          final value = scope[key];
          if (value != null && value.toString().trim().isNotEmpty) return value;
        }
      }
      return null;
    }

    int? count(List<String> keys) => parseInt(pick(keys));

    var delivered = count(const [
      'delivered',
      'orders_delivered',
      'delivered_count',
    ]);
    var failed = count(const [
      'failed',
      'orders_failed',
      'failed_count',
      'returned',
    ]);
    var out = count(const [
      'out',
      'out_for_delivery',
      'orders_out',
      'in_hand',
      'ofd',
      'open',
    ]);
    // An orders *list* instead of counts: count it ourselves.
    if (json['orders'] is List && (delivered == null || failed == null)) {
      final orders = (json['orders'] as List).whereType<Map>().map(
        (e) => RouteOrder.fromJson(Map<String, dynamic>.from(e)),
      );
      var d = 0, f = 0, o = 0;
      for (final order in orders) {
        if (order.isFailed) {
          f++;
        } else if (order.isDelivered) {
          d++;
        } else {
          o++;
        }
      }
      delivered ??= d;
      failed ??= f;
      out ??= o;
    }

    double? distance;
    for (final scope in scopes) {
      distance = _distanceMeters(scope);
      if (distance != null) break;
    }
    int? seconds(String stem) {
      for (final scope in scopes) {
        final s = _seconds(scope, stem);
        if (s != null) return s;
      }
      return null;
    }

    final alerts = _alertCounts(
      pick(const [
        'alerts_by_type',
        'alert_counts',
        'anomaly_counts',
        'anomalies_by_type',
        'alerts',
        'anomalies',
      ]),
    );
    final alertSum = alerts.values.fold<int>(0, (a, b) => a + b);

    return CourierDaySummary(
      partyType: firstNonEmpty(json, const ['party_type']),
      party: firstNonEmpty(json, const ['party', 'courier', 'employee']),
      name: firstNonEmpty(json, const [
        'party_name',
        'courier_name',
        'employee_name',
        'full_name',
        'display_name',
      ]),
      branch: firstNonEmpty(json, const ['branch']),
      delivered: delivered ?? 0,
      failed: failed ?? 0,
      out: out ?? 0,
      distanceMeters: distance ?? 0,
      first: parseTime(
        pick(const ['first', 'first_ping', 'first_ping_on', 'first_seen']),
      ),
      last: parseTime(
        pick(const ['last', 'last_ping', 'last_ping_on', 'last_seen']),
      ),
      movingSeconds: seconds('moving') ?? 0,
      stoppedSeconds: seconds('stationary') ?? seconds('stopped') ?? 0,
      alertsByType: alerts,
      alertTotal:
          count(const [
            'alert_total',
            'alerts_total',
            'alert_count',
            'anomaly_count',
          ]) ??
          alertSum,
    );
  }
}

/// Parses the day summary payload: a bare list, or a map holding the list.
List<CourierDaySummary> parseCourierDaySummaries(dynamic payload) {
  dynamic rows = payload;
  if (payload is Map) {
    rows = null;
    for (final key in const ['couriers', 'rows', 'data', 'summary', 'items']) {
      if (payload[key] is List) {
        rows = payload[key];
        break;
      }
    }
    // A single branch group list: {branches: [{couriers: [...]}]}.
    if (rows == null && payload['branches'] is List) {
      rows = [
        for (final group in (payload['branches'] as List).whereType<Map>())
          if (group['couriers'] is List)
            for (final row in (group['couriers'] as List).whereType<Map>())
              {'branch': group['branch'], ...row},
      ];
    }
  }
  if (rows is! List) return const [];
  return rows
      .whereType<Map>()
      .map((e) => CourierDaySummary.fromJson(Map<String, dynamic>.from(e)))
      .where((s) => s.party.isNotEmpty || s.name.isNotEmpty)
      .toList();
}

/// Sorts most delivered first, then fewest failed, then by name.
List<CourierDaySummary> sortDaySummaries(List<CourierDaySummary> rows) {
  final sorted = [...rows];
  sorted.sort((a, b) {
    final d = b.delivered.compareTo(a.delivered);
    if (d != 0) return d;
    final f = a.failed.compareTo(b.failed);
    if (f != 0) return f;
    return a.displayName.toLowerCase().compareTo(b.displayName.toLowerCase());
  });
  return sorted;
}

Map<String, int> _alertCounts(dynamic raw) {
  final counts = <String, int>{};
  if (raw is Map) {
    raw.forEach((key, value) {
      final n = parseInt(value);
      if (n != null && n > 0) counts[key.toString()] = n;
    });
  } else if (raw is List) {
    for (final entry in raw.whereType<Map>()) {
      final type = (entry['anomaly_type'] ?? entry['type'] ?? '')
          .toString()
          .trim();
      if (type.isEmpty) continue;
      final n = parseInt(entry['count']) ?? 1;
      counts[type] = (counts[type] ?? 0) + n;
    }
  }
  return counts;
}

// ── tolerant parsing helpers ────────────────────────────────────────────────

double? parseDouble(dynamic value) {
  if (value is num) {
    final result = value.toDouble();
    return result.isFinite ? result : null;
  }
  if (value is String) {
    final parsed = double.tryParse(value.trim());
    return (parsed != null && parsed.isFinite) ? parsed : null;
  }
  return null;
}

int? parseInt(dynamic value) {
  if (value is int) return value;
  if (value is num) return value.isFinite ? value.round() : null;
  if (value is String) {
    final text = value.trim();
    return int.tryParse(text) ?? double.tryParse(text)?.round();
  }
  return null;
}

bool? parseBool(dynamic value) {
  if (value is bool) return value;
  if (value is num) return value != 0;
  if (value is String) {
    final text = value.trim().toLowerCase();
    if (text == 'true' || text == '1' || text == 'yes') return true;
    if (text == 'false' || text == '0' || text == 'no') return false;
  }
  return null;
}

/// Site-local `YYYY-MM-DD HH:MM:SS` (read as local time, like the device).
DateTime? parseTime(dynamic value) {
  if (value is DateTime) return value;
  if (value is! String) return null;
  final text = value.trim();
  if (text.isEmpty) return null;
  return DateTime.tryParse(text);
}

/// Rejects out-of-range and the 0/0 "no fix" sentinel.
LatLng? asPoint(double? lat, double? lng) {
  if (lat == null || lng == null) return null;
  if (lat < -90 || lat > 90) return null;
  if (lng < -180 || lng > 180) return null;
  if (lat == 0 && lng == 0) return null;
  return LatLng(lat, lng);
}

LatLng? parsePoint(Map<String, dynamic> json) => asPoint(
  parseDouble(json['lat'] ?? json['latitude']),
  parseDouble(json['lng'] ?? json['lon'] ?? json['longitude']),
);

String firstNonEmpty(Map<String, dynamic> json, List<String> keys) {
  for (final key in keys) {
    final value = json[key];
    if (value == null || value is Map || value is List) continue;
    final text = value.toString().trim();
    if (text.isNotEmpty) return text;
  }
  return '';
}

String? nullIfBlank(dynamic value) {
  final text = value?.toString().trim() ?? '';
  return text.isEmpty ? null : text;
}

String _normKey(dynamic value) => (value?.toString() ?? '')
    .trim()
    .toLowerCase()
    .replaceAll(RegExp(r'[\s\-]+'), '_');

double? _distanceMeters(Map<String, dynamic> json) {
  final meters = parseDouble(
    json['distance_m'] ?? json['distance_meters'] ?? json['meters'],
  );
  if (meters != null) return meters;
  final km = parseDouble(json['distance_km'] ?? json['km']);
  return km == null ? null : km * 1000;
}

/// `<stem>_seconds`, else `<stem>_minutes` × 60, else `<stem>_s`.
int? _seconds(Map<String, dynamic> json, String stem) {
  final seconds = parseDouble(json['${stem}_seconds'] ?? json['${stem}_s']);
  if (seconds != null) return seconds.round();
  final minutes = parseDouble(json['${stem}_minutes'] ?? json['${stem}_min']);
  return minutes == null ? null : (minutes * 60).round();
}
