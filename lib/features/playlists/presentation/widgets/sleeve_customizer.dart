import 'package:flutter/material.dart';

import '../../../../core/design/sonus_theme.dart';
import '../../../intelligence/application/library_intelligence_service.dart';
import '../../../library/application/models/library_track.dart';
import '../../domain/presentation/playlist_sleeve_style.dart';
import 'playlist_sleeve.dart';

/// A cover the sleeve can be built around.
typedef SleeveCover = ({String albumId, String path});

/// The distinct album covers of [tracks], in order.
List<SleeveCover> sleeveCoversOf(Iterable<LibraryTrack> tracks) {
  final seen = <String>{};
  return [
    for (final t in tracks)
      if (t.artworkPath case final path?
          when path.trim().isNotEmpty && seen.add(t.albumId))
        (albumId: t.albumId, path: path.trim()),
  ];
}

/// The covers a sleeve shows: the chosen album's first, then [paths].
List<String> sleevePaths(
  List<String> paths,
  PlaylistSleeveStyle style,
  LibraryIntelligenceSnapshot? snapshot,
) {
  final album = style.artworkAlbumId;
  if (album == null || snapshot == null) return paths;
  final chosen = snapshot.tracks
      .where((t) => t.albumId == album && t.artworkPath != null)
      .firstOrNull
      ?.artworkPath;
  if (chosen == null) return paths;
  return [chosen, ...paths.where((p) => p != chosen)];
}

/// Opens the sleeve designer for a playlist; returns the style chosen, or
/// null when it was closed without saving.
Future<PlaylistSleeveStyle?> showSleeveCustomizer(
  BuildContext context, {
  required String playlistName,
  required PlaylistSleeveStyle initial,
  required List<SleeveCover> covers,
  String? typeLabel,
}) {
  return showModalBottomSheet<PlaylistSleeveStyle>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (_) => _SleeveCustomizer(
      playlistName: playlistName,
      initial: initial,
      covers: covers,
      typeLabel: typeLabel,
    ),
  );
}

class _SleeveCustomizer extends StatefulWidget {
  const _SleeveCustomizer({
    required this.playlistName,
    required this.initial,
    required this.covers,
    required this.typeLabel,
  });

  final String playlistName;
  final PlaylistSleeveStyle initial;
  final List<SleeveCover> covers;
  final String? typeLabel;

  @override
  State<_SleeveCustomizer> createState() => _SleeveCustomizerState();
}

class _SleeveCustomizerState extends State<_SleeveCustomizer> {
  late PlaylistSleeveStyle _style = widget.initial;

