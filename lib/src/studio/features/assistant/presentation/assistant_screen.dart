import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:image_picker/image_picker.dart';

import '../../../core/router/studio_screen.dart';
import '../../../core/theme/studio_tokens.dart';
import '../../../shared/language_switch.dart';
import '../../../shared/studio_toast.dart';
import '../data/assistant_models.dart';
import '../state/assistant_notifier.dart';
import 'assistant_strings.dart';
import 'widgets/assistant_composer_bar.dart';
import 'widgets/assistant_draft_cards.dart';
import 'widgets/assistant_mode_sheet.dart';
import 'widgets/assistant_turn_views.dart';

/// The route of the history page; it pops with the thread to open.
const studioAssistantHistoryRoute = '/assistant/history';
const studioAssistantRoute = '/assistant';

/// Studio Assistant: a conversation. A voice note, typed text and photos go
/// out as ONE message and become draft cards the person edits and confirms.
/// Nothing is saved until Confirm.
class StudioAssistantScreen extends ConsumerStatefulWidget {
  const StudioAssistantScreen({super.key, this.nudge, this.record});

  /// `/assistant?nudge=…&record=…` (a nudge's link): that nudge's text is put
  /// in the field once the bootstrap is in.
  final String? nudge;
  final String? record;

  @override
  ConsumerState<StudioAssistantScreen> createState() =>
      _StudioAssistantScreenState();
}

class _StudioAssistantScreenState extends ConsumerState<StudioAssistantScreen> {
  final TextEditingController _text = TextEditingController();
  final ScrollController _scroll = ScrollController();
  final ImagePicker _picker = ImagePicker();
  StudioAssistantNotifier? _bound;

  StudioAssistantNotifier get _notifier =>
      ref.read(studioAssistantProvider.notifier);

