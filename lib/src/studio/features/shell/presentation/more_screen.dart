import '../../../shared/layout/studio_layout.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:package_info_plus/package_info_plus.dart';

import '../../../core/l10n/studio_locale.dart';
import '../../../core/network/studio_api.dart';
import '../../../core/roles/studio_role.dart';
import '../../../core/theme/studio_tokens.dart';
import '../../../shared/studio_async_view.dart';
import '../../../shared/view_edit_scaffold.dart';
import '../../assistant/presentation/assistant_screen.dart';
import '../../assistant/presentation/assistant_strings.dart';
import '../../frame/frame_strings.dart';
import '../../session/state/studio_session_notifier.dart';
import '../../../core/frame/studio_frame.dart';
import '../../walkthrough/walkthrough_sheet.dart';
import '../../walkthrough/walkthrough_strings.dart';
import '../../jobs/jobs_data.dart' show rolesSeeJobs;
import '../more_common.dart';
import '../more_strings.dart';

/// Where each More entry goes. Shoots and Library sit at the contract's
/// paths (`/shoots`, `/assets`), above the shell.
const _moreRoutes = {
  MoreItem.shoots: '/shoots',
  MoreItem.assets: '/assets',
  MoreItem.references: '/more/references',
  MoreItem.paid: '/more/paid',
  MoreItem.results: '/more/results',
  MoreItem.reports: '/more/reports',
  MoreItem.settings: '/more/settings',
  MoreItem.jobs: '/more/jobs',
};

const _moreIcons = {
  MoreItem.shoots: Icons.videocam_outlined,
  MoreItem.assets: Icons.photo_library_outlined,
  MoreItem.references: Icons.bookmarks_outlined,
  MoreItem.paid: Icons.campaign_outlined,
  MoreItem.results: Icons.insights_outlined,
  MoreItem.reports: Icons.description_outlined,
  MoreItem.settings: Icons.settings_outlined,
  MoreItem.jobs: Icons.checklist,
};

/// The route of the notification settings screen (built elsewhere).
const notificationSettingsRoute = '/inbox/notifications/settings';

/// The entries `session.me` says this person may open, in the server's order.
/// Null while loading or when the call failed (the role list is used then).
final moreNavKeysProvider = FutureProvider.autoDispose<List<String>?>((
  ref,
) async {
  try {
    final me = await ref.watch(studioApiProvider).sessionMe();
    return [for (final n in me.nav) n.key];
  } catch (_) {
    return null;
  }
});

/// The app version, or empty when the platform cannot say (tests).
final moreAppVersionProvider = FutureProvider.autoDispose<String>((ref) async {
  try {
    final info = await PackageInfo.fromPlatform();
    return info.buildNumber.isEmpty
        ? info.version
        : '${info.version}+${info.buildNumber}';
  } catch (_) {
    return '';
  }
});

MoreItem? _itemOfNavKey(String key) => switch (key) {
  'shoots' => MoreItem.shoots,
  'assets' => MoreItem.assets,
  'references' => MoreItem.references,
  'paid' => MoreItem.paid,
  'results' => MoreItem.results,
  'reports' => MoreItem.reports,
  'settings' => MoreItem.settings,
  'jobs' => MoreItem.jobs,
  _ => null,
};

String _labelOf(MoreStrings t, MoreItem i) => switch (i) {
  MoreItem.shoots => t.entryShoots,
  MoreItem.assets => t.entryLibrary,
  MoreItem.references => t.entryReferences,
  MoreItem.paid => t.entryPaid,
  MoreItem.results => t.entryResults,
  MoreItem.reports => t.entryReports,
  MoreItem.settings => t.entrySettings,
  MoreItem.jobs => t.entryJobs,
};

/// The More list: Library, Shoots, References, Paid, Results, Reports,
/// Settings, notification settings, language, sign out and the version.
/// Each entry shows only when `session.me` lists it for this person.
class StudioMoreScreen extends ConsumerWidget {
  const StudioMoreScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = MoreStrings.of(context);
    final role = ref.watch(studioSessionProvider).valueOrNull?.primaryRole;
    final navState = ref.watch(moreNavKeysProvider);
    final nav = navState.valueOrNull;
    final version = ref.watch(moreAppVersionProvider).valueOrNull ?? '';
    // The new frame: the old raw-material Library is "Raw", and on a phone
    // the Library tab is reached from here (the bar has five items).
    final frame = ref.watch(studioFrameOnProvider);
    final fs = FrameStrings.of(context);

    final List<MoreItem> items;
    if (nav != null) {
      items = [
        for (final k in nav) ?_itemOfNavKey(k),
        // The server's menu does not list Jobs; the role decides.
        if (rolesSeeJobs(role) && !nav.contains('jobs')) MoreItem.jobs,
      ];
    } else if (navState.isLoading) {
      // session.me is not in yet: no role-specific entry is shown (a role's
      // list could list a page the server does not give this person).
      items = const <MoreItem>[];
    } else {
      items = role == null ? const <MoreItem>[] : moreOrder[role]!;
    }

