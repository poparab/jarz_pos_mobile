import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/theme/studio_theme.dart';
import '../../core/theme/studio_tokens.dart';
import '../../data/models/studio_enums.dart';
import '../../data/models/studio_models.dart';
import '../../shared/media/studio_media_widgets.dart';
import '../../shared/media/studio_pager.dart';
import '../calendar/calendar_strings.dart';
import '../pieces/presentation/piece_widgets.dart'
    show ProblemChecklist, SectionTitle;
import '../review/data/review_repository.dart' show versionProvider;
import 'plan_strings.dart';

/// Where the post panel's links go.
class PostPanelHost {
  const PostPanelHost({this.closePath = '/plan'});

  /// Where Close (wide) and Back (narrow, nothing to pop) go: the week.
  final String closePath;
}

/// Whether the post waits on the founder: its version is In review, or the
/// post state says it needs an approval. Needs a version to open.
bool postWaitsOnFounder(SocialPost post) =>
    post.versionId != null &&
    (post.postState == PostState.needsApproval ||
        post.version?.awaitingReview == true);

/// "Waiting for: founder" and the one button that goes to Review. There is no
/// Approve here: it lives in Review only.
class PostWaitingBanner extends StatelessWidget {
  const PostWaitingBanner({super.key, required this.post});

  final SocialPost post;

  @override
  Widget build(BuildContext context) {
    final t = PlanStrings.of(context);
    return Container(
      key: const ValueKey('plan-waiting'),
      margin: const EdgeInsets.only(top: StudioSpacing.sm),
      padding: const EdgeInsets.all(StudioSpacing.md),
      decoration: BoxDecoration(
        color: StudioColors.blushPale,
        borderRadius: BorderRadius.circular(StudioRadii.md),
        border: Border.all(color: StudioColors.border),
      ),
      child: Row(
        children: [
          const Icon(Icons.hourglass_empty, size: 18),
          const SizedBox(width: StudioSpacing.sm),
          Expanded(
            child: Text(
              t.waitingFor,
              key: const ValueKey('plan-waiting-text'),
              style: Theme.of(context).textTheme.titleSmall,
            ),
          ),
          FilledButton(
            key: const ValueKey('plan-open-in-review'),
            onPressed: () => context.go('/review/v/${post.versionId}'),
            child: Text(t.openInReview),
          ),
        ],
      ),
    );
  }
}

// ------------------------------------------------------------- creative

/// One language of a creative: its files, in order.
class CreativePane {
  const CreativePane(this.lang, this.files);

  /// `ar`, `en`, or null for a creative with one language (no label).
  final String? lang;
  final List<StudioMedia> files;
}

/// The panes of a version, from either data shape.
///
/// * A variant group (two versions, one per language): [version] and its
///   [siblings] each become a pane, AR then EN (`Version.lang`,
///   `Version.siblings`).
/// * One version holding both languages (`Version.langs` = `ar+en`, or the
///   files carry `lang`): its files split by `VersionFile.lang`; a file with
///   no language sits in both panes.
/// * Anything else: one pane with every file.
List<CreativePane> creativePanes(
  PieceVersion version, {
  List<PieceVersion> siblings = const [],
}) {
  List<StudioMedia> files(PieceVersion v) => [
    for (final f in [...v.files]..sort((a, b) => a.position - b.position))
      f.media,
  ];

  final grouped = [version, ...siblings].where((v) => v.lang != null).toList();
  if (grouped.length >= 2) {
    final by = {for (final v in grouped) v.lang!: v};
    return [
      for (final l in const ['ar', 'en'])
        if (by[l] != null) CreativePane(l, files(by[l]!)),
    ];
  }

  final sorted = [...version.files]..sort((a, b) => a.position - b.position);
  final hasAr = sorted.any((f) => f.lang == StudioLang.ar);
  final hasEn = sorted.any((f) => f.lang == StudioLang.en);
  if (hasAr && hasEn) {
    return [
      for (final l in const [StudioLang.ar, StudioLang.en])
        CreativePane(l.wire, [
          for (final f in sorted)
            if (f.lang == l || f.lang == null) f.media,
        ]),
    ];
  }
  return [CreativePane(null, files(version))];
}