  @override
  void initState() {
    super.initState();
    _bound = _notifier..typedTextSource = () => _text.text;
    if (widget.nudge != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _applyLinkedNudge());
    }
  }

  @override
  void dispose() {
    _bound?.typedTextSource = null;
    _text.dispose();
    _scroll.dispose();
    super.dispose();
  }

  bool _prefillFrom(StudioAssistantBootstrap b) {
    for (final n in b.nudges) {
      if (n.nudge == widget.nudge &&
          (widget.record == null || n.record == widget.record) &&
          (n.prefillText ?? '').isNotEmpty) {
        _notifier.prefill(n.prefillText!);
        return true;
      }
    }
    return false;
  }

  /// Waits for the bootstrap, then prefills from the linked nudge.
  Future<void> _applyLinkedNudge() async {
    for (var i = 0; i < 50 && mounted; i++) {
      final b = ref.read(studioAssistantProvider).bootstrap;
      if (b != null) {
        if (_prefillFrom(b)) return;
        // Not in the list we have: fetch it again once, then say so plainly.
        await _notifier.loadBootstrap();
        if (!mounted) return;
        final fresh = ref.read(studioAssistantProvider).bootstrap;
        if (fresh == null || !_prefillFrom(fresh)) {
          _toast(StudioAssistantStrings.of(context).studioAssistantNudgeGone);
        }
        return;
      }
      await Future<void>.delayed(const Duration(milliseconds: 100));
    }
  }

  void _toast(String message) => showStudioToast(message);

  Future<void> _send() async {
    FocusScope.of(context).unfocus();
    await _notifier.sendText(_text.text);
  }

  Future<void> _toggleMic(StudioAssistantState state) async {
    if (state.phase == AssistantPhase.recording) {
      final t = _text.text.trim();
      await _notifier.stopRecordingAndSend(text: t.isEmpty ? null : t);
    } else {
      FocusScope.of(context).unfocus();
      await _notifier.startRecording();
    }
  }

  Future<void> _pickImages(ImageSource source) async {
    final s = StudioAssistantStrings.of(context);
    final st = ref.read(studioAssistantProvider);
    final room = st.maxPhotos - st.attachments.length;
    if (room <= 0) {
      _toast(s.studioAssistantPhotosMax);
      return;
    }
    final files = <XFile>[];
    try {
      if (source == ImageSource.gallery) {
        files.addAll(
          await _picker.pickMultiImage(
            maxWidth: 2000,
            imageQuality: 80,
            limit: room < 2 ? null : room,
          ),
        );
      } else {
        final f = await _picker.pickImage(
          source: source,
          maxWidth: 2000,
          imageQuality: 80,
        );
        if (f != null) files.add(f);
      }
    } catch (e) {
      if (mounted) _toast(s.errorText(e));
      return;
    }
    if (files.isEmpty || !mounted) return;
    final photos = <AssistantPhoto>[
      for (final f in files)
        AssistantPhoto(bytes: await f.readAsBytes(), mime: _mime(f)),
    ];
    if (!mounted) return;
    if (!_notifier.addPhotos(photos) &&
        ref.read(studioAssistantProvider).attachments.length >= st.maxPhotos) {
      _toast(s.studioAssistantPhotosMax);
    }
  }

  static String _mime(XFile f) {
    final m = f.mimeType;
    if (m != null && m.startsWith('image/')) return m;
    final n = f.name.toLowerCase();
    if (n.endsWith('.png')) return 'image/png';
    if (n.endsWith('.webp')) return 'image/webp';
    if (n.endsWith('.heic')) return 'image/heic';
    return 'image/jpeg';
  }

  Future<void> _openHistory() async {
    final thread = await context.push<String>(studioAssistantHistoryRoute);
    if (thread == null || thread.isEmpty || !mounted) return;
    await _notifier.openThread(thread);
  }

  Future<void> _pickMode(StudioAssistantState state) async {
    final boot = state.bootstrap;
    if (boot == null) return;
    final choice = await showStudioAssistantModeSheet(
      context,
      allowedKinds: boot.allowedKinds,
      selectedKind: state.selectedKind,
      briefingAllowed: boot.briefingAllowed,
      briefingEnabled: state.acceptsInput,
    );
    if (choice == null || !mounted) return;
    switch (choice) {
      case AssistantModeAuto():
        _notifier.selectKind(null);
      case AssistantModeBriefing():
        _notifier.loadBriefing();
      case AssistantModeWeek():
        _notifier.loadBriefing(week: true);
      case AssistantModeKind(:final kind):
        _notifier.selectKind(kind);
    }
  }

  int _signature(StudioAssistantState s) => Object.hash(
    s.turns.length,
    s.phase,
    s.liveText,
    s.briefingLoading,
    s.threadLoading,
    s.turns.expand((t) => t.cards).map((c) => c.status).join(','),
  );

  void _scrollToEnd() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_scroll.hasClients) return;
      _scroll.animateTo(
        _scroll.position.maxScrollExtent,
        duration: const Duration(milliseconds: 250),
        curve: Curves.easeOut,
      );
    });
  }

  @override
  Widget build(BuildContext context) {
    final s = StudioAssistantStrings.of(context);
    final state = ref.watch(studioAssistantProvider);

    ref.listen<StudioAssistantState>(studioAssistantProvider, (prev, next) {
      if (next.error != null && next.errorSerial != (prev?.errorSerial ?? 0)) {
        _toast(s.errorText(next.error));
      }
      if (next.sentSerial != (prev?.sentSerial ?? 0)) _text.clear();
      if (next.prefillSerial != (prev?.prefillSerial ?? 0) &&
          next.prefillText != null) {
        _text.value = TextEditingValue(
          text: next.prefillText!,
          selection: TextSelection.collapsed(offset: next.prefillText!.length),
        );
      }
      if (prev == null || _signature(prev) != _signature(next)) _scrollToEnd();
    });

    final locked = state.isBusy || state.phase == AssistantPhase.recording;
    final historyLocked = locked || state.hasOpenDraft;
    return Scaffold(
      appBar: AppBar(
        leading: BackButton(
          key: const ValueKey('back'),
          onPressed: () =>
              context.canPop() ? context.pop() : context.go(StudioRoutes.today),
        ),
        title: Text(s.studioAssistantTitle),
        actions: [
          IconButton(
            key: const ValueKey('assistant-history'),
            tooltip: s.studioAssistantHistoryTooltip,
            icon: const Icon(Icons.history),
            onPressed: historyLocked ? null : _openHistory,
          ),
          if (!state.isEmpty || state.threadId != null)
            IconButton(
              key: const ValueKey('assistant-new'),
              tooltip: s.studioAssistantNewConversation,
              icon: const Icon(Icons.add_comment_outlined),
              onPressed: locked ? null : _notifier.newConversation,
            ),
          IconButton(
            key: const ValueKey('assistant-speaker'),
            tooltip: state.speakerOn
                ? s.studioAssistantSpeakerOn
                : s.studioAssistantSpeakerOff,
            icon: Icon(
              state.speakerOn ? Icons.volume_up : Icons.volume_off_outlined,
            ),
            onPressed: () => _notifier.setSpeaker(!state.speakerOn),
          ),
          const LanguageSwitchButton(),
        ],
      ),
      body: SafeArea(child: _body(context, state)),
    );
  }

  Widget _body(BuildContext context, StudioAssistantState state) {
    final s = StudioAssistantStrings.of(context);
    if (state.bootstrapLoading && state.bootstrap == null) {
      return const Center(child: CircularProgressIndicator());
    }
    final boot = state.bootstrap;
    if (boot == null) {
      return _Centered(
        icon: Icons.cloud_off_outlined,
        text: state.bootstrapError == null
            ? s.studioAssistantLoadFailed
            : '${s.studioAssistantLoadFailed}\n${s.errorText(state.bootstrapError)}',
        action: FilledButton.tonal(
          key: const ValueKey('assistant-retry'),
          onPressed: _notifier.loadBootstrap,
          child: Text(s.studioAssistantRetry),
        ),
      );
    }
    final recording = state.phase == AssistantPhase.recording;
    final mode = state.selectedKind;
    return Column(
      children: [
        if (boot.shadow || !boot.configured)
          Container(
            key: const ValueKey('assistant-banner'),
            width: double.infinity,
            color: StudioColors.warning.withValues(alpha: 0.12),
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
            child: Text(
              !boot.configured
                  ? s.studioAssistantNotConfigured
                  : s.studioAssistantShadow,
              style: Theme.of(context).textTheme.bodySmall,
            ),
          ),
        Expanded(child: _conversation(context, state, boot)),
        AssistantComposerBar(
          controller: _text,
          photos: [for (final p in state.attachments) p.bytes],
          maxPhotos: state.maxPhotos,
          canType: state.acceptsInput,
          recording: recording,
          recordingSeconds: state.recordingSeconds,
          maxSeconds: state.maxAudioSeconds,
          modeLabel: mode == null
              ? s.studioAssistantKindAuto
              : s.kindLabel(mode),
          modeIcon: mode == null
              ? Icons.auto_awesome
              : studioAssistantKindIcon(mode),
          onModeTap: () => _pickMode(state),
          onSend: _send,
          onMic: () => _toggleMic(state),
          onCancelRecording: _notifier.cancelRecording,
          onCamera: () => _pickImages(ImageSource.camera),
          onGallery: () => _pickImages(ImageSource.gallery),
          onRemovePhoto: _notifier.removePhoto,
        ),
      ],
    );
  }

  Widget _conversation(
    BuildContext context,
    StudioAssistantState state,
    StudioAssistantBootstrap boot,
  ) {
    final s = StudioAssistantStrings.of(context);
    if (state.isEmpty && !state.threadLoading && !state.briefingLoading) {
      return _EmptyState(
        nudges: boot.nudges,
        onNudge: (n) => _notifier.prefill(n.prefillText ?? n.title),
        briefReady: boot.briefReady && state.acceptsInput,
        weekReady: boot.briefWeekReady && state.acceptsInput,
        onBrief: () => _notifier.loadBriefing(),
        onWeek: () => _notifier.loadBriefing(week: true),
        examples: [
          if (boot.allows(StudioAssistantKind.idea))
            s.studioAssistantExampleIdea,
          if (boot.allows(StudioAssistantKind.task))
            s.studioAssistantExampleTask,
          if (boot.allows(StudioAssistantKind.shoot))
            s.studioAssistantExampleShoot,
          if (boot.allows(StudioAssistantKind.comment))
            s.studioAssistantExampleComment,
          if (boot.allows(StudioAssistantKind.ask)) s.studioAssistantExampleAsk,
        ],
        onExample: (t) => _text.text = t,
      );
    }
    // The last confirmed card offers "New request".
    String? lastDone;
    for (final t in state.turns) {
      for (final c in t.cards) {
        if (c.status == AssistantCardStatus.confirmed) lastDone = c.request;
      }
    }
    final children = <Widget>[];
    for (final t in state.turns) {
      children.add(
        AssistantUserBubble(
          text: t.userText,
          transcript: t.transcript,
          thumbs: t.thumbs,
          imageCount: t.imageCount,
        ),
      );
      for (final c in t.cards) {
        final w = _cardView(context, state, boot, c, lastDone);
        if (w != null) children.add(w);
      }
    }
    if (state.phase == AssistantPhase.sending) {
      children
        ..add(
          AssistantUserBubble(
            text: state.liveText,
            thumbs: state.liveThumbs,
            imageCount: state.liveThumbs.length,
          ),
        )
        ..add(_Working(label: s.studioAssistantThinking));
    }
    if (state.briefingLoading || state.threadLoading) {
      children.add(_Working(label: s.studioAssistantThinking));
    }
    return ListView.separated(
      key: const ValueKey('assistant-list'),
      controller: _scroll,
      padding: const EdgeInsets.all(StudioSpacing.gutter),
      itemCount: children.length,
      separatorBuilder: (_, _) => const SizedBox(height: StudioSpacing.sm),
      itemBuilder: (_, i) => children[i],
    );
  }

  Widget? _cardView(
    BuildContext context,
    StudioAssistantState state,
    StudioAssistantBootstrap boot,
    AssistantCard c,
    String? lastDone,
  ) {
    final s = StudioAssistantStrings.of(context);
    switch (c.status) {
      case AssistantCardStatus.discarded:
        return AssistantStatusLine(
          key: ValueKey('discarded-${c.request}'),
          text: '${s.kindLabel(c.kind)} · ${s.studioAssistantDiscarded}',
          icon: Icons.delete_outline,
        );
      case AssistantCardStatus.confirmed:
        return AssistantDoneTile(
          card: c,
          onNew: c.request == lastDone && !state.hasOpenDraft
              ? _notifier.newConversation
              : null,
        );
      case AssistantCardStatus.answered:
        return c.kind == StudioAssistantKind.unsupported
            ? AssistantStatusLine(
                key: ValueKey('unsupported-${c.request}'),
                text: (c.result.say ?? '').isEmpty
                    ? s.studioAssistantUnsupported
                    : c.result.say!,
              )
            : AssistantAnswerView(result: c.result);
      case AssistantCardStatus.posting:
        return AssistantStatusLine(
          key: ValueKey('posting-${c.request}'),
          text: '${s.kindLabel(c.kind)} · ${s.studioAssistantPosting}',
          icon: Icons.hourglass_top,
        );
      case AssistantCardStatus.draft:
      case AssistantCardStatus.confirming:
      case AssistantCardStatus.discarding:
        if (c.draft == null) {
          // Failed with no draft to retry: the server's words and nothing
          // to edit.
          return AssistantStatusLine(
            key: ValueKey('failed-${c.request}'),
            text: s.errorText(c.error ?? c.result.error ?? c.result.answer),
            icon: Icons.error_outline,
            color: StudioColors.danger,
          );
        }
        return StudioDraftCard(
          card: c,
          boot: boot,
          // A message is being sent (or recorded): card buttons wait, so a
          // failed send cannot race a confirm / discard.
          locked: state.isBusy || state.phase == AssistantPhase.recording,
          onChanged: (d) => _notifier.editDraft(c.request, d),
          onConfirm: (twice) => _notifier.confirm(c.request, twice: twice),
          onDiscard: () => _notifier.discard(c.request),
          onFollowUp: (t) => _notifier.sendFollowUp(c.request, t),
        );
    }
  }
}

