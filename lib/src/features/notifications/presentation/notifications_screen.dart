import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';

import '../../../core/constants/app_routes.dart';
import '../../pos/order_alert/push_tap_route.dart';
import '../data/notification_models.dart';
import '../state/notification_providers.dart';
import 'notification_categories.dart';
import 'notifications_strings.dart';

/// Where a row opens: the same table the tray uses for that push
/// ([pushTapRoute]), else the orders board for a push about one order, else
/// nowhere (the tap only marks it read).
String? notificationTapRoute(AppNotification item) {
  final route = pushTapRoute(item.routingData);
  if (route != null) return route;
  if (item.isAboutOrder) return AppRoutes.kanban;
  return null;
}

/// A day bucket for the list: midnight of [at]'s local day.
DateTime notificationDay(DateTime at) => DateTime(at.year, at.month, at.day);

/// Header for one day: Today, Yesterday, or the full date in the locale.
String notificationDayLabel(
  DateTime? day,
  DateTime now,
  NotificationsStrings t,
  String locale,
) {
  if (day == null) return t.earlier;
  final today = notificationDay(now);
  final date = notificationDay(day);
  if (date == today) return t.today;
  // Calendar arithmetic, not "24 hours ago", so a DST change cannot shift it.
  if (date == DateTime(today.year, today.month, today.day - 1)) {
    return t.yesterday;
  }
  final pattern = day.year == now.year ? 'EEEE d MMMM' : 'EEEE d MMMM yyyy';
  return DateFormat(pattern, locale).format(day);
}

sealed class _Entry {
  const _Entry();
}

class _DayHeader extends _Entry {
  const _DayHeader(this.label);
  final String label;
}

class _Row extends _Entry {
  const _Row(this.item);
  final AppNotification item;
}

class _Footer extends _Entry {
  const _Footer();
}

/// Rows newest first (as the server sends them), with a header before the
/// first row of each day.
List<_Entry> _entries(
  List<AppNotification> items,
  DateTime now,
  NotificationsStrings t,
  String locale, {
  required bool footer,
}) {
  final out = <_Entry>[];
  String? lastLabel;
  for (final item in items) {
    final label = notificationDayLabel(item.sentAt, now, t, locale);
    if (label != lastLabel) {
      out.add(_DayHeader(label));
      lastLabel = label;
    }
    out.add(_Row(item));
  }
  if (footer) out.add(const _Footer());
  return out;
}

/// Every push sent to this user (90 days), newest first, grouped by day.
class NotificationsScreen extends ConsumerWidget {
  const NotificationsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = NotificationsStrings.of(context);
    final state = ref.watch(notificationsListProvider);
    final notifier = ref.read(notificationsListProvider.notifier);
    final serverUnread = ref.watch(
      notificationBadgeProvider.select((b) => b.unread),
    );
    final canMarkAll =
        !state.unavailable && (state.hasUnread || serverUnread > 0);

    Future<void> markAll() async {
      final messenger = ScaffoldMessenger.of(context);
      try {
        await notifier.markAllRead();
      } catch (_) {
        messenger.showSnackBar(SnackBar(content: Text(t.markAllReadFailed)));
      }
    }

    return Scaffold(
      appBar: AppBar(
        title: Text(t.title),
        actions: [
          if (canMarkAll)
            IconButton(
              key: const ValueKey('notifications-mark-all-read'),
              tooltip: t.markAllRead,
              icon: const Icon(Icons.done_all),
              onPressed: markAll,
            ),
        ],
      ),
      body: Column(
        children: [
          if (!state.unavailable) _FilterBar(state: state),
          Expanded(child: _Body(state: state)),
        ],
      ),
    );
  }
}

/// One horizontal row of filters: "Unread only", then "All" and one chip
/// per category the user has rows in (with its unread count). A server
/// without categories gets the "Unread only" chip alone.
class _FilterBar extends ConsumerWidget {
  const _FilterBar({required this.state});

  final NotificationsListState state;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = NotificationsStrings.of(context);
    final notifier = ref.read(notificationsListProvider.notifier);
    final theme = Theme.of(context);
    final categories = state.categories;
    final selected = state.category;
    // A selected category stays reachable even if the server stops listing it.
    final showSelectedExtra =
        selected != null && !categories.any((c) => c.key == selected);

