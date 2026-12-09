import 'dart:async';
import 'dart:developer' as developer;
import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../../../core/design/sonus_theme.dart';
import '../../../../core/design/widgets/sonus_info_sheet.dart';
import '../../../../core/design/widgets/sonus_notice_card.dart';
import '../../../../core/design/widgets/sonus_state_view.dart';
import '../../../../core/design/widgets/sonus_surface_card.dart';
import '../../../../core/design/sonus_text_scale.dart';
import '../../../../core/design/widgets/sonus_track_tile.dart';
import '../../../artwork/application/services/artwork_assignment_service.dart';
import '../../../artwork/application/services/artwork_file_picker.dart';

import '../../../library/application/services/album_profile_editing_service.dart';
import '../../../library/domain/entities/song.dart';
import '../../../library/presentation/widgets/album_profile_edit_dialog.dart';
import '../../../library/presentation/models/track_profile_edit_draft.dart';
import '../../../library/presentation/widgets/track_profile_edit_dialog.dart';
import '../../application/models/import_release_review.dart';
import '../../application/services/import_review_service.dart';
import '../../application/services/possible_recording_review_service.dart';
import '../../domain/models/pending_possible_recording.dart';
import '../controllers/import_review_controller.dart';
import '../widgets/import_help.dart';
import '../widgets/import_release_review_sheet.dart';
import '../widgets/import_review_pager_layout.dart';
import '../widgets/import_review_reason_label.dart';

class ImportReviewPage extends StatefulWidget {
  const ImportReviewPage({
    super.key,
    required this.service,
    required this.userId,
    this.artworkAssignmentService,
    this.artworkFilePicker,
    this.albumProfileEditingService,
  });

  final ImportReviewService service;
  final String? userId;
  final ArtworkAssignmentService? artworkAssignmentService;
  final ArtworkFilePicker? artworkFilePicker;
  final AlbumProfileEditingService? albumProfileEditingService;

  @override
  State<ImportReviewPage> createState() => _ImportReviewPageState();
}

class _ImportReviewPageState extends State<ImportReviewPage> {
  late final ImportReviewController _controller;

  @override
  void initState() {
    super.initState();

    _controller = ImportReviewController(
      service: widget.service,
      userId: widget.userId,
      artworkAssignmentService: widget.artworkAssignmentService,
      artworkFilePicker: widget.artworkFilePicker,
      albumProfileEditingService: widget.albumProfileEditingService,
    );

    unawaited(_controller.load());
  }

