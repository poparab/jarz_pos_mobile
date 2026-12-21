import 'dart:async';
import 'dart:io' as io;

import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../core/env/app_build_identity.dart';
import '../../core/network/app_upgrade_signal.dart';
import '../../features/about/data/about_release_info_repository.dart';
import '../../features/update_channel/data/update_channel.dart';
import 'app_requirement.dart';

/// Minimum time between two automatic checks on resume.
const kAppReleaseResumeThrottle = Duration(minutes: 10);

/// Mounts the two release mechanisms a non-POS app (Staff, Studio) needs, once,
/// above its routes (use it from `MaterialApp.builder`):
///
///  * the server-driven force-update gate: `get_app_requirement?app=<app>` at
///    start (before login) and on resume, plus any HTTP 426 from the app's Dio
///    (reported through [AppUpgradeSignal] by the session interceptor). A
///    definite "update required" replaces [child] with a blocking page; every
///    failure lets the user in; web and iOS are never blocked.
///  * Shorebird patches (`auto_update` is off in `shorebird.yaml`): check the
///    stable track on launch and on resume, download, then show a small
///    non-blocking "update ready, restart" prompt. A no-op on web and on a
///    build that was not made by Shorebird.
///
/// [enabled] false (the Studio fake mode) renders [child] untouched.
class AppReleaseHost extends ConsumerStatefulWidget {
  const AppReleaseHost({
    super.key,
    required this.app,
    required this.dioProvider,
    required this.child,
    this.enabled = true,
    this.identityLoader,
    this.shorebird,
    this.processExit,
    this.openUrl,
    this.resumeThrottle = kAppReleaseResumeThrottle,
    this.now,
  });

  /// `staff` or `studio`.
  final String app;

  /// The app's own Dio (never one that stamps the POS build headers).
  final Provider<Dio> dioProvider;
  final Widget child;
  final bool enabled;

  // Seams for tests.
  final AppBuildIdentityLoader? identityLoader;
  final ShorebirdUpdateGateway? shorebird;
  final VoidCallback? processExit;
  final Future<bool> Function(Uri uri)? openUrl;
  final Duration resumeThrottle;
  final DateTime Function()? now;

  @override
  ConsumerState<AppReleaseHost> createState() => _AppReleaseHostState();
}