    Widget categoryChip(String key, int unread) {
      final label = t.category(key);
      return Padding(
        padding: const EdgeInsetsDirectional.only(end: 6),
        child: ChoiceChip(
          key: ValueKey('notifications-category-$key'),
          avatar: Icon(notificationCategoryIcon(key), size: 18),
          tooltip: unread > 0 ? t.categoryUnreadTooltip(label, unread) : null,
          label: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(label),
              if (unread > 0) ...[
                const SizedBox(width: 6),
                _CountPill(count: unread, color: theme.colorScheme.error),
              ],
            ],
          ),
          selected: selected == key,
          onSelected: (_) => notifier.setCategory(key),
        ),
      );
    }

    // A plain scrolling Row, not a lazy ListView: at most eight chips, and
    // every one of them stays built (and findable) when scrolled away.
    return SingleChildScrollView(
      key: const ValueKey('notifications-filter-bar'),
      scrollDirection: Axis.horizontal,
      padding: const EdgeInsetsDirectional.fromSTEB(12, 8, 12, 4),
      child: Row(
        children: [
          Padding(
            padding: const EdgeInsetsDirectional.only(end: 6),
            child: FilterChip(
              key: const ValueKey('notifications-unread-only'),
              label: Text(t.unreadOnly),
              selected: state.unreadOnly,
              onSelected: (value) => notifier.setUnreadOnly(value),
            ),
          ),
          if (categories.isNotEmpty || showSelectedExtra) ...[
            Container(
              width: 1,
              height: 24,
              margin: const EdgeInsetsDirectional.only(start: 2, end: 8),
              color: theme.dividerColor,
            ),
            Padding(
              padding: const EdgeInsetsDirectional.only(end: 6),
              child: ChoiceChip(
                key: const ValueKey('notifications-category-all'),
                label: Text(t.allCategories),
                selected: selected == null,
                onSelected: (_) => notifier.setCategory(null),
              ),
            ),
            for (final c in categories) categoryChip(c.key, c.unread),
            if (showSelectedExtra) categoryChip(selected, 0),
          ],
        ],
      ),
    );
  }
}

class _CountPill extends StatelessWidget {
  const _CountPill({required this.count, required this.color});

  final int count;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
      decoration: BoxDecoration(
        color: color,
        borderRadius: BorderRadius.circular(10),
      ),
      child: Text(
        count > 99 ? '99+' : '$count',
        style: TextStyle(
          color: Theme.of(context).colorScheme.onError,
          fontSize: 11,
          fontWeight: FontWeight.w700,
        ),
      ),
    );
  }
}

class _Body extends ConsumerWidget {
  const _Body({required this.state});

  final NotificationsListState state;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = NotificationsStrings.of(context);
    final notifier = ref.read(notificationsListProvider.notifier);

    if (state.unavailable) {
      return _Message(
        icon: Icons.notifications_off_outlined,
        title: t.unavailable,
      );
    }
    if (state.items.isEmpty && state.loading) {
      return const Center(child: CircularProgressIndicator());
    }
    if (state.items.isEmpty && state.error != null) {
      return _Message(
        icon: Icons.cloud_off_outlined,
        title: t.loadFailed,
        action: TextButton(onPressed: notifier.refresh, child: Text(t.retry)),
      );
    }

    final now = ref.watch(notificationsClockProvider)();
    final locale = Localizations.localeOf(context).languageCode;
    final entries = _entries(
      state.items,
      now,
      t,
      locale,
      footer: state.hasMore || state.loadingMore || state.loadMoreError != null,
    );

    return RefreshIndicator(
      onRefresh: notifier.refresh,
      child: state.items.isEmpty
          ? ListView(
              physics: const AlwaysScrollableScrollPhysics(),
              children: [
                _Message(
                  key: const ValueKey('notifications-empty'),
                  icon: Icons.notifications_none,
                  title: state.unreadOnly
                      ? t.emptyUnreadTitle
                      : (state.category != null
                            ? t.emptyCategoryTitle
                            : t.emptyTitle),
                  body: state.unreadOnly || state.category != null
                      ? null
                      : t.emptyBody,
                  action: state.unreadOnly || state.category != null
                      ? TextButton(
                          onPressed: () async {
                            await notifier.setUnreadOnly(false);
                            await notifier.setCategory(null);
                          },
                          child: Text(t.showAll),
                        )
                      : null,
                ),
              ],
            )
          : ListView.builder(
              key: const ValueKey('notifications-list'),
              physics: const AlwaysScrollableScrollPhysics(),
              padding: const EdgeInsetsDirectional.only(bottom: 24),
              itemCount: entries.length,
              itemBuilder: (context, index) {
                final entry = entries[index];
                return switch (entry) {
                  _DayHeader(:final label) => _DayHeaderTile(label: label),
                  _Row(:final item) => NotificationTile(item: item),
                  _Footer() => _LoadMoreFooter(state: state),
                };
              },
            ),
    );
  }
}

class _DayHeaderTile extends StatelessWidget {
  const _DayHeaderTile({required this.label});

  final String label;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsetsDirectional.fromSTEB(16, 16, 16, 6),
      child: Text(
        label,
        style: theme.textTheme.titleSmall?.copyWith(
          color: theme.colorScheme.primary,
          fontWeight: FontWeight.w700,
        ),
      ),
    );
  }
}