  @override
  Widget build(BuildContext context) {
    final colors = SonusTheme.of(context).colors;

    return Scaffold(
      key: const ValueKey<String>('import-review-page'),
      backgroundColor: colors.background,
      appBar: AppBar(
        title: const Text('Review metadata'),
        backgroundColor: colors.background,
      ),
      body: AnimatedBuilder(
        animation: _controller,
        builder: (context, _) {
          if (_controller.isLoading && _controller.items.isEmpty) {
            return Center(
              child: CircularProgressIndicator(
                key: const ValueKey<String>('import-review-loading'),
                color: colors.accentPrimary,
              ),
            );
          }

          if (_controller.isComplete) {
            return const _ReviewCompleteState();
          }

          final item = _controller.currentItem;

          final possibleRecordings = _controller.possibleRecordings;

          if (item == null && possibleRecordings.isEmpty) {
            return _ReviewErrorState(
              onRetry: () {
                unawaited(_controller.load());
              },
            );
          }

          return ListView(
            padding: const EdgeInsets.fromLTRB(16, 20, 16, 32),
            children: [
              if (item != null) ...[
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        '${_controller.remainingCount} '
                        '${_controller.remainingCount == 1 ? 'song' : 'songs'} '
                        'need review',
                        key: const ValueKey<String>('import-review-count'),
                        style: Theme.of(context).textTheme.headlineSmall
                            ?.copyWith(fontWeight: FontWeight.w800),
                      ),
                    ),
                    // How reviewing works, off the page (EXPR-1.5-ACCEPTANCE
                    // items 14 and 39).
                    const SonusInfoButton(
                      key: ValueKey<String>('import-review-info'),
                      topic: 'metadata review',
                      sections: ImportHelp.metadataReview,
                      sheetKey: ValueKey<String>('import-review-info-sheet'),
                    ),
                  ],
                ),
                const SizedBox(height: 16),
                _ReviewNavigation(
                  current: _controller.currentPosition,
                  total: _controller.remainingCount,
                  previous: OutlinedButton.icon(
                    key: const ValueKey<String>(
                      'import-review-previous-button',
                    ),
                    onPressed: _controller.isBusy || !_controller.canGoPrevious
                        ? null
                        : _controller.goPrevious,
                    style: _ReviewNavigation.buttonStyle(context),
                    icon: const Icon(Icons.chevron_left_rounded),
                    label: const Text('Previous'),
                  ),
                  next: OutlinedButton.icon(
                    key: const ValueKey<String>('import-review-next-button'),
                    onPressed: _controller.isBusy || !_controller.canGoNext
                        ? null
                        : _controller.goNext,
                    style: _ReviewNavigation.buttonStyle(context),
                    icon: const Icon(Icons.chevron_right_rounded),
                    label: const Text('Next'),
                  ),
                ),
                const SizedBox(height: 16),
                SonusSurfaceCard(
                  key: ValueKey<String>(
                    'import-review-item-${item.track.songId}',
                  ),
                  padding: EdgeInsets.zero,
                  child: Padding(
                    padding: const EdgeInsets.all(20),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          item.track.displayTitle,
                          style: Theme.of(context).textTheme.titleLarge
                              ?.copyWith(fontWeight: FontWeight.w800),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          item.track.creditLine,
                          style: Theme.of(context).textTheme.bodyLarge,
                        ),
                        const SizedBox(height: 2),
                        Text(
                          item.track.albumTitle,
                          style: Theme.of(context).textTheme.bodyMedium
                              ?.copyWith(
                                color: Theme.of(
                                  context,
                                ).colorScheme.onSurfaceVariant,
                              ),
                        ),
                        const SizedBox(height: 18),
                        Text(
                          'Why this needs review',
                          style: Theme.of(context).textTheme.titleSmall
                              ?.copyWith(fontWeight: FontWeight.w700),
                        ),
                        const SizedBox(height: 10),
                        _ReasonChips(
                          labels: [
                            for (final reason in item.review.reasons)
                              importReviewReasonLabelFor(reason, item),
                          ],
                        ),
                        const SizedBox(height: 20),
                        SizedBox(
                          width: double.infinity,
                          child: FilledButton.icon(
                            key: const ValueKey<String>(
                              'import-review-edit-button',
                            ),
                            onPressed: _controller.isBusy
                                ? null
                                : () {
                                    unawaited(_editCurrent());
                                  },
                            icon: _controller.isSaving
                                ? const SizedBox.square(
                                    dimension: 18,
                                    child: CircularProgressIndicator(
                                      strokeWidth: 2,
                                    ),
                                  )
                                : const Icon(Icons.edit_outlined),
                            label: Text(
                              _controller.isSaving
                                  ? 'Saving...'
                                  : 'Review song details',
                            ),
                          ),
                        ),
                        if (_controller.canEditAlbum) ...[
                          const SizedBox(height: 10),
                          SizedBox(
                            width: double.infinity,
                            child: OutlinedButton.icon(
                              key: const ValueKey<String>(
                                'import-review-edit-album-button',
                              ),
                              onPressed: _controller.isBusy
                                  ? null
                                  : () {
                                      unawaited(_editCurrentAlbum());
                                    },
                              icon: _controller.isUpdatingAlbum
                                  ? const SizedBox.square(
                                      dimension: 18,
                                      child: CircularProgressIndicator(
                                        strokeWidth: 2,
                                      ),
                                    )
                                  : const Icon(Icons.album_outlined),
                              label: Text(
                                _controller.isUpdatingAlbum
                                    ? 'Saving album...'
                                    : 'Review album details',
                              ),
                            ),
                          ),
                        ],
                        if (_controller.canEditAlbumArtwork) ...[
                          const SizedBox(height: 10),
                          SizedBox(
                            width: double.infinity,
                            child: OutlinedButton.icon(
                              key: const ValueKey<String>(
                                'import-review-change-album-artwork-button',
                              ),
                              onPressed: _controller.isBusy
                                  ? null
                                  : () {
                                      unawaited(_changeCurrentAlbumArtwork());
                                    },
                              icon: _controller.isUpdatingAlbumArtwork
                                  ? const SizedBox.square(
                                      dimension: 18,
                                      child: CircularProgressIndicator(
                                        strokeWidth: 2,
                                      ),
                                    )
                                  : const Icon(Icons.image_rounded),
                              label: Text(
                                _controller.isUpdatingAlbumArtwork
                                    ? 'Updating album artwork...'
                                    : 'Change album artwork',
                              ),
                            ),
                          ),
                          const SizedBox(height: 8),
                          SizedBox(
                            width: double.infinity,
                            child: TextButton.icon(
                              key: const ValueKey<String>(
                                'import-review-clear-album-artwork-button',
                              ),
                              onPressed: _controller.isBusy
                                  ? null
                                  : () {
                                      unawaited(_clearCurrentAlbumArtwork());
                                    },
                              icon: const Icon(Icons.hide_image_rounded),
                              label: const Text('Clear album artwork'),
                            ),
                          ),
                        ],
                        if (_controller.canEditArtwork) ...[
                          const SizedBox(height: 10),
                          SizedBox(
                            width: double.infinity,
                            child: OutlinedButton.icon(
                              key: const ValueKey<String>(
                                'import-review-change-artwork-button',
                              ),
                              onPressed: _controller.isBusy
                                  ? null
                                  : () {
                                      unawaited(_changeCurrentArtwork());
                                    },
                              icon: const Icon(Icons.image_rounded),
                              label: const Text('Change artwork'),
                            ),
                          ),
                          const SizedBox(height: 8),
                          SizedBox(
                            width: double.infinity,
                            child: TextButton.icon(
                              key: const ValueKey<String>(
                                'import-review-clear-artwork-button',
                              ),
                              onPressed: _controller.isBusy
                                  ? null
                                  : () {
                                      unawaited(_clearCurrentArtwork());
                                    },
                              icon: const Icon(Icons.hide_image_rounded),
                              label: const Text('Clear artwork'),
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                ),
                // The release this song is on (EXPR-1.5-ACCEPTANCE-CLOSURE,
                // imports).
                if (_controller.currentRelease case final release?) ...[
                  const SizedBox(height: 16),
                  _ReleaseReviewCard(
                    release: release,
                    isBusy: _controller.isBusy,
                    isMarking: _controller.isMarkingRelease,
                    onMark: () {
                      unawaited(_markCurrentRelease());
                    },
                  ),
                ],
                if (_controller.hasError) ...[
                  const SizedBox(height: 16),
                  const SonusNoticeCard(
                    key: ValueKey<String>('import-review-error'),
                    tone: SonusNoticeTone.error,
                    title:
                        'Could not save this review. Your review remains '
                        'unresolved.',
                  ),
                ],
              ],
              for (final kind in PendingFileReviewKind.values)
                if (possibleRecordings.any((i) => i.entry.kind == kind)) ...[
                  if (item != null ||
                      kind != PendingFileReviewKind.values.first)
                    const SizedBox(height: 28),
                  _PossibleRecordingsSection(
                    kind: kind,
                    items: [
                      for (final i in possibleRecordings)
                        if (i.entry.kind == kind) i,
                    ],
                    isBusy: _controller.isBusy,
                    onImportSeparately: (entry) {
                      unawaited(_importRecordingSeparately(entry));
                    },
                    onSameRecording: (entry) {
                      unawaited(_keepAsSameRecording(entry));
                    },
                    onUseForSong: (entry, songId) {
                      unawaited(_useFileForSong(entry, songId));
                    },
                    onKeepChangedAudio: (entry) {
                      unawaited(_keepChangedAudio(entry));
                    },
                    onNotNow: (entry) {
                      _controller.deferRecording(entry);
                      ScaffoldMessenger.of(context).showSnackBar(
                        const SnackBar(
                          content: Text(
                            'Left for later. It stays in Import Review.',
                          ),
                        ),
                      );
                    },
                  ),
                ],
            ],
          );
        },
      ),
    );
  }

  Future<void> _importRecordingSeparately(
    PendingPossibleRecording entry,
  ) async {
    final result = await _controller.importRecordingSeparately(entry);

    if (!mounted) {
      return;
    }

    final message = switch (result?.outcome) {
      PossibleRecordingOutcome.imported =>
        "Imported as a separate song. It's in your review list so you can "
            'check its details.',
      PossibleRecordingOutcome.handledByImport =>
        'This file no longer looks like a copy of that song, so it was '
            'imported normally.',
      PossibleRecordingOutcome.stillPending =>
        'This file now matches a different song in your library. Check it '
            'again.',
      PossibleRecordingOutcome.alreadyImported =>
        'This file is already in your library, so it was removed from this '
            'list.',
      PossibleRecordingOutcome.fileUnavailable =>
        'This file could not be found, so it was removed from the review '
            'list. Nothing was imported.',
      PossibleRecordingOutcome.permissionLost =>
        "Sonus can't read this folder any more. Reconnect it in Imports.",
      PossibleRecordingOutcome.checkFailed =>
        'Could not check this file. It stays in this list. Try again.',
      PossibleRecordingOutcome.candidateMissing =>
        'The matching song is no longer in your library, so this file was '
            'removed from the list. Use Scan for changes in Imports to import '
            'it.',
      PossibleRecordingOutcome.usedForSong ||
      PossibleRecordingOutcome.audioKept ||
      PossibleRecordingOutcome.songHasFile ||
      PossibleRecordingOutcome.deletedRecording => _fileDecisionMessage(
        result!.outcome,
      ),
      PossibleRecordingOutcome.failed ||
      null => 'Could not import this file. It stays in this list.',
    };

    ScaffoldMessenger.of(
      context,
    ).showSnackBar(SnackBar(content: Text(message)));
  }

  Future<void> _useFileForSong(
    PendingPossibleRecording entry,
    String songId,
  ) async {
    final result = await _controller.useFileForSong(entry, songId);
    if (!mounted) return;
    _showFileDecision(result?.outcome);
  }

  Future<void> _keepChangedAudio(PendingPossibleRecording entry) async {
    final result = await _controller.keepChangedAudio(entry);
    if (!mounted) return;
    _showFileDecision(result?.outcome);
  }

  void _showFileDecision(PossibleRecordingOutcome? outcome) {
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(SnackBar(content: Text(_fileDecisionMessage(outcome))));
  }

  /// BUG-09: what came of a decision on a replaced file or changed audio.
  static String _fileDecisionMessage(PossibleRecordingOutcome? outcome) =>
      switch (outcome) {
        PossibleRecordingOutcome.usedForSong =>
          'The song now plays this file. Its history, playlists and charts '
              'are unchanged.',
        PossibleRecordingOutcome.audioKept => 'Kept as the same song.',
        PossibleRecordingOutcome.songHasFile =>
          'That song already plays another file, so nothing changed.',
        PossibleRecordingOutcome.deletedRecording =>
          'You permanently deleted this recording, so it was not added back.',
        PossibleRecordingOutcome.fileUnavailable =>
          'This file could not be found, so it was removed from the review '
              'list. Nothing changed.',
        PossibleRecordingOutcome.permissionLost =>
          "Sonus can't read this folder any more. Reconnect it in Imports.",
        PossibleRecordingOutcome.candidateMissing =>
          'That song is no longer in your library, so this file was removed '
              'from the list.',
        PossibleRecordingOutcome.alreadyImported =>
          'This file is no longer the one in your library, so it was removed '
              'from the list.',
        _ => 'Could not check this file. It stays in this list. Try again.',
      };

  Future<void> _keepAsSameRecording(PendingPossibleRecording entry) async {
    final saved = await _controller.keepAsSameRecording(entry);

    if (!mounted) {
      return;
    }

    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          saved
              ? 'Marked as the same recording. Nothing was added to your '
                    'library.'
              : 'Could not save this choice. The file stays in this list.',
        ),
      ),
    );
  }

  Future<void> _changeCurrentAlbumArtwork() async {
    try {
      final changed = await _controller.changeCurrentAlbumArtwork();

      if (!mounted || !changed) {
        return;
      }

      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('Album artwork updated.')));
    } catch (_) {
      if (!mounted) {
        return;
      }

      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Could not update album artwork.')),
      );
    }
  }

  Future<void> _clearCurrentAlbumArtwork() async {
    try {
      final changed = await _controller.clearCurrentAlbumArtwork();

      if (!mounted || !changed) {
        return;
      }

      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('Album artwork cleared.')));
    } catch (_) {
      if (!mounted) {
        return;
      }

      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Could not update album artwork.')),
      );
    }
  }

  Future<void> _changeCurrentArtwork() async {
    try {
      final changed = await _controller.changeCurrentArtwork();

      if (!mounted || !changed) {
        return;
      }

      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('Song artwork updated.')));
    } catch (_) {
      if (!mounted) {
        return;
      }

      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Could not update song artwork.')),
      );
    }
  }

  Future<void> _clearCurrentArtwork() async {
    try {
      final changed = await _controller.clearCurrentArtwork();

      if (!mounted || !changed) {
        return;
      }

      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('Song artwork cleared.')));
    } catch (_) {
      if (!mounted) {
        return;
      }

      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Could not update song artwork.')),
      );
    }
  }

  Future<void> _editCurrentAlbum() async {
    final album = _controller.currentAlbum;

    if (album == null) {
      return;
    }

    final draft = await showDialog<AlbumProfileEditDraft>(
      context: context,
      builder: (_) =>
          AlbumProfileEditDialog(album: album, artists: _controller.artists),
    );

    if (draft == null || !mounted) {
      return;
    }

    final songId = _controller.currentItem?.track.songId;

    try {
      final saved = await _controller.updateCurrentAlbum(
        title: draft.title,
        artistId: draft.artistId,
        editionTitle: draft.editionTitle,
        editionType: draft.editionType,
        releaseDate: draft.releaseDate,
        releaseDatePrecision: draft.releaseDatePrecision,
        genre: draft.genre,
      );

      if (!mounted || !saved) {
        return;
      }

      // The album edit can fix the song's last reason (an Unknown Album
      // renamed), in which case reconciliation took it off the list.
      final stillListed = _controller.items.any(
        (item) => item.track.songId == songId,
      );

      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            stillListed
                ? 'Album details updated. This song still needs review.'
                : 'Album details updated.',
          ),
        ),
      );
    } catch (_) {
      if (!mounted) {
        return;
      }

      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Could not update album details.')),
      );
    }
  }

  /// "Mark release as reviewed": reads what it would do, shows it, and
  /// confirms only what the user saw.
  Future<void> _markCurrentRelease() async {
    void tell(String message) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(message)));
    }

    final ImportReleaseReviewPreview? preview;

    try {
      preview = await _controller.previewCurrentRelease();
    } catch (error, stackTrace) {
      developer.log(
        'Import Review could not read a release (${error.runtimeType})',
        name: 'sonus.import',
        level: 900,
        error: error,
        stackTrace: stackTrace,
      );
      if (mounted) tell('Could not open this release. Try again.');
      return;
    }

    if (!mounted || preview == null) {
      return;
    }

    if (!preview.canConfirm) {
      tell("This release can't be marked as reviewed yet.");
      return;
    }

    final includeTitles = await showImportReleaseReviewSheet(context, preview);

    if (!mounted || includeTitles == null) {
      return;
    }

    try {
      final result = await _controller.markReleaseReviewed(
        preview,
        includeTitles: includeTitles,
      );

      if (!mounted || result == null) {
        return;
      }

      tell(switch (result.resolved) {
        0 =>
          'Release marked as reviewed. Its songs stay in review for other '
              'reasons.',
        1 => 'Release marked as reviewed. 1 song left Import Review.',
        final count =>
          'Release marked as reviewed. $count songs left Import Review.',
      });
    } on ImportReleaseReviewChangedException {
      if (mounted) {
        tell(
          'This release changed while you were checking it. Nothing was '
          'saved. Try again.',
        );
      }
    } catch (error, stackTrace) {
      developer.log(
        'Import Review could not mark a release (${error.runtimeType})',
        name: 'sonus.import',
        level: 900,
        error: error,
        stackTrace: stackTrace,
      );
      if (mounted) {
        tell('Could not mark this release as reviewed. Nothing was changed.');
      }
    }
  }

  Future<void> _editCurrent() async {
    final item = _controller.currentItem;

    if (item == null) {
      return;
    }

    final List<TrackProfileCreditDraft> initialCredits;

    try {
      initialCredits = trackStudioInitialCredits(
        credits: await _controller.loadCurrentCredits(),
        legacyFeaturedArtists: item.track.featuredArtists,
        primaryArtistId: item.track.artistId,
        primaryArtistName: item.track.artistName,
      );
    } catch (error, stackTrace) {
      developer.log(
        'Import Review could not read song credits (${error.runtimeType})',
        name: 'sonus.import',
        level: 900,
        error: error,
        stackTrace: stackTrace,
      );

      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Could not open song details. Try again.'),
          ),
        );
      }
      return;
    }

    if (!mounted) {
      return;
    }

    final draft = await showDialog<TrackProfileEditDraft>(
      context: context,
      builder: (_) => TrackProfileEditDialog(
        track: item.track,
        initialAdditionalCredits: initialCredits,
        artists: _controller.artists,
        albums: _controller.albums,
        onCreateArtist: _controller.createOrReuseArtist,
      ),
    );

    if (draft == null || !mounted) {
      return;
    }

    final saved = await _controller.resolveCurrent(
      title: draft.title,
      trackNumber: draft.trackNumber,
      discNumber: draft.discNumber,
      additionalCredits: draft.additionalCredits.map(
        (credit) => credit.toInput(),
      ),
      isSingle: draft.isSingle,
      artistId: draft.artistId,
      albumId: draft.albumId,
      moveToEditionId: draft.moveToEditionId,
      placementEditionId: draft.placementEditionId,
    );

    if (!mounted || saved) {
      return;
    }

    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content: Text(
          'Could not save this review. The song still needs review.',
        ),
      ),
    );
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }
}

