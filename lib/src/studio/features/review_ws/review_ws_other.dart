import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../core/theme/studio_tokens.dart';
import '../../data/models/studio_enums.dart';
import '../../data/models/studio_models.dart';
import '../../data/studio_error.dart';
import '../../shared/media/studio_media_widgets.dart';
import '../../shared/person_name.dart';
import '../../shared/person_text.dart';
import '../../shared/studio_async_view.dart';
import '../decisions/data/decisions_repository.dart';
import '../decisions/presentation/decision_card.dart';
import '../ideas/data/ideas_repository.dart';
import '../ideas/presentation/idea_card.dart';
import '../inbox/presentation/inbox_strings.dart';
import '../inbox/presentation/ui_helpers.dart';
import '../inbox/state/inbox_state.dart';
import '../review/data/review_repository.dart' show inboxCountsProvider;
import 'review_ws_strings.dart';

/// Middle column of a decision: the question's context and the report link.
class DecisionContextPane extends ConsumerWidget {
  const DecisionContextPane({super.key, required this.decisionId});
  final String decisionId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = ReviewWsStrings.of(context);
    final s = InboxStrings.of(context);
    final theme = Theme.of(context);
    final now = ref.watch(studioNowProvider)();
    return StudioAsyncView<StudioDecision>(
      value: ref.watch(decisionProvider(decisionId)),
      onRetry: () => ref.invalidate(decisionProvider(decisionId)),
      empty: StudioEmptyConfig(purpose: t.itemGone, firstStep: t.itemGone),
      builder: (context, d) => ListView(
        key: const ValueKey('rv-decision-context'),
        padding: const EdgeInsets.all(StudioSpacing.xl),
        children: [
          Text(t.context, style: theme.textTheme.labelLarge),
          const SizedBox(height: StudioSpacing.sm),
          PersonText(d.question, style: theme.textTheme.headlineSmall),
          const SizedBox(height: StudioSpacing.sm),
          Text(
            [
              t.raisedBy(personName(d.raisedBy)),
              if (d.status == DecisionStatus.open)
                t.waited(waitedText(s, d.waitingSince, now)),
            ].join(' · '),
            style: theme.textTheme.bodySmall,
          ),
          if (d.context != null && d.context!.isNotEmpty) ...[
            const SizedBox(height: StudioSpacing.lg),
            PersonText(d.context!, style: theme.textTheme.bodyLarge),
          ],
          if (d.report != null) ...[
            const SizedBox(height: StudioSpacing.lg),
            OutlinedButton.icon(
              key: const ValueKey('decision-report'),
              onPressed: () async {
                final uri = Uri.tryParse(d.report!.url);
                if (uri != null) {
                  try {
                    await launchUrl(uri);
                  } catch (_) {}
                }
              },
              icon: const Icon(Icons.open_in_new, size: 16),
              label: Text('${t.openReport}: ${d.report!.title}'),
            ),
          ],
        ],
      ),
    );
  }
}

/// Right column of a decision: the options and the answer buttons (the
/// existing decision card, without the context it shows in the middle).
class DecisionAnswerPane extends ConsumerWidget {
  const DecisionAnswerPane({
    super.key,
    required this.decisionId,
    required this.onAnswered,
  });

  final String decisionId;
  final VoidCallback onAnswered;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = ReviewWsStrings.of(context);
    Future<void> answer(
      int? index,
      String? note,
      String rid, {
      String? text,
    }) async {
      try {
        await ref
            .read(decisionsRepositoryProvider)
            .answer(decisionId, index, note: note, text: text, requestId: rid);
      } on StudioAlreadyDone {
        ref.invalidate(decisionProvider(decisionId));
        ref.invalidate(inboxCountsProvider);
        rethrow;
      }
      ref.invalidate(decisionProvider(decisionId));
      ref.invalidate(decisionsProvider);
      ref.invalidate(inboxCountsProvider);
      onAnswered();
    }

