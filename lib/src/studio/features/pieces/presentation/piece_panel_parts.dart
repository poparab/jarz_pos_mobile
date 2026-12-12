import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../../core/theme/studio_theme.dart';
import '../../../core/theme/studio_tokens.dart';
import '../../../data/models/studio_enums.dart';
import '../../../data/models/studio_models.dart';
import '../../../shared/media/studio_media_widgets.dart';
import '../../../shared/studio_chips.dart';
import '../../review/presentation/review_helpers.dart' show versionMedia;
import '../pieces_strings.dart';

/// Where a piece panel's links go, and what it tells the tab around it.
///
/// The panel is the same widget in Make, Library and Plan; the tab hands it a
/// host so every address stays inside that tab (spec 3.6).
class PanelHost {
  const PanelHost({
    required this.closePath,
    required this.addVersionPath,
    String Function(String versionId)? versionPath,
    String Function(String versionId)? reviewPath,
    this.onChanged,
  }) : _versionPath = versionPath,
       _reviewPath = reviewPath;

  /// Where Close (wide) and Back (narrow, nothing to pop) go: the tab's list.
  final String closePath;

  /// The add-version page of a piece id.
  final String Function(String pieceId) addVersionPath;

  final String Function(String versionId)? _versionPath;
  final String Function(String versionId)? _reviewPath;

  /// Called after a write succeeded (a move, a park, a reject): the tab reads
  /// its lists again.
  final VoidCallback? onChanged;

  /// The page of one version.
  String versionPath(String id) => (_versionPath ?? _defaultReview)(id);

  /// Review, where the founder decides. The only place that approves.
  String reviewPath(String id) => (_reviewPath ?? _defaultReview)(id);

  static String _defaultReview(String id) => '/review/v/$id';
}

/// Texts of the piece panel (English and Arabic side by side).
class PanelStrings {
  const PanelStrings._(this.ar);
  final bool ar;

  static const en = PanelStrings._(false);
  static const arabic = PanelStrings._(true);

  static PanelStrings of(BuildContext context) =>
      Localizations.localeOf(context).languageCode == 'ar' ? arabic : en;

  String tr(String en, String ar) => this.ar ? ar : en;

  String get waitingFor => tr('Waiting for: founder', 'مستني الموافقة');
  String get openInReview => tr('Open in Review', 'افتح في المراجعة');
  String get close => tr('Close', 'اقفل');
  String get back => tr('Back', 'ارجع');
  String get edit => tr('Edit', 'تعديل');
  String get versions => tr('Versions', 'النسخ');
  String get previous => tr('Previous version', 'النسخة اللي قبلها');
  String get next => tr('Next version', 'النسخة اللي بعدها');
  String get openVersion => tr('Open this version', 'افتح النسخة دي');
  String get noFiles =>
      tr('No files on this version.', 'مفيش ملفات في النسخة دي.');
  String position(int i, int n) => tr('Version $i of $n', 'النسخة $i من $n');
  String get use => tr('Use', 'الاستخدام');
}

/// "Waiting for: founder" and the one button that goes to Review. Shown for a
/// piece In review. There is no Approve here: it lives in Review only.
class WaitingForBanner extends StatelessWidget {
  const WaitingForBanner({super.key, required this.piece, required this.host});

  final StudioPiece piece;
  final PanelHost host;

  @override
  Widget build(BuildContext context) {
    final t = PanelStrings.of(context);
    final version = piece.currentVersion?.id ?? _shown(piece)?.id;
    return Container(
      key: const ValueKey('panel-waiting'),
      margin: const EdgeInsets.only(top: StudioSpacing.md),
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
              key: const ValueKey('panel-waiting-text'),
              style: Theme.of(context).textTheme.titleSmall,
            ),
          ),
          if (version != null)
            FilledButton(
              key: const ValueKey('open-in-review'),
              onPressed: () => context.go(host.reviewPath(version)),
              child: Text(t.openInReview),
            ),
        ],
      ),
    );
  }
}