/// The current song's release and the action that confirms its artist and
/// album for every song of it in review (EXPR-1.5-ACCEPTANCE-CLOSURE,
/// imports).
class _ReleaseReviewCard extends StatelessWidget {
  const _ReleaseReviewCard({
    required this.release,
    required this.isBusy,
    required this.isMarking,
    required this.onMark,
  });

  final ImportReviewReleaseSummary release;
  final bool isBusy;
  final bool isMarking;
  final VoidCallback onMark;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    final colors = SonusTheme.of(context).colors;
    final count = release.songsInReview;

    return SonusSurfaceCard(
      key: const ValueKey<String>('import-review-release-card'),
      padding: const EdgeInsets.all(20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Semantics(
            header: true,
            child: Text(
              'This release',
              style: textTheme.titleSmall?.copyWith(
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
          const SizedBox(height: 8),
          Text(
            release.albumTitle,
            style: textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w800),
          ),
          Text(
            release.albumArtistName,
            style: textTheme.bodyMedium?.copyWith(color: colors.textSecondary),
          ),
          const SizedBox(height: 8),
          Text(
            count == 1
                ? '1 song from this release needs review'
                : '$count songs from this release need review',
            key: const ValueKey<String>('import-review-release-count'),
            style: textTheme.bodyMedium,
          ),
          const SizedBox(height: 14),
          if (release.isPlaceholder)
            Text(
              'Name this album and its artist before marking the release '
              'as reviewed.',
              key: const ValueKey<String>('import-review-release-unnamed'),
              style: textTheme.bodyMedium?.copyWith(
                color: colors.textSecondary,
              ),
            )
          else
            SizedBox(
              width: double.infinity,
              child: OutlinedButton.icon(
                key: const ValueKey<String>(
                  'import-review-mark-release-button',
                ),
                onPressed: isBusy ? null : onMark,
                icon: isMarking
                    ? const SizedBox.square(
                        dimension: 18,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Icon(Icons.done_all_rounded),
                label: Text(
                  isMarking ? 'Marking release...' : 'Mark release as reviewed',
                ),
              ),
            ),
        ],
      ),
    );
  }
}

/// Why this song needs review: one chip per reason, side by side while
/// they fit and on new lines when they do not.
///
/// A chip's label wraps onto more lines instead of being cut off (device
/// QA 2026-12-09: at large text "Metadata guessed from file or folder" was
/// clipped at the card's edge). A Material chip keeps its label on one
/// line and measures it against the chip's whole width, so each label is
/// limited to the width the chip actually gives it: the width less the
/// chip's padding and label padding (set explicitly, Material's values)
/// and its outline.
class _ReasonChips extends StatelessWidget {
  const _ReasonChips({required this.labels});