/// The last list item. Being built means it is about to scroll into view,
/// so it asks for the next page (also when the first page is too short to
/// scroll at all).
class _LoadMoreFooter extends ConsumerWidget {
  const _LoadMoreFooter({required this.state});

  final NotificationsListState state;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = NotificationsStrings.of(context);
    final notifier = ref.read(notificationsListProvider.notifier);
    if (state.loadMoreError != null) {
      return Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          children: [
            Text(t.loadMoreFailed),
            TextButton(
              key: const ValueKey('notifications-load-more-retry'),
              onPressed: notifier.loadMore,
              child: Text(t.retry),
            ),
          ],
        ),
      );
    }
    if (state.hasMore && !state.loadingMore && !state.loading) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        unawaited(notifier.loadMore());
      });
    }
    return const Padding(
      padding: EdgeInsets.all(16),
      child: Center(
        child: SizedBox(
          width: 24,
          height: 24,
          child: CircularProgressIndicator(strokeWidth: 2),
        ),
      ),
    );
  }
}

/// One notification. Unread rows are tinted, bold and dotted; the body is
/// shown in full, every line of it.
class NotificationTile extends ConsumerWidget {
  const NotificationTile({super.key, required this.item});

  final AppNotification item;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final t = NotificationsStrings.of(context);
    final unread = !item.isRead;
    final locale = Localizations.localeOf(context).languageCode;
    final time = item.sentAt == null
        ? item.sentAtRaw
        : DateFormat.jm(locale).format(item.sentAt!);
    final title = item.title.isNotEmpty ? item.title : t.untitled;

    return Semantics(
      label: unread ? t.unreadLabel : null,
      child: Material(
        key: ValueKey('notification-row-${item.name}'),
        color: unread
            ? theme.colorScheme.primaryContainer.withValues(alpha: 0.45)
            : theme.colorScheme.surface,
        child: InkWell(
          onTap: () => _open(context, ref),
          child: Container(
            decoration: BoxDecoration(
              border: BorderDirectional(
                start: BorderSide(
                  color: unread
                      ? theme.colorScheme.primary
                      : Colors.transparent,
                  width: 3,
                ),
                bottom: BorderSide(
                  color: theme.dividerColor.withValues(alpha: 0.4),
                ),
              ),
            ),
            padding: const EdgeInsetsDirectional.fromSTEB(13, 12, 16, 12),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Icon(
                  notificationCategoryIcon(item.category),
                  color: unread
                      ? theme.colorScheme.primary
                      : theme.colorScheme.onSurfaceVariant,
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Expanded(
                            child: Text(
                              title,
                              style: theme.textTheme.titleSmall?.copyWith(
                                fontWeight: unread
                                    ? FontWeight.w700
                                    : FontWeight.w500,
                              ),
                            ),
                          ),
                          const SizedBox(width: 8),
                          Text(
                            time,
                            style: theme.textTheme.labelSmall?.copyWith(
                              color: theme.colorScheme.onSurfaceVariant,
                            ),
                          ),
                        ],
                      ),
                      if (item.body.isNotEmpty) ...[
                        const SizedBox(height: 4),
                        Text(item.body, style: theme.textTheme.bodyMedium),
                      ],
                    ],
                  ),
                ),
                if (unread)
                  Container(
                    key: ValueKey('notification-unread-dot-${item.name}'),
                    width: 10,
                    height: 10,
                    margin: const EdgeInsetsDirectional.only(start: 8, top: 4),
                    decoration: BoxDecoration(
                      color: theme.colorScheme.primary,
                      shape: BoxShape.circle,
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  /// Mark read, then open the push's screen the way a tray tap would.
  void _open(BuildContext context, WidgetRef ref) {
    if (!item.isRead) {
      unawaited(ref.read(notificationsListProvider.notifier).markRead(item));
    }
    final route = notificationTapRoute(item);
    if (route == null) return;
    final router = GoRouter.maybeOf(context);
    if (router == null) return;
    final current = router.routerDelegate.currentConfiguration.uri.toString();
    if (current == route) {
      // Already the screen under this page: just go back to it.
      Navigator.of(context).maybePop();
      return;
    }
    // Pushed, so Back returns to the list.
    router.push(route);
  }
}

class _Message extends StatelessWidget {
  const _Message({
    super.key,
    required this.icon,
    required this.title,
    this.body,
    this.action,
  });

  final IconData icon;
  final String title;
  final String? body;
  final Widget? action;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(32, 64, 32, 32),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 56, color: theme.colorScheme.onSurfaceVariant),
          const SizedBox(height: 12),
          Text(
            title,
            textAlign: TextAlign.center,
            style: theme.textTheme.titleMedium,
          ),
          if (body != null) ...[
            const SizedBox(height: 6),
            Text(
              body!,
              textAlign: TextAlign.center,
              style: theme.textTheme.bodyMedium?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
          ],
          if (action != null) ...[const SizedBox(height: 8), action!],
        ],
      ),
    );
  }
}