PieceVersion? _shown(StudioPiece piece) {
  if (piece.versions.isEmpty) return null;
  for (final v in piece.versions) {
    if (v.isCurrent) return v;
  }
  return piece.versions.reduce((a, b) => a.versionNo >= b.versionNo ? a : b);
}

/// The versions of a piece, one at a time: chips and arrows move between them
/// in place (nothing is pushed), the files of the shown version sit below.
class VersionPager extends StatefulWidget {
  const VersionPager({super.key, required this.piece, required this.host});

  final StudioPiece piece;
  final PanelHost host;

  @override
  State<VersionPager> createState() => _VersionPagerState();
}

class _VersionPagerState extends State<VersionPager> {
  /// The version number the person chose; null follows the current version.
  int? _chosen;

  List<PieceVersion> get _versions =>
      [...widget.piece.versions]
        ..sort((a, b) => a.versionNo.compareTo(b.versionNo));

  int get _index {
    final vs = _versions;
    if (vs.isEmpty) return 0;
    if (_chosen != null) {
      final i = vs.indexWhere((v) => v.versionNo == _chosen);
      if (i >= 0) return i;
    }
    final shown = _shown(widget.piece);
    final i = vs.indexWhere((v) => v.id == shown?.id);
    return i < 0 ? vs.length - 1 : i;
  }

  void _go(int i) {
    final vs = _versions;
    if (i < 0 || i >= vs.length) return;
    setState(() => _chosen = vs[i].versionNo);
  }

  @override
  Widget build(BuildContext context) {
    final t = PanelStrings.of(context);
    final s = PiecesStrings.of(context);
    final vs = _versions;
    final textTheme = Theme.of(context).textTheme;
    final canAdd = widget.piece.actions.contains('add_version');

    return Column(
      key: const ValueKey('version-pager'),
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.only(
            top: StudioSpacing.lg,
            bottom: StudioSpacing.sm,
          ),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  t.versions.toUpperCase(),
                  style: StudioTextStyles.sectionLabel,
                ),
              ),
              if (canAdd)
                TextButton.icon(
                  key: const ValueKey('add-version'),
                  onPressed: () =>
                      context.push(widget.host.addVersionPath(widget.piece.id)),
                  icon: const Icon(Icons.add, size: 18),
                  label: Text(
                    widget.piece.format == PieceFormat.story
                        ? s.tr('Add frames', 'ضيف فريمات')
                        : s.tr('Add version', 'ضيف نسخة'),
                  ),
                ),
            ],
          ),
        ),
        if (vs.isEmpty)
          Text(s.noVersions, style: textTheme.bodySmall)
        else
          ..._body(context, t, s, vs, textTheme),
      ],
    );
  }

  List<Widget> _body(
    BuildContext context,
    PanelStrings t,
    PiecesStrings s,
    List<PieceVersion> vs,
    TextTheme textTheme,
  ) {
    final i = _index.clamp(0, vs.length - 1);
    final v = vs[i];
    final media = versionMedia(v);
    return [
      SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: Row(
          children: [
            for (final (n, x) in vs.indexed)
              Padding(
                padding: const EdgeInsetsDirectional.only(
                  end: StudioSpacing.sm,
                ),
                child: StudioChoiceChip(
                  key: ValueKey('version-chip-${x.versionNo}'),
                  label: Text('v${x.versionNo}'),
                  selected: n == i,
                  onSelected: (_) => _go(n),
                ),
              ),
          ],
        ),
      ),
      const SizedBox(height: StudioSpacing.sm),
      Row(
        children: [
          IconButton(
            key: const ValueKey('version-prev'),
            tooltip: t.previous,
            onPressed: i > 0 ? () => _go(i - 1) : null,
            icon: const Icon(Icons.chevron_left),
          ),
          Expanded(
            child: Text(
              [
                t.position(i + 1, vs.length),
                if (v.isCurrent) s.currentVersion,
              ].join(' · '),
              key: const ValueKey('version-pager-label'),
              textAlign: TextAlign.center,
              style: textTheme.titleSmall,
            ),
          ),
          IconButton(
            key: const ValueKey('version-next'),
            tooltip: t.next,
            onPressed: i < vs.length - 1 ? () => _go(i + 1) : null,
            icon: const Icon(Icons.chevron_right),
          ),
        ],
      ),
      Text(
        s.versionStatus(v),
        key: const ValueKey('version-status'),
        textAlign: TextAlign.center,
        style: textTheme.bodySmall,
      ),
      const SizedBox(height: StudioSpacing.sm),
      if (media.isEmpty)
        Text(t.noFiles, style: textTheme.bodySmall)
      else
        SizedBox(
          height: 150,
          child: ListView.separated(
            key: ValueKey('version-media-${v.versionNo}'),
            scrollDirection: Axis.horizontal,
            itemCount: media.length,
            separatorBuilder: (_, _) => const SizedBox(width: StudioSpacing.sm),
            itemBuilder: (context, n) {
              final radius = BorderRadius.circular(StudioRadii.sm);
              return InkWell(
                key: ValueKey('version-file-$n'),
                borderRadius: radius,
                onTap: () => openStudioMediaViewer(
                  context,
                  items: media,
                  initialIndex: n,
                ),
                child: StudioThumb(
                  media: media[n],
                  width: 120,
                  height: 150,
                  radius: radius,
                ),
              );
            },
          ),
        ),
      Align(
        alignment: AlignmentDirectional.centerStart,
        child: TextButton(
          key: const ValueKey('open-version'),
          onPressed: () => context.push(widget.host.versionPath(v.id)),
          child: Text(t.openVersion),
        ),
      ),
    ];
  }
}