class _AppReleaseHostState extends ConsumerState<AppReleaseHost>
    with WidgetsBindingObserver {
  AppRequirement? _blocked;
  bool _patchReady = false;
  bool _patchDismissed = false;
  bool _checking = false;
  bool _patching = false;
  DateTime? _lastGateCheck;
  DateTime? _lastPatchCheck;
  Future<AppBuildIdentity?>? _identity;

  DateTime _now() => (widget.now ?? DateTime.now)();

  Future<AppBuildIdentity?> _loadIdentity() => _identity ??= () async {
    try {
      return await (widget.identityLoader ?? loadAppBuildIdentity)();
    } catch (_) {
      return null;
    }
  }();

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    AppUpgradeSignal.instance.refusal.addListener(_onRefusal);
    if (widget.enabled) {
      unawaited(_checkGate(force: true));
      unawaited(_checkPatch(force: true));
      // The signal may already hold a 426 from before this widget mounted.
      _onRefusal();
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    AppUpgradeSignal.instance.refusal.removeListener(_onRefusal);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state != AppLifecycleState.resumed || !widget.enabled) return;
    unawaited(_checkGate());
    unawaited(_checkPatch());
  }

  bool _due(DateTime? last) =>
      last == null || _now().difference(last) >= widget.resumeThrottle;

  Future<void> _onRefusal() async {
    final refusal = AppUpgradeSignal.instance.refusal.value;
    if (refusal == null || !widget.enabled) return;
    final identity = await _loadIdentity();
    if (!mounted || identity == null || !identity.isGatable) return;
    setState(
      () => _blocked = AppRequirement(
        updateRequired: true,
        minimumBuild: refusal.minimumBuild,
        downloadUrl: refusal.downloadUrl,
        message: refusal.message,
      ),
    );
  }

  /// Asks the server. A resume check is throttled unless the page is already
  /// up (then it always re-asks, so an installed update clears it at once).
  Future<void> _checkGate({bool force = false}) async {
    if (_checking) return;
    if (!force && _blocked == null && !_due(_lastGateCheck)) return;
    _checking = true;
    try {
      _lastGateCheck = _now();
      final identity = await _loadIdentity();
      if (identity == null || !identity.isGatable) return;
      // A latched 426 must not outlive a floor that was lowered: ask the
      // server from scratch (same escape hatch as the POS gate).
      if (_blocked != null) AppUpgradeSignal.instance.clear();
      final result = await fetchAppRequirement(
        ref.read(widget.dioProvider),
        app: widget.app,
        platform: identity.platform,
        buildNumber: identity.buildNumber,
      );
      if (!mounted) return;
      setState(() => _blocked = result.updateRequired ? result : null);
    } catch (_) {
      // Any failure: let the user in.
    } finally {
      _checking = false;
    }
  }

  Future<void> _checkPatch({bool force = false}) async {
    if (kIsWeb || _patching) return;
    if (!force && !_due(_lastPatchCheck)) return;
    _patching = true;
    try {
      _lastPatchCheck = _now();
      final gateway = widget.shorebird ?? const DefaultShorebirdUpdateGateway();
      const track = PatchTrack.stable;
      var diag = await gateway.readStatus(track: track);
      if (diag.status == ShorebirdPatchStatus.updateAvailable) {
        if (await gateway.downloadUpdate(track: track)) {
          diag = await gateway.readStatus(track: track);
        }
      }
      if (!mounted) return;
      if (diag.status == ShorebirdPatchStatus.restartRequired && !_patchReady) {
        setState(() {
          _patchReady = true;
          _patchDismissed = false;
        });
      }
    } catch (_) {
      // A failed patch check never affects the app.
    } finally {
      _patching = false;
    }
  }

  Future<void> _openDownload(String url) async {
    final uri = Uri.tryParse(url);
    var opened = false;
    if (uri != null && url.isNotEmpty) {
      try {
        opened =
            await (widget.openUrl ??
                (u) => launchUrl(u, mode: LaunchMode.externalApplication))(uri);
      } catch (_) {
        opened = false;
      }
    }
    if (!opened && mounted) {
      _snack(
        _isAr ? 'تعذّر فتح رابط التحميل.' : 'Could not open the download link.',
      );
    }
  }

  void _snack(String text) {
    final messenger = ScaffoldMessenger.maybeOf(context);
    messenger?.showSnackBar(SnackBar(content: Text(text)));
  }

  Future<void> _recheckFromPage() async {
    await _checkGate(force: true);
  }

  bool get _isAr => Localizations.localeOf(context).languageCode == 'ar';

  bool get _canRestart =>
      !kIsWeb && defaultTargetPlatform == TargetPlatform.android;

  void _restart() => (widget.processExit ?? () => io.exit(0))();

  @override
  Widget build(BuildContext context) {
    if (!widget.enabled) return widget.child;
    final blocked = _blocked;
    if (blocked != null) {
      return AppUpdateRequiredPage(
        requirement: blocked,
        isArabic: _isAr,
        onDownload: () => _openDownload(blocked.downloadUrl),
        onRecheck: _recheckFromPage,
        currentBuildLoader: () async => (await _loadIdentity())?.buildNumber,
      );
    }
    return Stack(
      children: [
        Positioned.fill(child: widget.child),
        if (_patchReady && !_patchDismissed)
          Positioned(
            left: 12,
            right: 12,
            bottom: 12,
            child: SafeArea(
              child: _PatchReadyBanner(
                isArabic: _isAr,
                canRestart: _canRestart,
                onRestart: _restart,
                onDismiss: () => setState(() => _patchDismissed = true),
              ),
            ),
          ),
      ],
    );
  }
}

/// Non-blocking "update ready" prompt.
class _PatchReadyBanner extends StatelessWidget {
  const _PatchReadyBanner({
    required this.isArabic,
    required this.canRestart,
    required this.onRestart,
    required this.onDismiss,
  });