    return StudioAsyncView<StudioDecision>(
      value: ref.watch(decisionProvider(decisionId)),
      onRetry: () => ref.invalidate(decisionProvider(decisionId)),
      empty: StudioEmptyConfig(purpose: t.itemGone, firstStep: t.itemGone),
      builder: (context, d) => ListView(
        key: const ValueKey('rv-decision-answer'),
        padding: const EdgeInsets.all(StudioSpacing.lg),
        children: [
          DecisionCard(decision: d, onAnswer: answer, showContext: false),
        ],
      ),
    );
  }
}

/// Middle column of an idea: where it came from and what it is for.
class IdeaContextPane extends ConsumerWidget {
  const IdeaContextPane({super.key, required this.ideaId});
  final String ideaId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = ReviewWsStrings.of(context);
    final theme = Theme.of(context);
    return StudioAsyncView<StudioIdea>(
      value: ref.watch(_ideaProvider(ideaId)),
      onRetry: () => ref.invalidate(_ideaProvider(ideaId)),
      empty: StudioEmptyConfig(purpose: t.itemGone, firstStep: t.itemGone),
      builder: (context, i) {
        final ref0 = i.sourceReference;
        return ListView(
          key: const ValueKey('rv-idea-context'),
          padding: const EdgeInsets.all(StudioSpacing.xl),
          children: [
            Text(t.context, style: theme.textTheme.labelLarge),
            const SizedBox(height: StudioSpacing.sm),
            PersonText(i.title, style: theme.textTheme.headlineSmall),
            if (i.hook != null && i.hook!.isNotEmpty) ...[
              const SizedBox(height: StudioSpacing.md),
              Text(t.ideaHook, style: theme.textTheme.labelMedium),
              PersonText(i.hook!, style: theme.textTheme.bodyLarge),
            ],
            if (i.angle != null && i.angle!.isNotEmpty) ...[
              const SizedBox(height: StudioSpacing.md),
              Text(t.ideaAngle, style: theme.textTheme.labelMedium),
              PersonText(i.angle!, style: theme.textTheme.bodyLarge),
            ],
            const SizedBox(height: StudioSpacing.lg),
            if (ref0 != null) ...[
              Text(
                '${t.ideaFromRef}: ${ref0.title}',
                style: theme.textTheme.labelMedium,
              ),
              const SizedBox(height: StudioSpacing.sm),
              if (ref0.image != null)
                ConstrainedBox(
                  constraints: const BoxConstraints(maxHeight: 420),
                  child: AspectRatio(
                    aspectRatio: 4 / 5,
                    child: StudioThumb(
                      key: const ValueKey('rv-idea-ref'),
                      media: ref0.image,
                      fit: BoxFit.contain,
                    ),
                  ),
                ),
            ] else
              Text(t.noReference, style: theme.textTheme.bodySmall),
          ],
        );
      },
    );
  }
}

final _ideaProvider = FutureProvider.autoDispose.family<StudioIdea, String>(
  (ref, id) => ref.watch(ideasRepositoryProvider).get(id),
);

/// Right column of an idea: keep or drop (the existing idea card).
class IdeaAnswerPane extends ConsumerWidget {
  const IdeaAnswerPane({
    super.key,
    required this.ideaId,
    required this.onDecided,
  });

  final String ideaId;
  final VoidCallback onDecided;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = ReviewWsStrings.of(context);
    // The card keeps and drops through the ideas list, so it is loaded.
    ref.watch(ideasProvider);
    // The writes announce themselves; this pane moves on when the idea
    // is no longer open.
    ref.listen(_ideaProvider(ideaId), (_, next) {
      final i = next.valueOrNull;
      if (i != null && i.status != IdeaStatus.open) onDecided();
    });
    return StudioAsyncView<StudioIdea>(
      value: ref.watch(_ideaProvider(ideaId)),
      onRetry: () => ref.invalidate(_ideaProvider(ideaId)),
      empty: StudioEmptyConfig(purpose: t.itemGone, firstStep: t.itemGone),
      builder: (context, i) => ListView(
        key: const ValueKey('rv-idea-answer'),
        padding: const EdgeInsets.all(StudioSpacing.lg),
        children: [IdeaCard(idea: i, askUse: true)],
      ),
    );
  }
}

