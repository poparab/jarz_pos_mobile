import 'package:flutter/material.dart';

import '../../core/theme/studio_tokens.dart';
import '../../data/models/studio_enums.dart';
import '../../data/models/studio_models.dart';
import '../../shared/media/studio_media_widgets.dart';
import '../../shared/media/studio_pager.dart';
import '../review/presentation/review_helpers.dart';
import 'review_ws_strings.dart';

/// Which language panes the creative column shows.
enum LangMode { ar, en, both }

/// One language of the creative: its files, in order.
class LangPane {
  const LangPane(this.lang, this.media);

  /// `ar`, `en`, or null for a creative with no language on its files.
  final StudioLang? lang;
  final List<StudioMedia> media;
}

StudioLang? _langOf(String? s) => switch (s) {
  'ar' => StudioLang.ar,
  'en' => StudioLang.en,
  _ => null,
};

/// The panes of a version (spec 3.2 and 4.1).
///
/// 1. Language data: this version is one language of a variant group and its
///    [siblings] hold the other language, so each version is a pane.
/// 2. Otherwise the files of the one version are grouped by `VersionFile.lang`;
///    a file with no language belongs to both panes.
/// 3. With no language information at all (or only one language) one pane.
List<LangPane> langPanes(PieceVersion v, List<PieceVersion> siblings) {
  final own = _langOf(v.lang);
  if (own != null && siblings.isNotEmpty) {
    final byLang = <StudioLang, List<StudioMedia>>{own: versionMedia(v)};
    for (final s in siblings) {
      final l = _langOf(s.lang);
      if (l != null && !byLang.containsKey(l)) byLang[l] = versionMedia(s);
    }
    if (byLang.length > 1) {
      return [
        for (final l in [StudioLang.ar, StudioLang.en])
          if (byLang.containsKey(l)) LangPane(l, byLang[l]!),
      ];
    }
  }
  final files = [...v.files]..sort((a, b) => a.position - b.position);
  final ar = <StudioMedia>[];
  final en = <StudioMedia>[];
  final shared = <StudioMedia>[];
  for (final f in files) {
    switch (f.lang) {
      case StudioLang.ar:
        ar.add(f.media);
      case StudioLang.en:
        en.add(f.media);
      default:
        shared.add(f.media);
    }
  }
  if (v.frames.isEmpty && ar.isNotEmpty && en.isNotEmpty) {
    // Keep the order of the files inside each pane.
    final order = {for (final f in files) f.media.id: f.position};
    List<StudioMedia> merged(List<StudioMedia> a) =>
        [...a, ...shared]..sort((x, y) => order[x.id]! - order[y.id]!);
    return [
      LangPane(StudioLang.ar, merged(ar)),
      LangPane(StudioLang.en, merged(en)),
    ];
  }
  final only = ar.isNotEmpty && en.isEmpty
      ? StudioLang.ar
      : (en.isNotEmpty && ar.isEmpty ? StudioLang.en : null);
  return [LangPane(only, versionMedia(v))];
}

/// The creative column: AR and EN side by side (or one pane), carousel arrows
/// and dots, a play button that plays both videos, and the version pager.
/// State (mode, slide, playing) belongs to the workspace so its keys can drive
/// it.
class ReviewCreative extends StatelessWidget {
  const ReviewCreative({
    super.key,
    required this.panes,
    required this.mode,
    required this.onMode,
    required this.slide,
    required this.onSlide,
    required this.playing,
    required this.onPlaying,
    this.compact = false,
  });

  final List<LangPane> panes;
  final LangMode mode;
  final ValueChanged<LangMode> onMode;
  final int slide;
  final ValueChanged<int> onSlide;
  final bool playing;
  final ValueChanged<bool> onPlaying;

  /// Phone: the panes switch with the toggle instead of sitting side by side.
  final bool compact;

  bool get both => panes.length > 1;