  List<String> get _paths {
    final chosen = widget.covers
        .where((c) => c.albumId == _style.artworkAlbumId)
        .map((c) => c.path);
    return [
      ...chosen,
      for (final c in widget.covers)
        if (c.albumId != _style.artworkAlbumId) c.path,
    ].take(4).toList();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = SonusTheme.of(context).colors;
    return DraggableScrollableSheet(
      expand: false,
      initialChildSize: 0.85,
      maxChildSize: 0.95,
      builder: (context, scroll) => Column(
        children: [
          Expanded(
            child: ListView(
              key: const ValueKey<String>('sleeve-customizer'),
              controller: scroll,
              padding: const EdgeInsets.fromLTRB(20, 0, 20, 16),
              children: [
                Semantics(
                  header: true,
                  child: Text(
                    'Design the sleeve',
                    style: theme.textTheme.titleLarge?.copyWith(
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ),
                Text(
                  widget.playlistName,
                  style: theme.textTheme.bodyMedium?.copyWith(
                    color: colors.textSecondary,
                  ),
                ),
                const SizedBox(height: 16),
                Center(
                  child: PlaylistSleeve(
                    key: const ValueKey<String>('sleeve-customizer-preview'),
                    artworkPaths: _paths,
                    size: 150,
                    style: _style,
                    typeLabel: widget.typeLabel,
                  ),
                ),
                const SizedBox(height: 16),
                _choices<SleeveFinish>(
                  'Finish',
                  SleeveFinish.values,
                  _style.finish,
                  (v) => v.label,
                  (v) => _style.copyWith(finish: v),
                ),
                _choices<SleeveCollage>(
                  'Collage',
                  SleeveCollage.values,
                  _style.collage,
                  (v) => v.label,
                  (v) => _style.copyWith(collage: v),
                ),
                _choices<SleeveDisc>(
                  'Disc',
                  SleeveDisc.values,
                  _style.disc,
                  (v) => v.label,
                  (v) => _style.copyWith(disc: v),
                ),
                _choices<SleeveLabel>(
                  'Center label',
                  SleeveLabel.values,
                  _style.label,
                  (v) => v.label,
                  (v) => _style.copyWith(label: v),
                ),
                _choices<SleeveTypography>(
                  'Typography',
                  SleeveTypography.values,
                  _style.typography,
                  (v) => v.label,
                  (v) => _style.copyWith(typography: v),
                ),
                const SizedBox(height: 8),
                Text('Disc reveal', style: theme.textTheme.titleSmall),
                Slider(
                  key: const ValueKey<String>('sleeve-reveal'),
                  value: _style.reveal,
                  min: PlaylistSleeveStyle.minReveal,
                  max: PlaylistSleeveStyle.maxReveal,
                  divisions: 9,
                  label: '${(_style.reveal * 100).round()}%',
                  semanticFormatterCallback: (v) =>
                      'Disc shows ${(v * 100).round()} percent',
                  onChanged: (v) =>
                      setState(() => _style = _style.copyWith(reveal: v)),
                ),
                // Only a sleeve that has a type label can show or hide it.
                if (widget.typeLabel != null)
                  SwitchListTile(
                    key: const ValueKey<String>('sleeve-type-label'),
                    contentPadding: EdgeInsets.zero,
                    title: const Text('Show the playlist type on the sleeve'),
                    value: _style.showTypeLabel,
                    onChanged: (v) => setState(
                      () => _style = _style.copyWith(showTypeLabel: v),
                    ),
                  ),
                if (widget.covers.length > 1) ...[
                  const SizedBox(height: 8),
                  Text('Lead cover', style: theme.textTheme.titleSmall),
                  const SizedBox(height: 8),
                  SizedBox(
                    height: 64,
                    child: ListView(
                      scrollDirection: Axis.horizontal,
                      children: [
                        _CoverChoice(
                          label: 'Automatic',
                          selected: _style.artworkAlbumId == null,
                          onTap: () => setState(
                            () => _style = _style.copyWith(
                              clearArtworkAlbum: true,
                            ),
                          ),
                        ),
                        for (final (i, c) in widget.covers.take(24).indexed)
                          _CoverChoice(
                            label: 'Cover ${i + 1}',
                            path: c.path,
                            selected: _style.artworkAlbumId == c.albumId,
                            onTap: () => setState(
                              () => _style = _style.copyWith(
                                artworkAlbumId: c.albumId,
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
                ],
              ],
            ),
          ),
          SafeArea(
            top: false,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(20, 8, 20, 12),
              child: Row(
                children: [
                  TextButton(
                    key: const ValueKey<String>('sleeve-reset'),
                    onPressed: () =>
                        setState(() => _style = PlaylistSleeveStyle.standard),
                    child: const Text('Reset'),
                  ),
                  const Spacer(),
                  FilledButton(
                    key: const ValueKey<String>('sleeve-save'),
                    onPressed: () => Navigator.of(context).pop(_style),
                    child: const Text('Save'),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _choices<T>(
    String title,
    List<T> values,
    T selected,
    String Function(T) label,
    PlaylistSleeveStyle Function(T) apply,
  ) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(title, style: Theme.of(context).textTheme.titleSmall),
          const SizedBox(height: 6),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              for (final v in values)
                ChoiceChip(
                  key: ValueKey<String>('sleeve-$title-${label(v)}'),
                  label: Text(label(v)),
                  selected: v == selected,
                  onSelected: (_) => setState(() => _style = apply(v)),
                ),
            ],
          ),
        ],
      ),
    );
  }
}

class _CoverChoice extends StatelessWidget {
  const _CoverChoice({
    required this.label,
    required this.selected,
    required this.onTap,
    this.path,
  });

  final String label;
  final String? path;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colors = SonusTheme.of(context).colors;
    final path = this.path;
    return Padding(
      padding: const EdgeInsets.only(right: 8),
      child: Semantics(
        button: true,
        selected: selected,
        label: label,
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(8),
          child: Container(
            width: 60,
            height: 60,
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(8),
              border: Border.all(
                color: selected ? colors.accentPrimary : colors.border,
                width: selected ? 3 : 1,
              ),
            ),
            clipBehavior: Clip.antiAlias,
            child: path == null
                ? Center(
                    child: Icon(
                      Icons.auto_awesome_mosaic_outlined,
                      color: colors.textSecondary,
                    ),
                  )
                : ExcludeSemantics(
                    child: PlaylistSleeve(
                      artworkPaths: [path],
                      size: 60,
                      style: const PlaylistSleeveStyle(reveal: 0.12),
                    ),
                  ),
          ),
        ),
      ),
    );
  }
}