  final bool isArabic;
  final bool canRestart;
  final VoidCallback onRestart;
  final VoidCallback onDismiss;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final text = canRestart
        ? (isArabic
              ? 'التحديث جاهز - أعد التشغيل لتطبيقه'
              : 'Update ready - restart to apply')
        : (isArabic
              ? 'التحديث جاهز - أغلق التطبيق وافتحه من جديد'
              : 'Update ready - close and reopen the app');
    return Directionality(
      textDirection: isArabic ? TextDirection.rtl : TextDirection.ltr,
      child: Material(
        key: const Key('app-patch-ready-banner'),
        elevation: 6,
        borderRadius: BorderRadius.circular(12),
        color: theme.colorScheme.inverseSurface,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
          child: Row(
            children: [
              Icon(
                Icons.system_update,
                color: theme.colorScheme.onInverseSurface,
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  text,
                  style: TextStyle(color: theme.colorScheme.onInverseSurface),
                ),
              ),
              if (canRestart)
                TextButton(
                  key: const Key('app-patch-restart'),
                  onPressed: onRestart,
                  child: Text(isArabic ? 'إعادة التشغيل' : 'Restart'),
                ),
              IconButton(
                key: const Key('app-patch-dismiss'),
                // No tooltip: this sits above the Navigator's Overlay.
                icon: Icon(
                  Icons.close,
                  color: theme.colorScheme.onInverseSurface,
                ),
                onPressed: onDismiss,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Full-screen, non-dismissible "update required" page (Arabic + English).
class AppUpdateRequiredPage extends StatefulWidget {
  const AppUpdateRequiredPage({
    super.key,
    required this.requirement,
    required this.isArabic,
    required this.onDownload,
    required this.onRecheck,
    required this.currentBuildLoader,
  });

  final AppRequirement requirement;
  final bool isArabic;
  final VoidCallback onDownload;
  final Future<void> Function() onRecheck;
  final Future<int?> Function() currentBuildLoader;

  @override
  State<AppUpdateRequiredPage> createState() => _AppUpdateRequiredPageState();
}

class _AppUpdateRequiredPageState extends State<AppUpdateRequiredPage> {
  bool _rechecking = false;

  bool get _isIos => !kIsWeb && defaultTargetPlatform == TargetPlatform.iOS;
  int? _current;

  @override
  void initState() {
    super.initState();
    widget.currentBuildLoader().then((v) {
      if (mounted) setState(() => _current = v);
    });
  }

  Future<void> _recheck() async {
    setState(() => _rechecking = true);
    try {
      await widget.onRecheck();
    } finally {
      if (mounted) setState(() => _rechecking = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final ar = widget.isArabic;
    final theme = Theme.of(context);
    final req = widget.requirement;
    final showBuilds = _current != null || req.minimumBuild > 0;
    return Directionality(
      textDirection: ar ? TextDirection.rtl : TextDirection.ltr,
      child: PopScope(
        canPop: false,
        child: Scaffold(
          key: const Key('app-update-required'),
          backgroundColor: theme.colorScheme.surface,
          body: SafeArea(
            child: Center(
              child: SingleChildScrollView(
                padding: const EdgeInsets.all(32),
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 460),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Icon(
                        Icons.system_update,
                        size: 72,
                        color: theme.colorScheme.primary,
                      ),
                      const SizedBox(height: 24),
                      Text(
                        ar ? 'التحديث مطلوب' : 'Update required',
                        textAlign: TextAlign.center,
                        style: theme.textTheme.headlineSmall?.copyWith(
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                      const SizedBox(height: 12),
                      Text(
                        req.message.isNotEmpty
                            ? req.message
                            : (_isIos
                                  ? (ar
                                        ? 'هذا الإصدار من التطبيق لم يعد مدعومًا. حدّث التطبيق من App Store للمتابعة.'
                                        : 'This version of the app is no longer supported. Update it from the App Store to continue.')
                                  : (ar
                                        ? 'هذا الإصدار من التطبيق لم يعد مدعومًا. حمّل آخر إصدار للمتابعة.'
                                        : 'This version of the app is no longer supported. Download the latest version to continue.')),
                        textAlign: TextAlign.center,
                        style: theme.textTheme.bodyMedium,
                      ),
                      if (showBuilds) ...[
                        const SizedBox(height: 20),
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 16,
                            vertical: 10,
                          ),
                          decoration: BoxDecoration(
                            color: theme.colorScheme.surfaceContainerHighest,
                            borderRadius: BorderRadius.circular(8),
                          ),
                          child: Text(
                            ar
                                ? 'إصدارك: ${_current ?? '-'} - المطلوب: ${req.minimumBuild}'
                                : 'Your build: ${_current ?? '-'} - required: ${req.minimumBuild}',
                            textAlign: TextAlign.center,
                            style: theme.textTheme.bodySmall,
                          ),
                        ),
                      ],
                      const SizedBox(height: 28),
                      FilledButton.icon(
                        key: const Key('app-update-download'),
                        onPressed: widget.onDownload,
                        icon: const Icon(Icons.download),
                        label: Text(
                          _isIos
                              ? (ar
                                    ? 'التحديث من App Store'
                                    : 'Update from the App Store')
                              : (ar ? 'تحميل التحديث' : 'Download update'),
                        ),
                      ),
                      const SizedBox(height: 12),
                      OutlinedButton(
                        key: const Key('app-update-recheck'),
                        onPressed: _rechecking ? null : _recheck,
                        child: _rechecking
                            ? const SizedBox(
                                height: 18,
                                width: 18,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                ),
                              )
                            : Text(ar ? 'تحقق مرة أخرى' : 'Check again'),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
