import 'package:flutter/material.dart';

/// The icon for a category key. An empty key (a server without categories)
/// gets the generic bell; an unknown key gets Other's.
IconData notificationCategoryIcon(String key) => switch (key) {
  'orders' => Icons.receipt_long_outlined,
  'stock' => Icons.inventory_2_outlined,
  'approvals' => Icons.fact_check_outlined,
  'shift' => Icons.schedule,
  'tasks' => Icons.task_alt,
  'chat' => Icons.forum_outlined,
  '' => Icons.notifications_none,
  _ => Icons.more_horiz,
};