  final List<String> labels;

  /// Material's chip padding.
  static const EdgeInsets _padding = EdgeInsets.all(8);

  @override
  Widget build(BuildContext context) {
    // Material's chip label padding: 8 a side at 1x, easing to 4 at 2x.
    final fontSize = Theme.of(context).textTheme.labelLarge?.fontSize ?? 14;
    final scale = MediaQuery.textScalerOf(context).scale(fontSize) / 14;
    final labelPadding = EdgeInsets.lerp(
      const EdgeInsets.symmetric(horizontal: 8),
      const EdgeInsets.symmetric(horizontal: 4),
      (scale - 1).clamp(0.0, 1.0),
    )!;
    // The chip's outline (Material's is 1 dp) is drawn inside it.
    final outline = ChipTheme.of(context).side?.width ?? 1;

    return LayoutBuilder(
      builder: (context, constraints) {
        final labelWidth = math.max(
          0.0,
          constraints.maxWidth -
              _padding.horizontal -
              labelPadding.horizontal -
              2 * outline,
        );
        return Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final label in labels)
              Chip(
                padding: _padding,
                labelPadding: labelPadding,
                label: ConstrainedBox(
                  constraints: BoxConstraints(maxWidth: labelWidth),
                  // Lifts the chip's one-line label style: the text wraps.
                  child: Builder(
                    builder: (context) => DefaultTextStyle(
                      style: DefaultTextStyle.of(context).style,
                      child: Text(label),
                    ),
                  ),
                ),
              ),
          ],
        );
      },
    );
  }
}

