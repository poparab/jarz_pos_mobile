import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../core/frame/studio_frame.dart';
import '../core/theme/studio_tokens.dart';
import '../features/session/state/studio_session_notifier.dart';
import 'studio_tr.dart';

/// Organic or Paid: the one switch the Pieces tab and the Library read.
///
/// * Organic (the default) is the everyday view. The server leaves out pieces
///   whose use is "Paid only" (`mode=organic`).
/// * Paid replaces the Pieces body with the creatives for ads (the four groups
///   of `pieces.paid_view`) and asks the Library for paid-ready files
///   (`mode=paid`).
///
/// The choice is kept per DEVICE (not per person) and survives a reload. Only
/// the founder and the marketing lead may use Paid; for everyone else the
/// switch is not shown and nothing is sent, so a creator never loses a
/// "Paid only" piece from view.
enum ContentMode {
  organic,
  paid;

  String get wire => name;
}

class ContentModeNotifier extends StateNotifier<ContentMode> {
  ContentModeNotifier() : super(ContentMode.organic) {
    _load();
  }

  static const _key = 'studio.mode.device';

  Future<void> _load() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final saved = prefs.getString(_key);
      if (saved == ContentMode.paid.name && mounted) state = ContentMode.paid;
    } catch (_) {
      // No storage (private window): organic stays.
    }
  }

  Future<void> set(ContentMode mode) async {
    state = mode;
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_key, mode.name);
    } catch (_) {
      // Not remembered; still works for this visit.
    }
  }
}

/// What this device last chose (organic until the person touches it).
final studioModeChoiceProvider =
    StateNotifierProvider<ContentModeNotifier, ContentMode>(
      (ref) => ContentModeNotifier(),
    );

/// Whether the person may use the switch: the founder and the lead.
final canUseModeProvider = Provider<bool>((ref) {
  final me = ref.watch(studioSessionProvider).valueOrNull;
  return me != null && me.canSwitchMode;
});

/// The mode in force: the device's choice for the founder and the lead,
/// always organic for the other roles.
final studioModeProvider = Provider<ContentMode>(
  (ref) => ref.watch(canUseModeProvider)
      ? ref.watch(studioModeChoiceProvider)
      : ContentMode.organic,
);

/// What goes in `mode`: `organic` or `paid` for the founder and the lead, null
/// for the other roles (nothing is sent). Watch it wherever a list is
/// fetched, so the list is read again when the switch moves.
///
/// In the new frame there is no Organic / Paid switch (Library and Plan show
/// everything), so nothing is sent.
final modeParamProvider = Provider<String?>(
  (ref) => ref.watch(studioFrameOnProvider)
      ? null
      : ref.watch(canUseModeProvider)
      ? ref.watch(studioModeProvider).wire
      : null,
);

/// What the Library sends as `mode`: `paid` while Paid is on, otherwise
/// nothing (Organic changes nothing in the Library, so it is not sent).
///
/// The session is read only once Paid has been chosen on this device, so a
/// screen that merely lists files (an upload picker, a test harness) never
/// waits on it.
final assetsModeProvider = Provider<String?>(
  (ref) =>
      !ref.watch(studioFrameOnProvider) &&
          ref.watch(studioModeChoiceProvider) == ContentMode.paid &&
          ref.watch(canUseModeProvider)
      ? 'paid'
      : null,
);

/// True while the Paid mode is on (and the person may use it).
final isPaidModeProvider = Provider<bool>(
  (ref) => ref.watch(studioModeProvider) == ContentMode.paid,
);

/// The two-way switch at the top of the Pieces tab and the Library. Nothing
/// is drawn for a role that may not use Paid.
class ContentModeSwitch extends ConsumerWidget {
  const ContentModeSwitch({super.key, this.padding});

  final EdgeInsetsGeometry? padding;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (!ref.watch(canUseModeProvider) || ref.watch(studioFrameOnProvider)) {
      return const SizedBox.shrink();
    }
    final mode = ref.watch(studioModeProvider);
    return Padding(
      padding:
          padding ??
          const EdgeInsets.fromLTRB(
            StudioSpacing.gutter,
            StudioSpacing.sm,
            StudioSpacing.gutter,
            0,
          ),
      child: Align(
        alignment: AlignmentDirectional.centerStart,
        child: SizedBox(
          width: 300,
          child: SegmentedButton<ContentMode>(
            key: const ValueKey('studio-mode-switch'),
            showSelectedIcon: false,
            segments: [
              ButtonSegment(
                value: ContentMode.organic,
                icon: const Icon(Icons.spa_outlined, size: 16),
                label: Text(
                  context.tr('Organic', 'Organic'),
                  key: const ValueKey('mode-organic'),
                ),
              ),
              ButtonSegment(
                value: ContentMode.paid,
                icon: const Icon(Icons.campaign_outlined, size: 16),
                label: Text(
                  context.tr('Paid', 'Paid'),
                  key: const ValueKey('mode-paid'),
                ),
              ),
            ],
            selected: {mode},
            onSelectionChanged: (v) =>
                ref.read(studioModeChoiceProvider.notifier).set(v.first),
          ),
        ),
      ),
    );
  }
}