/// How a piece is used (Feed and ads, Ads only ...): a small read-only chip,
/// never editable by hand.
class UseChip extends StatelessWidget {
  const UseChip({super.key, required this.use});

  final PieceUse use;

  @override
  Widget build(BuildContext context) {
    final label = PiecesStrings.of(context).use(use);
    if (label.isEmpty) return const SizedBox.shrink();
    return Container(
      key: const ValueKey('use-chip'),
      padding: const EdgeInsets.symmetric(
        horizontal: StudioSpacing.sm,
        vertical: 2,
      ),
      decoration: BoxDecoration(
        border: Border.all(color: StudioColors.border),
        borderRadius: BorderRadius.circular(StudioRadii.pill),
      ),
      child: Text(label, style: StudioTextStyles.caption),
    );
  }
}

/// The panel's top line: the title, the pencil (edit) and Close on a wide
/// window, a back arrow on a phone.
class PanelBar extends StatelessWidget {
  const PanelBar({
    super.key,
    required this.title,
    required this.closePath,
    this.onEdit,
  });

  final String title;
  final String closePath;
  final VoidCallback? onEdit;

  @override
  Widget build(BuildContext context) {
    final t = PanelStrings.of(context);
    final wide = MediaQuery.sizeOf(context).width >= 1024;
    void close() {
      final router = GoRouter.of(context);
      if (!wide && router.canPop()) {
        router.pop();
      } else {
        router.go(closePath);
      }
    }

    return Material(
      color: Theme.of(context).scaffoldBackgroundColor,
      child: Container(
        key: const ValueKey('panel-bar'),
        height: 52,
        padding: const EdgeInsets.symmetric(horizontal: StudioSpacing.sm),
        decoration: const BoxDecoration(
          border: Border(bottom: BorderSide(color: StudioColors.border)),
        ),
        child: Row(
          children: [
            if (!wide)
              IconButton(
                key: const ValueKey('panel-back'),
                tooltip: t.back,
                onPressed: close,
                icon: const BackButtonIcon(),
              ),
            Expanded(
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: StudioSpacing.sm,
                ),
                child: Text(
                  title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: Theme.of(context).textTheme.titleSmall,
                ),
              ),
            ),
            if (onEdit != null)
              IconButton(
                key: const ValueKey('panel-edit'),
                tooltip: t.edit,
                onPressed: onEdit,
                icon: const Icon(Icons.edit_outlined),
              ),
            if (wide)
              IconButton(
                key: const ValueKey('panel-close'),
                tooltip: t.close,
                onPressed: close,
                icon: const Icon(Icons.close),
              ),
          ],
        ),
      ),
    );
  }
}