/// Previous, the position and Next in one row; the position moves above
/// the buttons on narrow screens or at large text so nothing overflows.
///
/// The arrangement is measured ([ImportReviewPagerLayout]), so neither
/// label ever wraps: the position also moves above whenever the row would
/// squeeze a button below its one-line width (device QA 2026-12-09, Bold
/// text on a 384 dp screen), and the buttons go full width only when they
/// cannot sit side by side. The position reserves the width of its widest
/// text for this queue, so paging never shifts the layout.
class _ReviewNavigation extends StatelessWidget {
  const _ReviewNavigation({
    required this.current,
    required this.total,
    required this.previous,
    required this.next,
  });

  final int current;
  final int total;
  final Widget previous;
  final Widget next;

  /// Material's icon-button padding at 1x is 16 before the icon and 24
  /// after the label; the pager uses 12 and 16 so a one-line Previous fits
  /// beside the position on a 384 dp screen. Larger text keeps Material's
  /// scaled padding.
  static ButtonStyle buttonStyle(BuildContext context) {
    final fontSize = Theme.of(context).textTheme.labelLarge?.fontSize ?? 14;
    final scale = MediaQuery.textScalerOf(context).scale(fontSize) / 14;
    return OutlinedButton.styleFrom(
      padding: ButtonStyleButton.scaledPadding(
        const EdgeInsetsDirectional.fromSTEB(12, 0, 16, 0),
        const EdgeInsetsDirectional.fromSTEB(8, 0, 12, 0),
        const EdgeInsetsDirectional.fromSTEB(4, 0, 6, 0),
        scale,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final stacked =
        MediaQuery.textScalerOf(context).scale(1) > sonusLargeTextScale ||
        MediaQuery.sizeOf(context).width < 380;
    final style = Theme.of(context).textTheme.labelLarge?.copyWith(
      fontWeight: FontWeight.w700,
      fontFeatures: const [FontFeature.tabularFigures()],
    );

    // The widest this queue's position can read ("Song 354 of 354"), as
    // the Text below will draw it.
    var effective = DefaultTextStyle.of(context).style.merge(style);
    if (MediaQuery.boldTextOf(context)) {
      effective = effective.merge(const TextStyle(fontWeight: FontWeight.bold));
    }
    final widest = TextPainter(
      text: TextSpan(text: 'Song $total of $total', style: effective),
      textDirection: Directionality.of(context),
      textScaler: MediaQuery.textScalerOf(context),
      maxLines: 1,
    )..layout();
    final positionWidth = widest.width.ceilToDouble();
    widest.dispose();

    return ImportReviewPagerLayout(
      key: const ValueKey<String>('import-review-pager'),
      stacked: stacked,
      positionWidth: positionWidth,
      previous: previous,
      position: Text(
        'Song $current of $total',
        key: const ValueKey<String>('import-review-position'),
        textAlign: TextAlign.center,
        style: style,
      ),
      next: next,
    );
  }
}

/// Files kept out of the library because they may be a different recording
/// of a song already in it, each with the user's three choices.
class _PossibleRecordingsSection extends StatelessWidget {
  const _PossibleRecordingsSection({
    required this.kind,
    required this.items,
    required this.isBusy,
    required this.onImportSeparately,
    required this.onSameRecording,
    required this.onUseForSong,
    required this.onKeepChangedAudio,
    required this.onNotNow,
  });

  final PendingFileReviewKind kind;
  final List<PossibleRecordingItem> items;
  final bool isBusy;
  final ValueChanged<PendingPossibleRecording> onImportSeparately;
  final ValueChanged<PendingPossibleRecording> onSameRecording;
  final void Function(PendingPossibleRecording entry, String songId)
  onUseForSong;
  final ValueChanged<PendingPossibleRecording> onKeepChangedAudio;
  final ValueChanged<PendingPossibleRecording> onNotNow;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    final secondary = SonusTheme.of(context).colors.textSecondary;

    final (key, title, description) = switch (kind) {
      PendingFileReviewKind.possibleDifferentRecording => (
        'import-review-possible-recordings',
        'Possible different recordings',
        'These files share a title with a song in your library but are at '
            "a different track position, so they weren't imported. Choose "
            'what each one is.',
      ),
      PendingFileReviewKind.possibleReplacedFile => (
        'import-review-replaced-files',
        'Possible replaced files',
        'These files appeared where songs in your library used to be, but '
            "Sonus couldn't prove they're the same audio. Choose what each "
            'one is.',
      ),
      PendingFileReviewKind.audioChanged => (
        'import-review-changed-audio',
        'Changed audio',
        'The music in these files changed since they were imported. Each '
            'still plays its song until you decide.',
      ),
    };

    return Column(
      key: ValueKey<String>(key),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Semantics(
          header: true,
          child: Text(
            title,
            style: textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w800),
          ),
        ),
        const SizedBox(height: 8),
        Text(
          description,
          style: textTheme.bodyLarge?.copyWith(color: secondary),
        ),
        for (final item in items) ...[
          const SizedBox(height: 16),
          _PossibleRecordingCard(
            item: item,
            isBusy: isBusy,
            onImportSeparately: () => onImportSeparately(item.entry),
            onSameRecording: () => onSameRecording(item.entry),
            onUseForSong: (songId) => onUseForSong(item.entry, songId),
            onKeepChangedAudio: () => onKeepChangedAudio(item.entry),
            onNotNow: () => onNotNow(item.entry),
          ),
        ],
      ],
    );
  }
}