/// The creative of a post, large: AR and EN side by side when the version has
/// both, a carousel with arrows and dots inside each pane. A post with no
/// version (or an older server) shows its own files.
class PostCreativePanes extends ConsumerWidget {
  const PostCreativePanes({super.key, required this.post});

  final SocialPost post;

  List<StudioMedia> _own() {
    if (post.files.isNotEmpty) return post.files;
    final frames = [for (final f in post.frames) ?f.asset.media];
    return frames.isNotEmpty ? frames : [?post.thumb];
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = CalendarStrings.of(context);
    final id = post.versionId;
    final version = id == null
        ? null
        : ref.watch(versionProvider(id)).valueOrNull;
    final siblings = <PieceVersion>[];
    if (version != null) {
      for (final sid in version.siblings ?? const <String>[]) {
        final s = ref.watch(versionProvider(sid)).valueOrNull;
        if (s != null) siblings.add(s);
      }
    }
    var panes = version == null
        ? <CreativePane>[]
        : creativePanes(version, siblings: siblings);
    if (panes.isEmpty || panes.every((p) => p.files.isEmpty)) {
      panes = [CreativePane(null, _own())];
    }
    final two = panes.length > 1;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SectionTitle(c.sectionCreative),
        LayoutBuilder(
          builder: (context, box) {
            // Narrow panel: the two languages stack instead of squeezing.
            final side = two && box.maxWidth >= 360;
            final height = side ? 360.0 : 420.0;
            Widget pane(CreativePane p) => SizedBox(
              height: height,
              child: _MediaPane(
                key: ValueKey('post-pane-${p.lang ?? 'one'}'),
                pane: p,
              ),
            );
            if (!two) return pane(panes.first);
            if (side) {
              return Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  for (final (i, p) in panes.indexed) ...[
                    if (i > 0) const SizedBox(width: StudioSpacing.sm),
                    Expanded(child: pane(p)),
                  ],
                ],
              );
            }
            return Column(
              children: [
                for (final p in panes) ...[
                  pane(p),
                  const SizedBox(height: StudioSpacing.sm),
                ],
              ],
            );
          },
        ),
      ],
    );
  }
}

class _MediaPane extends StatefulWidget {
  const _MediaPane({super.key, required this.pane});

  final CreativePane pane;

  @override
  State<_MediaPane> createState() => _MediaPaneState();
}

class _MediaPaneState extends State<_MediaPane> {
  final _controller = PageController();
  int _index = 0;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final files = widget.pane.files;
    final lang = widget.pane.lang;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (lang != null)
          Padding(
            padding: const EdgeInsets.only(bottom: StudioSpacing.xs),
            child: Text(
              lang.toUpperCase(),
              key: ValueKey('post-pane-label-$lang'),
              style: StudioTextStyles.caption,
            ),
          ),
        Expanded(
          child: files.isEmpty
              ? const StudioThumb(media: null)
              : StudioPagerNav(
                  count: files.length,
                  index: _index,
                  onGo: (i) => studioPagerGo(_controller, i),
                  child: PageView(
                    controller: _controller,
                    onPageChanged: (i) => setState(() => _index = i),
                    children: [
                      for (final (i, m) in files.indexed)
                        InkWell(
                          key: ValueKey('post-pane-${lang ?? 'one'}-file-$i'),
                          onTap: () => openStudioMediaViewer(
                            context,
                            items: files,
                            initialIndex: i,
                          ),
                          child: StudioThumb(
                            media: m,
                            fit: BoxFit.contain,
                            radius: BorderRadius.circular(StudioRadii.md),
                          ),
                        ),
                    ],
                  ),
                ),
        ),
        StudioPagerDots(
          count: files.length,
          index: _index,
          onSelected: (i) => studioPagerGo(_controller, i),
        ),
      ],
    );
  }
}

// -------------------------------------------------------------- captions

bool _isArabicChar(int c) =>
    (c >= 0x0600 && c <= 0x06FF) || (c >= 0x0750 && c <= 0x077F);

bool _isLetter(int c) =>
    _isArabicChar(c) || (c >= 0x41 && c <= 0x5A) || (c >= 0x61 && c <= 0x7A);