  List<LangPane> get _shown {
    if (!both) return panes;
    switch (mode) {
      case LangMode.ar:
        return [panes.firstWhere((p) => p.lang == StudioLang.ar)];
      case LangMode.en:
        return [panes.firstWhere((p) => p.lang == StudioLang.en)];
      case LangMode.both:
        return compact ? [panes.first] : panes;
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = ReviewWsStrings.of(context);
    final shown = _shown;
    final empty = panes.every((p) => p.media.isEmpty);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.only(bottom: StudioSpacing.sm),
          child: Row(
            children: [
              if (both)
                SegmentedButton<LangMode>(
                  key: const ValueKey('lang-toggle'),
                  showSelectedIcon: false,
                  style: const ButtonStyle(
                    visualDensity: VisualDensity.compact,
                  ),
                  segments: [
                    ButtonSegment(
                      value: LangMode.ar,
                      label: Text(t.langAr, key: const ValueKey('lang-ar')),
                    ),
                    ButtonSegment(
                      value: LangMode.en,
                      label: Text(t.langEn, key: const ValueKey('lang-en')),
                    ),
                    if (!compact)
                      ButtonSegment(
                        value: LangMode.both,
                        label: Text(
                          t.langBoth,
                          key: const ValueKey('lang-both'),
                        ),
                      ),
                  ],
                  selected: {
                    if (compact && mode == LangMode.both) LangMode.ar else mode,
                  },
                  onSelectionChanged: (s) => onMode(s.first),
                )
              else if (panes.first.lang != null)
                Text(
                  panes.first.lang == StudioLang.ar ? t.arOnly : t.enOnly,
                  key: const ValueKey('lang-only'),
                  style: Theme.of(context).textTheme.bodySmall,
                ),
            ],
          ),
        ),
        Expanded(
          child: empty
              ? Center(
                  child: Container(
                    key: const ValueKey('no-media'),
                    padding: const EdgeInsets.all(StudioSpacing.lg),
                    decoration: BoxDecoration(
                      color: StudioColors.blushPale,
                      borderRadius: BorderRadius.circular(StudioRadii.md),
                    ),
                    child: Text(t.noMedia, textAlign: TextAlign.center),
                  ),
                )
              : Row(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    for (var i = 0; i < shown.length; i++) ...[
                      if (i > 0) const SizedBox(width: StudioSpacing.md),
                      Expanded(
                        child: _Pane(
                          key: ValueKey('pane-${shown[i].lang?.name ?? 'one'}'),
                          pane: shown[i],
                          slide: slide,
                          onSlide: onSlide,
                          playing: playing,
                          onPlaying: onPlaying,
                          // One sound at a time: the first pane speaks.
                          muted: i > 0,
                          tag: shown.length > 1 && shown[i].lang != null
                              ? (shown[i].lang == StudioLang.ar
                                    ? t.langAr
                                    : t.langEn)
                              : null,
                        ),
                      ),
                    ],
                  ],
                ),
        ),
      ],
    );
  }
}

class _Pane extends StatefulWidget {
  const _Pane({
    super.key,
    required this.pane,
    required this.slide,
    required this.onSlide,
    required this.playing,
    required this.onPlaying,
    required this.muted,
    this.tag,
  });

  final LangPane pane;
  final int slide;
  final ValueChanged<int> onSlide;
  final bool playing;
  final ValueChanged<bool> onPlaying;
  final bool muted;
  final String? tag;

  @override
  State<_Pane> createState() => _PaneState();
}

class _PaneState extends State<_Pane> {
  late final PageController _pc = PageController(initialPage: _index);

  int get _count => widget.pane.media.length;
  int get _index => _count == 0 ? 0 : widget.slide.clamp(0, _count - 1);

  @override
  void didUpdateWidget(_Pane old) {
    super.didUpdateWidget(old);
    if (_pc.hasClients && (_pc.page ?? 0).round() != _index) {
      _pc.animateToPage(
        _index,
        duration: const Duration(milliseconds: 200),
        curve: Curves.easeOut,
      );
    }
  }

  @override
  void dispose() {
    _pc.dispose();
    super.dispose();
  }

  double _ratio(StudioMedia m) =>
      (m.width != null && m.height != null && m.height! > 0)
      ? m.width! / m.height!
      : 4 / 5;