/// Right column in Rate mode: the stars, a comment box, "Not now" and
/// "Previous". Keys 1 to 5 are handled by the workspace.
class RatePane extends StatefulWidget {
  const RatePane({
    super.key,
    required this.title,
    required this.myScore,
    required this.busy,
    required this.canDefer,
    required this.canPrev,
    required this.commentFocus,
    required this.onRate,
    required this.onDefer,
    required this.onPrev,
    this.child,
  });

  final String title;

  /// What I rated it already (listing "rated by me"), else null.
  final int? myScore;
  final bool busy;
  final bool canDefer;
  final bool canPrev;
  final FocusNode commentFocus;
  final void Function(int score, String? comment) onRate;
  final VoidCallback onDefer;
  final VoidCallback onPrev;

  /// Team ratings and the like, under the buttons.
  final Widget? child;

  @override
  State<RatePane> createState() => RatePaneState();
}

class RatePaneState extends State<RatePane> {
  final comment = TextEditingController();

  @override
  void dispose() {
    comment.dispose();
    super.dispose();
  }

  void rate(int score) {
    final c = comment.text.trim();
    widget.onRate(score, c.isEmpty ? null : c);
    comment.clear();
  }

  @override
  Widget build(BuildContext context) {
    final t = ReviewWsStrings.of(context);
    final theme = Theme.of(context);
    return ListView(
      key: const ValueKey('rv-rate'),
      padding: const EdgeInsets.all(StudioSpacing.lg),
      children: [
        PersonText(widget.title, style: theme.textTheme.titleMedium),
        const SizedBox(height: StudioSpacing.lg),
        Text(
          widget.myScore == null ? t.rateThis : t.yourRating,
          style: theme.textTheme.titleSmall,
        ),
        const SizedBox(height: StudioSpacing.sm),
        Row(
          children: [
            for (var n = 1; n <= 5; n++)
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 2),
                  child: widget.myScore == n
                      ? FilledButton(
                          key: ValueKey('rate-star-$n'),
                          onPressed: widget.busy ? null : () => rate(n),
                          child: Text('$n'),
                        )
                      : OutlinedButton(
                          key: ValueKey('rate-star-$n'),
                          onPressed: widget.busy ? null : () => rate(n),
                          child: Text('$n'),
                        ),
                ),
              ),
          ],
        ),
        const SizedBox(height: StudioSpacing.md),
        TextField(
          key: const ValueKey('rate-comment'),
          controller: comment,
          focusNode: widget.commentFocus,
          minLines: 2,
          maxLines: 5,
          decoration: InputDecoration(hintText: t.commentHint),
        ),
        const SizedBox(height: StudioSpacing.lg),
        Wrap(
          spacing: StudioSpacing.sm,
          runSpacing: StudioSpacing.sm,
          children: [
            if (widget.canDefer)
              OutlinedButton(
                key: const ValueKey('rate-defer'),
                onPressed: widget.busy ? null : widget.onDefer,
                child: Text(t.notNow),
              ),
            TextButton.icon(
              key: const ValueKey('rate-prev'),
              onPressed: widget.canPrev ? widget.onPrev : null,
              icon: const Icon(Icons.chevron_left, size: 18),
              label: Text('${t.previous}  Z'),
            ),
          ],
        ),
        if (widget.child != null) ...[
          const SizedBox(height: StudioSpacing.xl),
          widget.child!,
        ],
      ],
    );
  }
}

/// Read helper for a screen that needs the version's rating summary.
String ratingLine(ReviewWsStrings t, PieceVersion v) => v.rating.n == 0
    ? t.noRatingsYet
    : t.ratingSummary(v.rating.avg.toStringAsFixed(1), v.rating.n);