class _PossibleRecordingCard extends StatelessWidget {
  const _PossibleRecordingCard({
    required this.item,
    required this.isBusy,
    required this.onImportSeparately,
    required this.onSameRecording,
    required this.onUseForSong,
    required this.onKeepChangedAudio,
    required this.onNotNow,
  });

  final PossibleRecordingItem item;
  final bool isBusy;
  final VoidCallback onImportSeparately;
  final VoidCallback onSameRecording;
  final ValueChanged<String> onUseForSong;
  final VoidCallback onKeepChangedAudio;
  final VoidCallback onNotNow;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    final secondary = SonusTheme.of(context).colors.textSecondary;
    final entry = item.entry;
    final candidate = item.candidate;
    final key = entry.normalizedPath;
    final fileName = entry.displayPath.split('/').last;

    return SonusSurfaceCard(
      key: ValueKey<String>('possible-recording-$key'),
      padding: const EdgeInsets.all(20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            entry.title.isEmpty ? fileName : entry.title,
            style: textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w800),
          ),
          if (entry.artistName.isNotEmpty || entry.albumTitle.isNotEmpty) ...[
            const SizedBox(height: 4),
            Text(
              [
                entry.artistName,
                entry.albumTitle,
              ].where((part) => part.isNotEmpty).join(' · '),
              style: textTheme.bodyLarge,
            ),
          ],
          const SizedBox(height: 2),
          Text(
            _position(
              entry.discNumber,
              entry.trackNumber,
              entry.durationSeconds,
            ),
            style: textTheme.bodyMedium?.copyWith(color: secondary),
          ),
          const SizedBox(height: 2),
          Text(
            entry.displayPath,
            style: textTheme.bodySmall?.copyWith(color: secondary),
          ),
          const SizedBox(height: 12),
          ...switch (entry.kind) {
            PendingFileReviewKind.possibleDifferentRecording => _different(
              textTheme,
              candidate,
              key,
            ),
            PendingFileReviewKind.possibleReplacedFile => _replaced(
              textTheme,
              fileName,
              key,
            ),
            PendingFileReviewKind.audioChanged => _changed(
              textTheme,
              fileName,
              candidate,
              key,
            ),
          },
        ],
      ),
    );
  }

  List<Widget> _different(TextTheme textTheme, Song? candidate, String key) => [
    Text(
      candidate == null
          ? 'The matching song is no longer in your library.'
          : 'May be the same as "${candidate.title}" '
                '(${_position(candidate.discNumber, candidate.trackNumber, candidate.durationSeconds)})',
      style: textTheme.bodyMedium,
    ),
    const SizedBox(height: 16),
    Wrap(
      spacing: 8,
      runSpacing: 8,
      children: [
        FilledButton(
          key: ValueKey<String>('possible-recording-import-$key'),
          onPressed: isBusy ? null : onImportSeparately,
          child: const Text('Import separately'),
        ),
        OutlinedButton(
          key: ValueKey<String>('possible-recording-same-$key'),
          onPressed: isBusy ? null : onSameRecording,
          child: const Text('Same recording'),
        ),
        TextButton(
          key: ValueKey<String>('possible-recording-later-$key'),
          onPressed: isBusy ? null : onNotNow,
          child: const Text('Decide later'),
        ),
      ],
    ),
  ];

  List<Widget> _replaced(TextTheme textTheme, String fileName, String key) {
    final songs = item.candidates;
    // Approved wording (App Update 1.2, BUG-09): choosing a song moves its
    // identity and history onto this file, so the card says so.
    return [
      Text(
        songs.isEmpty
            ? 'The matching song is no longer in your library.'
            : songs.length == 1
            ? "Sonus couldn't confirm that \u201c$fileName\u201d is the same "
                  'recording as \u201c${songs.single.title}\u201d.\n\n'
                  "Use as same song keeps the existing song's identity, "
                  'listening history, playlists, charts, and Moments, but '
                  'associates them with this file.\n\n'
                  'If this is a different recording, choose Add as separate '
                  'song.'
            : "Sonus couldn't confirm that \u201c$fileName\u201d is the same "
                  'recording as any of these songs.\n\n'
                  "Using it as one of them keeps that song's identity, "
                  'listening history, playlists, charts, and Moments, but '
                  'associates them with this file.\n\n'
                  'If this is a different recording, choose Add as separate '
                  'song.',
        style: textTheme.bodyMedium,
      ),
      const SizedBox(height: 16),
      Wrap(
        spacing: 8,
        runSpacing: 8,
        children: [
          for (final song in songs)
            FilledButton(
              key: ValueKey<String>('replaced-file-use-$key-${song.id}'),
              onPressed: isBusy ? null : () => onUseForSong(song.id),
              child: Text(
                songs.length == 1
                    ? 'Use as same song'
                    : 'Use as \u201c${song.title}\u201d',
              ),
            ),
          OutlinedButton(
            key: ValueKey<String>('replaced-file-separate-$key'),
            onPressed: isBusy ? null : onImportSeparately,
            child: const Text('Add as separate song'),
          ),
          TextButton(
            key: ValueKey<String>('possible-recording-later-$key'),
            onPressed: isBusy ? null : onNotNow,
            child: const Text('Decide later'),
          ),
        ],
      ),
    ];
  }

  List<Widget> _changed(
    TextTheme textTheme,
    String fileName,
    Song? candidate,
    String key,
  ) => [
    Text(
      candidate == null
          ? 'The matching song is no longer in your library.'
          : 'The music in \u201c$fileName\u201d changed. It still plays '
                '\u201c${candidate.title}\u201d.',
      style: textTheme.bodyMedium,
    ),
    const SizedBox(height: 16),
    Wrap(
      spacing: 8,
      runSpacing: 8,
      children: [
        FilledButton(
          key: ValueKey<String>('changed-audio-keep-$key'),
          onPressed: isBusy || candidate == null ? null : onKeepChangedAudio,
          child: const Text('Keep this recording as the same song'),
        ),
        TextButton(
          key: ValueKey<String>('possible-recording-later-$key'),
          onPressed: isBusy ? null : onNotNow,
          child: const Text('Decide later'),
        ),
      ],
    ),
  ];

  static String _position(int disc, int track, int durationSeconds) {
    return [
      if (disc > 0) 'Disc $disc',
      track > 0 ? 'Track $track' : 'No track number',
      durationSeconds > 0 ? sonusFormatDuration(durationSeconds) : 'No length',
    ].join(' · ');
  }
}

class _ReviewCompleteState extends StatelessWidget {
  const _ReviewCompleteState();

  @override
  Widget build(BuildContext context) {
    return SonusStateView(
      key: const ValueKey<String>('import-review-complete'),
      icon: Icons.check_circle_outline_rounded,
      title: 'All caught up',
      message: 'There are no imported songs waiting for metadata review.',
      action: FilledButton.tonal(
        onPressed: () => Navigator.of(context).pop(),
        child: const Text('Back to imports'),
      ),
    );
  }
}

class _ReviewErrorState extends StatelessWidget {
  const _ReviewErrorState({required this.onRetry});

  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    return SonusStateView(
      icon: Icons.error_outline_rounded,
      isError: true,
      title: 'Could not load metadata reviews.',
      action: FilledButton.tonal(
        onPressed: onRetry,
        child: const Text('Try again'),
      ),
    );
  }
}