  @override
  Widget build(BuildContext context) {
    final media = widget.pane.media;
    if (media.isEmpty) return const SizedBox.shrink();
    final index = _index;
    final ratio = _ratio(media[index]);
    final multi = media.length > 1;
    return LayoutBuilder(
      builder: (context, c) {
        const dotsH = 30.0;
        final maxH = (c.maxHeight - (multi ? dotsH : 0)).clamp(120.0, 4000.0);
        var w = c.maxWidth;
        var h = w / ratio;
        if (h > maxH) {
          h = maxH;
          w = h * ratio;
        }
        return Column(
          mainAxisAlignment: MainAxisAlignment.start,
          children: [
            SizedBox(
              width: w,
              height: h,
              child: ClipRRect(
                borderRadius: BorderRadius.circular(StudioRadii.md),
                child: ColoredBox(
                  color: Colors.black,
                  child: StudioPagerNav(
                    count: media.length,
                    index: index,
                    handleKeys: false,
                    onGo: widget.onSlide,
                    child: PageView.builder(
                      key: const ValueKey('media-pages'),
                      controller: _pc,
                      itemCount: media.length,
                      onPageChanged: (i) {
                        if (i != index) widget.onSlide(i);
                      },
                      itemBuilder: (_, i) => Stack(
                        fit: StackFit.expand,
                        children: [
                          media[i].kind == MediaKind.video
                              ? StudioVideoPlayer(
                                  key: ValueKey('rv-${media[i].id}'),
                                  media: media[i],
                                  active: i == index,
                                  muted: widget.muted,
                                  playing: i == index ? widget.playing : false,
                                  onPlayingChanged: widget.onPlaying,
                                )
                              : GestureDetector(
                                  key: ValueKey('open-${media[i].id}'),
                                  behavior: HitTestBehavior.opaque,
                                  onTap: () => openStudioMediaViewer(
                                    context,
                                    items: media,
                                    initialIndex: i,
                                  ),
                                  child: StudioThumb(
                                    media: media[i],
                                    fit: BoxFit.contain,
                                    radius: BorderRadius.zero,
                                  ),
                                ),
                          if (widget.tag != null)
                            PositionedDirectional(
                              start: StudioSpacing.sm,
                              top: StudioSpacing.sm,
                              child: _Tag(widget.tag!),
                            ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
            if (multi)
              SizedBox(
                height: dotsH,
                child: StudioPagerDots(
                  count: media.length,
                  index: index,
                  onSelected: widget.onSlide,
                ),
              ),
          ],
        );
      },
    );
  }
}

class _Tag extends StatelessWidget {
  const _Tag(this.text);
  final String text;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
    decoration: BoxDecoration(
      color: const Color(0xB3000000),
      borderRadius: BorderRadius.circular(4),
    ),
    child: Text(
      text,
      style: const TextStyle(color: Colors.white, fontSize: 11),
    ),
  );
}

/// The version pager under the creative: `v1  v2  [v3]`. [versions] are the
/// piece's versions; [currentId] is the one shown.
class ReviewVersionPager extends StatelessWidget {
  const ReviewVersionPager({
    super.key,
    required this.versions,
    required this.currentId,
    required this.onPick,
  });

  final List<PieceVersion> versions;
  final String currentId;
  final ValueChanged<String> onPick;

  @override
  Widget build(BuildContext context) {
    if (versions.length < 2) return const SizedBox.shrink();
    final t = ReviewWsStrings.of(context);
    final sorted = [...versions]..sort((a, b) => a.versionNo - b.versionNo);
    return Padding(
      padding: const EdgeInsets.only(top: StudioSpacing.xs),
      child: Wrap(
        alignment: WrapAlignment.center,
        spacing: StudioSpacing.sm,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          Text(t.versions, style: Theme.of(context).textTheme.bodySmall),
          for (final v in sorted)
            ChoiceChip(
              key: ValueKey('version-${v.versionNo}'),
              label: Text(t.versionShort(v.versionNo)),
              selected: v.id == currentId,
              visualDensity: VisualDensity.compact,
              onSelected: (_) => onPick(v.id),
            ),
        ],
      ),
    );
  }
}