    final entries = <Widget>[
      if (frame && !context.isWideScreen)
        ListTile(
          key: const ValueKey('more-library-tab'),
          leading: const Icon(
            Icons.photo_library_outlined,
            color: StudioColors.deepPlum,
          ),
          title: Text(fs.library),
          trailing: const _Chevron(),
          onTap: () => context.go('/library'),
        ),
      for (final item in items)
        ListTile(
          key: ValueKey('more-${item.name}'),
          leading: Icon(_moreIcons[item], color: StudioColors.deepPlum),
          title: Text(
            frame && item == MoreItem.assets ? fs.raw : _labelOf(t, item),
          ),
          trailing: const _Chevron(),
          onTap: () => context.go(_moreRoutes[item]!),
        ),
      // Only roles with a Studio role have the assistant (the server refuses
      // the rest).
      if (role != null)
        ListTile(
          key: const ValueKey('more-assistant'),
          leading: const Icon(Icons.auto_awesome, color: StudioColors.deepPlum),
          title: Text(StudioAssistantStrings.of(context).studioAssistantMore),
          trailing: const _Chevron(),
          onTap: () => context.push(studioAssistantRoute),
        ),
      ListTile(
        key: const ValueKey('more-notifications'),
        leading: const Icon(
          Icons.notifications_outlined,
          color: StudioColors.deepPlum,
        ),
        title: Text(t.entryNotifications),
        trailing: const _Chevron(),
        onTap: () => context.go(notificationSettingsRoute),
      ),
      if (role != null)
        ListTile(
          key: const ValueKey('more-help'),
          leading: const Icon(Icons.help_outline, color: StudioColors.deepPlum),
          title: Text(WalkthroughStrings.of(context).helpEntry),
          subtitle: Text(WalkthroughStrings.of(context).helpEntryHint),
          trailing: const _Chevron(),
          onTap: () => showWalkthrough(context, role),
        ),
    ];
    final account = <Widget>[
      ListTile(
        key: const ValueKey('more-language'),
        leading: const Icon(Icons.translate, color: StudioColors.deepPlum),
        title: Text(t.languageRow),
        trailing: Text(
          t.isArabic ? 'English' : 'العربية',
          style: Theme.of(context).textTheme.bodyMedium,
        ),
        onTap: () {
          final cur = ref.read(studioLocaleProvider);
          ref
              .read(studioLocaleProvider.notifier)
              .state = cur.languageCode == 'ar'
              ? const Locale('en')
              : const Locale('ar');
        },
      ),
      ListTile(
        key: const ValueKey('more-sign-out'),
        leading: const Icon(Icons.logout),
        title: Text(t.signOutRow),
        onTap: () => ref.read(studioSessionProvider.notifier).signOut(),
      ),
    ];
    final versionText = version.isEmpty
        ? null
        : Padding(
            key: const ValueKey('more-version'),
            padding: const EdgeInsets.all(StudioSpacing.gutter),
            child: Text(
              t.appVersion(version),
              textAlign: TextAlign.center,
              style: Theme.of(context).textTheme.bodySmall,
            ),
          );
    Widget cardOf(Widget tile) => Card(
      margin: EdgeInsets.zero,
      clipBehavior: Clip.antiAlias,
      child: tile,
    );

    return ViewEditScaffold(
      contentWidth: StudioContentWidth.full,
      title: t.moreTitle,
      rootTab: true,
      showLanguageSwitch: true,
      actions: [
        moreHelpAction(context, title: t.moreHelpTitle, lines: t.moreHelp),
      ],
      body: items.isEmpty && !navState.isLoading
          ? MoreBody(
              child: StudioEmptyState(
                config: StudioEmptyConfig(
                  purpose: t.moreEmpty,
                  firstStep: t.moreEmptyFirstStep,
                ),
              ),
            )
          : context.isWideScreen
          // Wide: the entries as cards in a grid, the account rows under it.
          ? ListView(
              key: const ValueKey('more-list'),
              padding: const EdgeInsets.all(StudioSpacing.xl),
              children: [
                ResponsiveCardGrid(
                  minCellWidth: 300,
                  maxColumns: 4,
                  children: [for (final e in entries) cardOf(e)],
                ),
                const SizedBox(height: StudioSpacing.xl),
                ResponsiveCardGrid(
                  minCellWidth: 300,
                  maxColumns: 4,
                  children: [for (final e in account) cardOf(e)],
                ),
                ?versionText,
              ],
            )
          : MoreBody(
              child: ListView(
                key: const ValueKey('more-list'),
                padding: const EdgeInsets.symmetric(vertical: StudioSpacing.sm),
                children: [
                  ...entries,
                  const Divider(),
                  ...account,
                  ?versionText,
                ],
              ),
            ),
    );
  }
}

class _Chevron extends StatelessWidget {
  const _Chevron();

  @override
  Widget build(BuildContext context) => Icon(
    Directionality.of(context) == TextDirection.rtl
        ? Icons.chevron_left
        : Icons.chevron_right,
  );
}