class _Working extends StatelessWidget {
  const _Working({required this.label});
  final String label;

  @override
  Widget build(BuildContext context) => Padding(
    key: const ValueKey('assistant-working'),
    padding: const EdgeInsets.symmetric(vertical: 8),
    child: Row(
      children: [
        const SizedBox(
          width: 18,
          height: 18,
          child: CircularProgressIndicator(strokeWidth: 2),
        ),
        const SizedBox(width: 10),
        Text(label),
      ],
    ),
  );
}

class _EmptyState extends StatelessWidget {
  const _EmptyState({
    required this.examples,
    required this.onExample,
    this.nudges = const [],
    this.onNudge,
    this.briefReady = false,
    this.weekReady = false,
    this.onBrief,
    this.onWeek,
  });
  final List<AssistantNudge> nudges;
  final void Function(AssistantNudge)? onNudge;
  final bool briefReady;
  final bool weekReady;
  final VoidCallback? onBrief;
  final VoidCallback? onWeek;
  final List<String> examples;
  final void Function(String) onExample;

  @override
  Widget build(BuildContext context) {
    final s = StudioAssistantStrings.of(context);
    final theme = Theme.of(context);
    return ListView(
      key: const ValueKey('assistant-empty'),
      padding: const EdgeInsets.all(StudioSpacing.xl),
      children: [
        if (nudges.isNotEmpty) ...[
          Text(s.studioAssistantNudgesTitle, style: theme.textTheme.labelLarge),
          const SizedBox(height: 6),
          for (final n in nudges)
            Card(
              key: ValueKey('nudge-${n.id}'),
              margin: const EdgeInsets.only(bottom: 8),
              child: ListTile(
                dense: true,
                leading: Icon(
                  Icons.notifications_active_outlined,
                  color: n.read
                      ? StudioColors.plumMuted
                      : StudioColors.berryPink,
                ),
                title: Text(n.title),
                subtitle: n.body.isEmpty ? null : Text(n.body),
                onTap: onNudge == null ? null : () => onNudge!(n),
              ),
            ),
        ],
        if (briefReady)
          Card(
            key: const ValueKey('brief-card'),
            margin: const EdgeInsets.only(bottom: 8),
            child: ListTile(
              leading: const Icon(Icons.wb_sunny_outlined),
              title: Text(s.studioAssistantMorningBrief),
              subtitle: Text(s.studioAssistantMorningBriefHint),
              onTap: onBrief,
            ),
          ),
        if (weekReady)
          Card(
            key: const ValueKey('week-card'),
            margin: const EdgeInsets.only(bottom: 8),
            child: ListTile(
              leading: const Icon(Icons.date_range_outlined),
              title: Text(s.studioAssistantKindWeek),
              subtitle: Text(s.studioAssistantWeekBriefHint),
              onTap: onWeek,
            ),
          ),
        const SizedBox(height: 24),
        const Icon(Icons.auto_awesome, size: 44, color: StudioColors.berryPink),
        const SizedBox(height: 12),
        Text(
          s.studioAssistantGreeting,
          textAlign: TextAlign.center,
          style: theme.textTheme.titleMedium,
        ),
        const SizedBox(height: 20),
        if (examples.isNotEmpty)
          Text(s.studioAssistantTryAsking, style: theme.textTheme.labelLarge),
        const SizedBox(height: 8),
        for (var i = 0; i < examples.length; i++)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: ActionChip(
              key: ValueKey('example-$i'),
              avatar: const Icon(Icons.north_east, size: 16),
              label: Text(examples[i]),
              onPressed: () => onExample(examples[i]),
            ),
          ),
      ],
    );
  }
}

class _Centered extends StatelessWidget {
  const _Centered({required this.icon, required this.text, this.action});
  final IconData icon;
  final String text;
  final Widget? action;

  @override
  Widget build(BuildContext context) => Center(
    child: Padding(
      padding: const EdgeInsets.all(32),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 40, color: StudioColors.plumMuted),
          const SizedBox(height: 12),
          Text(text, textAlign: TextAlign.center),
          if (action != null) ...[const SizedBox(height: 16), action!],
        ],
      ),
    ),
  );
}