/// Splits a stacked caption (Arabic, a blank line, English) into its two
/// parts, the way the server does for an old post: a paragraph is Arabic when
/// at least 40% of its letters are Arabic. A paragraph with no letters, or
/// only hashtags and links, stays with the block before it. A caption in one
/// language comes back with the other part null.
({String? ar, String? en}) splitCaption(String caption) {
  final ar = <String>[];
  final en = <String>[];
  var current = ar;
  var seen = false;
  for (final para in caption.split(RegExp(r'\n\s*\n'))) {
    final text = para.trim();
    if (text.isEmpty) continue;
    // Hashtags, mentions and links carry no language.
    final stripped = text.replaceAll(RegExp(r'[#@]\S+|https?://\S+'), '');
    var letters = 0;
    var arabic = 0;
    for (final r in stripped.runes) {
      if (_isLetter(r)) {
        letters++;
        if (_isArabicChar(r)) arabic++;
      }
    }
    if (letters > 0) {
      current = arabic / letters >= 0.4 ? ar : en;
      seen = true;
    } else if (!seen) {
      current = ar;
    }
    current.add(text);
  }
  return (
    ar: ar.isEmpty ? null : ar.join('\n\n'),
    en: en.isEmpty ? null : en.join('\n\n'),
  );
}

/// The caption of a post as AR | EN tabs: `caption_ar` and `caption_en` when
/// the server sends them, else the stacked `caption` split.
({String? ar, String? en}) postCaptions(SocialPost post) {
  final hasParts =
      (post.captionAr ?? '').isNotEmpty || (post.captionEn ?? '').isNotEmpty;
  if (hasParts) {
    return (
      ar: (post.captionAr ?? '').isEmpty ? null : post.captionAr,
      en: (post.captionEn ?? '').isEmpty ? null : post.captionEn,
    );
  }
  return splitCaption(post.caption ?? '');
}

class PostCaptionTabs extends StatefulWidget {
  const PostCaptionTabs({
    super.key,
    required this.post,
    required this.busy,
    required this.onEdit,
  });

  final SocialPost post;
  final bool busy;
  final VoidCallback onEdit;

  @override
  State<PostCaptionTabs> createState() => _PostCaptionTabsState();
}

class _PostCaptionTabsState extends State<PostCaptionTabs> {
  bool _english = false;

  @override
  Widget build(BuildContext context) {
    final c = CalendarStrings.of(context);
    final t = PlanStrings.of(context);
    final caps = postCaptions(widget.post);
    // Open on the language the post is in (an English-only post opens on EN).
    final text = _english ? caps.en : caps.ar;
    final empty = _english ? t.noCaptionEn : t.noCaptionAr;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SectionTitle(c.sectionCaption),
        SegmentedButton<bool>(
          key: const ValueKey('caption-tabs'),
          showSelectedIcon: false,
          segments: [
            ButtonSegment(
              value: false,
              label: Text(t.captionAr, key: const ValueKey('caption-tab-ar')),
            ),
            ButtonSegment(
              value: true,
              label: Text(t.captionEn, key: const ValueKey('caption-tab-en')),
            ),
          ],
          selected: {_english},
          onSelectionChanged: (v) => setState(() => _english = v.first),
        ),
        const SizedBox(height: StudioSpacing.sm),
        if (text == null || text.isEmpty)
          Text(
            empty,
            key: const ValueKey('post-caption-empty'),
            style: Theme.of(context).textTheme.bodySmall,
          )
        else
          Align(
            alignment: AlignmentDirectional.centerStart,
            child: Text(
              text,
              key: ValueKey('post-caption-${_english ? 'en' : 'ar'}'),
              textDirection: _english ? TextDirection.ltr : TextDirection.rtl,
            ),
          ),
        if (widget.post.captionProblems.isNotEmpty) ...[
          const SizedBox(height: StudioSpacing.sm),
          ProblemChecklist(problems: widget.post.captionProblems),
        ],
        if (widget.post.actions.contains('set_caption'))
          Align(
            alignment: AlignmentDirectional.centerStart,
            child: TextButton.icon(
              key: const ValueKey('set-caption'),
              icon: const Icon(Icons.edit_outlined),
              onPressed: widget.busy ? null : widget.onEdit,
              label: Text(c.actionSetCaption),
            ),
          ),
      ],
    );
  }
}
