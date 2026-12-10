import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../../../core/design/sonus_theme.dart';
import '../../../../core/design/widgets/sonus_artwork_image.dart';
import '../../../../core/design/widgets/sonus_form_section.dart';
import '../../../artwork/domain/entities/artwork_crop.dart';
import '../../../artwork/presentation/pages/artwork_crop_editor_page.dart';
import '../../application/services/library_organization_service.dart';
import '../../domain/deletion/permanent_deletion_impact.dart';
import '../models/artist_removal_message.dart';
import '../widgets/artist_profile/artist_library_placement_sheet.dart';
import '../widgets/permanent_deletion/permanent_deletion_sheet.dart';
import '../../application/models/external_metadata_search_query.dart';
import '../../application/models/library_artist.dart';
import '../../domain/profile_title/profile_title_style.dart';
import '../widgets/profile_title/sonus_styled_profile_title.dart';
import 'profile_title_style_page.dart';
import '../../application/repositories/library_query_repository.dart';
import '../../application/services/artist_merge_service.dart';
import '../../application/services/artist_profile_editing_service.dart';
import '../../application/services/external_metadata_application_service.dart';
import '../../application/services/external_metadata_proposal_service.dart';
import '../../application/services/metadata_provider.dart';
import '../controllers/artist_profile_controller.dart';
import '../widgets/musicbrainz_search_dialog.dart';

/// What Artist Studio did to the artist itself, for the profile that
/// opened it. Null when the artist is still there.
sealed class ArtistStudioResult {
  const ArtistStudioResult();
}

/// The artist was merged into another; the profile moves to that one.
class ArtistStudioMergeResult extends ArtistStudioResult {
  const ArtistStudioMergeResult({
    required this.targetArtistId,
    required this.targetArtistName,
  });

  final String targetArtistId;
  final String targetArtistName;
}

/// The artist was removed from the library or deleted permanently; the
/// profile closes.
class ArtistStudioRemovedResult extends ArtistStudioResult {
  const ArtistStudioRemovedResult();
}

/// Artist Studio: the one place where an artist is edited (App Update 1.5
/// Expression, B6). A live preview shows the banner and the portrait as
/// the profile and Top Artists show them; below it, Artwork (replace with
/// crop, reposition, clear), Identity (name, merge), Library placement,
/// MusicBrainz, and Manage (remove from the library, delete permanently,
/// with their confirmations). Sonus colours throughout; only the preview
/// shows the artist's own pictures.
class ArtistStudioPage extends StatefulWidget {
  const ArtistStudioPage({
    super.key,
    required this.controller,
    required this.repository,
    required this.userId,
    this.mergeService,
    this.metadataProvider,
    this.externalMetadataApplicationService,
    this.externalMetadataProposalService,
  });

  final ArtistProfileController controller;
  final LibraryQueryRepository repository;
  final String? userId;
  final ArtistMergeService? mergeService;
  final MetadataProvider? metadataProvider;
  final ExternalMetadataApplicationService? externalMetadataApplicationService;
  final ExternalMetadataProposalService? externalMetadataProposalService;

  @override
  State<ArtistStudioPage> createState() => _ArtistStudioPageState();
}

class _ArtistStudioPageState extends State<ArtistStudioPage> {
  bool _isMerging = false;
  bool _isApplyingMusicBrainz = false;

  ArtistProfileController get controller => widget.controller;

  bool get _canSearchMusicBrainz =>
      widget.metadataProvider != null &&
      widget.externalMetadataApplicationService != null &&
      widget.externalMetadataProposalService != null &&
      !_isApplyingMusicBrainz;

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: controller,
      builder: (context, _) {
        final artist = controller.artist;
        final tokens = SonusTheme.of(context);
        final colors = tokens.colors;
        final userId = widget.userId;
        final canEditArt = controller.canEditArtwork;
        final canCrop = controller.canCropArtwork;
        final placement = context.read<LibraryOrganizationService?>();
        final titleStyles = profileTitleStylesOf(context);

        return Scaffold(
          key: const ValueKey<String>('artist-studio-page'),
          backgroundColor: colors.background,
          appBar: AppBar(
            title: const Text('Artist Studio'),
            backgroundColor: colors.background,
          ),
          body: artist == null
              ? const Center(child: Text('Artist is unavailable.'))
              : ListView(
                  padding: EdgeInsets.fromLTRB(
                    tokens.metrics.pageGutter,
                    4,
                    tokens.metrics.pageGutter,
                    40,
                  ),
                  children: [
                    _ArtistPreview(
                      name: artist.name,
                      bannerPath: controller.bannerPath,
                      portraitPath: controller.topArtistsArtworkPath,
                    ),
                    const SizedBox(height: 14),
                    _RelationshipStrip(
                      albums: controller.albums.length,
                      songs: controller.tracks.length,
                      collaborations: controller.collaborationTracks.length,
                    ),
                    const SizedBox(height: 20),
                    SonusFormSection(
                      title: 'Identity',
                      icon: Icons.badge_outlined,
                      padding: const EdgeInsets.only(bottom: 6),
                      children: [
                        _StudioAction(
                          actionKey: 'artist-studio-edit-name',
                          icon: Icons.edit_outlined,
                          title: 'Edit artist name',
                          subtitle:
                              'Change the display name without changing '
                              'the permanent artist identity.',
                          onTap: controller.canEditArtist(userId)
                              ? () => unawaited(_editName())
                              : null,
                        ),
                        if (titleStyles != null)
                          _StudioAction(
                            actionKey: 'artist-studio-title-style',
                            icon: Icons.text_fields_rounded,
                            title: 'Title style',
                            subtitle: profileTitleStyleSummary(
                              titleStyles,
                              ProfileTitleStyleKey.artist(artist.artistId),
                              title: artist.name,
                            ),
                            onTap: () => unawaited(
                              openProfileTitleStyleEditor(
                                context,
                                repository: titleStyles,
                                subject: ArtistTitleSubject(
                                  artist: artist,
                                  bannerPath: controller.bannerPath,
                                  portraitPath: controller.portraitPath,
                                ),
                              ),
                            ),
                          ),
                        _StudioAction(
                          actionKey: 'artist-studio-merge-artist',
                          icon: Icons.merge_rounded,
                          title: 'Merge artist',
                          subtitle:
                              'Consolidate this identity into another '
                              'artist in your library.',
                          onTap: widget.mergeService == null || _isMerging
                              ? null
                              : () => unawaited(_mergeArtist()),
                        ),
                        _StudioAction(
                          actionKey: 'artist-studio-library-placement',
                          icon: Icons.account_tree_outlined,
                          title: 'Library placement',
                          subtitle:
                              'Show this artist on its own or within a '
                              'project.',
                          onTap: placement == null
                              ? null
                              : () => unawaited(_openLibraryPlacement()),
                        ),
                      ],
                    ),
                    const SizedBox(height: 16),
                    SonusFormSection(
                      key: const ValueKey<String>('artist-studio-artwork'),
                      title: 'Artwork',
                      icon: Icons.image_outlined,
                      padding: const EdgeInsets.fromLTRB(16, 4, 16, 12),
                      children: [
                        _ArtworkSlot(
                          slotKey: 'header',
                          title: 'Banner photo',
                          description:
                              'The wide picture at the top of the profile.',
                          path: controller.bannerPath,
                          wide: true,
                          canEdit: canEditArt,
                          canReposition: canCrop,
                          replaceKey: 'artist-studio-change-header',
                          repositionKey: 'artist-studio-reposition-header',
                          clearKey: 'artist-studio-clear-header',
                          onReplace: () => unawaited(
                            _replaceArtwork(ArtworkCropTarget.artistBanner),
                          ),
                          onReposition: () => unawaited(
                            _repositionArtwork(ArtworkCropTarget.artistBanner),
                          ),
                          onClear: () => unawaited(
                            _runArtworkAction(
                              () =>
                                  controller.clearHeaderArtwork(userId: userId),
                              'Banner photo cleared.',
                            ),
                          ),
                        ),
                        Divider(height: 1, color: colors.divider),
                        _ArtworkSlot(
                          slotKey: 'portrait',
                          title: 'Portrait',
                          description:
                              'The round picture in Top Artists, Charts and '
                              'Search. Without one, the banner is used.',
                          path: controller.portraitPath,
                          wide: false,
                          canEdit: canEditArt,
                          canReposition: canCrop,
                          replaceKey: 'artist-studio-change-top-artists',
                          repositionKey: 'artist-studio-reposition-portrait',
                          clearKey: 'artist-studio-clear-top-artists',
                          onReplace: () => unawaited(
                            _replaceArtwork(ArtworkCropTarget.artistPortrait),
                          ),
                          onReposition: () => unawaited(
                            _repositionArtwork(
                              ArtworkCropTarget.artistPortrait,
                            ),
                          ),
                          onClear: () => unawaited(
                            _runArtworkAction(
                              () => controller.clearTopArtistsArtwork(
                                userId: userId,
                              ),
                              'Portrait cleared.',
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 16),
                    SonusFormSection(
                      title: 'Metadata',
                      icon: Icons.travel_explore_rounded,
                      padding: const EdgeInsets.only(bottom: 6),
                      children: [
                        _StudioAction(
                          actionKey: 'artist-studio-search-musicbrainz',
                          icon: Icons.public_rounded,
                          title: 'Search MusicBrainz',
                          subtitle:
                              'Find a MusicBrainz artist match and review '
                              'what it would change.',
                          onTap: _canSearchMusicBrainz
                              ? () => unawaited(_searchMusicBrainz())
                              : null,
                        ),
                      ],
                    ),
                    const SizedBox(height: 16),
                    SonusFormSection(
                      key: const ValueKey<String>('artist-studio-manage'),
                      title: 'Manage',
                      icon: Icons.inventory_2_outlined,
                      padding: const EdgeInsets.only(bottom: 6),
                      children: [
                        _StudioAction(
                          actionKey: 'artist-studio-remove-artist',
                          icon: Icons.delete_outline,
                          title: 'Remove artist from library',
                          subtitle:
                              'Only for an artist nothing refers to any '
                              'more. Music files are never deleted.',
                          onTap: controller.canRemoveArtist(userId)
                              ? () => unawaited(_removeArtist())
                              : null,
                        ),
                        _StudioAction(
                          actionKey: 'artist-studio-delete-permanently',
                          icon: Icons.delete_forever_outlined,
                          title: 'Delete artist permanently…',
                          subtitle:
                              'Removes the artist and their listening '
                              'history. Shows what it affects first.',
                          destructive: true,
                          onTap: () => unawaited(_deletePermanently()),
                        ),
                      ],
                    ),
                  ],
                ),
        );
      },
    );
  }

  Future<void> _searchMusicBrainz() async {
    final artist = controller.artist;
    final provider = widget.metadataProvider;
    final applicationService = widget.externalMetadataApplicationService;
    final proposalService = widget.externalMetadataProposalService;

    if (artist == null ||
        provider == null ||
        applicationService == null ||
        proposalService == null ||
        _isApplyingMusicBrainz) {
      return;
    }

    setState(() {
      _isApplyingMusicBrainz = true;
    });

    try {
      final selection = await showDialog<MusicBrainzSearchSelection>(
        context: context,
        builder: (dialogContext) {
          return MusicBrainzSearchDialog(
            provider: provider,
            query: ExternalMetadataSearchQuery(
              entityKind: ExternalMetadataEntityKind.artist,
              artistName: artist.name,
            ),
            previewer: (candidate) {
              return proposalService.previewArtist(
                artistId: artist.artistId,
                candidate: candidate,
              );
            },
            applier: (candidate) {
              return applicationService.applyArtistCandidate(
                userId: widget.userId,
                artistId: artist.artistId,
                candidate: candidate,
              );
            },
            reviewedApplier: (candidate, confirmedFields) {
              return applicationService.confirmReviewedArtistCandidate(
                userId: widget.userId,
                artistId: artist.artistId,
                candidate: candidate,
                confirmedFields: confirmedFields,
              );
            },
          );
        },
      );

      if (!mounted || selection == null) {
        return;
      }

      await controller.refresh();

      if (!mounted) {
        return;
      }

      final result = selection.result;

      final message = result.requiresReview
          ? 'MusicBrainz match selected. Some fields still require review.'
          : result.hasProtectedFields
          ? 'MusicBrainz match selected. Protected fields were not changed.'
          : result.entityChanged
          ? 'MusicBrainz metadata applied.'
          : 'MusicBrainz metadata already matched this artist.';

      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          key: const ValueKey<String>(
            'artist-studio-musicbrainz-result-message',
          ),
          content: Text(message),
        ),
      );
    } finally {
      if (mounted) {
        setState(() {
          _isApplyingMusicBrainz = false;
        });
      }
    }
  }

  Future<void> _editName() async {
    final artist = controller.artist;

    if (artist == null || !controller.canEditArtist(widget.userId)) {
      return;
    }

    try {
      final name = await showDialog<String>(
        context: context,
        builder: (dialogContext) {
          return _ArtistStudioNameEditDialog(initialName: artist.name);
        },
      );

      if (!mounted || name == null) {
        return;
      }

      final changed = await controller.renameArtist(
        userId: widget.userId,
        name: name,
      );

      if (!mounted || !changed) {
        return;
      }

      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('Artist name updated.')));
    } on ArtistNameCollisionException {
      if (!mounted) {
        return;
      }

      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          key: ValueKey<String>('artist-studio-rename-collision-message'),
          content: Text(
            'Another artist already owns this identity. '
            'Use Merge artist to consolidate them.',
          ),
        ),
      );
    } catch (_) {
      if (!mounted) {
        return;
      }

      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Could not update artist name.')),
      );
    }
  }

  Future<void> _mergeArtist() async {
    final sourceArtist = controller.artist;
    final mergeService = widget.mergeService;

    if (sourceArtist == null || mergeService == null || _isMerging) {
      return;
    }

    try {
      final artists =
          (await widget.repository.getArtists())
              .where((artist) => artist.artistId != sourceArtist.artistId)
              .toList(growable: false)
            ..sort(
              (a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()),
            );

      if (!mounted) {
        return;
      }

      if (artists.isEmpty) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text(
              'There are no other artists available to merge into.',
            ),
          ),
        );
        return;
      }

      final target = await showDialog<LibraryArtist>(
        context: context,
        builder: (dialogContext) {
          return SimpleDialog(
            key: const ValueKey<String>('artist-studio-merge-target-dialog'),
            title: const Text('Merge into artist'),
            children: [
              for (final artist in artists)
                SimpleDialogOption(
                  key: ValueKey<String>(
                    'artist-studio-merge-target-${artist.artistId}',
                  ),
                  onPressed: () => Navigator.of(dialogContext).pop(artist),
                  child: Text(artist.name),
                ),
            ],
          );
        },
      );

      if (!mounted || target == null) {
        return;
      }

      final confirmed = await showDialog<bool>(
        context: context,
        builder: (dialogContext) {
          return AlertDialog(
            key: const ValueKey<String>('artist-studio-merge-confirmation'),
            title: Text('Merge ${sourceArtist.name}?'),
            content: Text(
              'Albums, songs, collaboration links, and historical artist '
              'references will move to ${target.name}. '
              'The ${sourceArtist.name} identity will then be removed.',
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.of(dialogContext).pop(false),
                child: const Text('Cancel'),
              ),
              FilledButton(
                key: const ValueKey<String>('artist-studio-merge-confirm'),
                onPressed: () => Navigator.of(dialogContext).pop(true),
                child: const Text('Merge'),
              ),
            ],
          );
        },
      );

      if (!mounted || confirmed != true) {
        return;
      }

      setState(() {
        _isMerging = true;
      });

      await mergeService.mergeArtists(
        userId: widget.userId,
        sourceArtistId: sourceArtist.artistId,
        targetArtistId: target.artistId,
      );

      if (!mounted) {
        return;
      }

      Navigator.of(context).pop(
        ArtistStudioMergeResult(
          targetArtistId: target.artistId,
          targetArtistName: target.name,
        ),
      );
    } on ArtistMergeAlbumCollisionException {
      if (!mounted) {
        return;
      }

      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          key: ValueKey<String>('artist-studio-album-collision-message'),
          content: Text(
            'These artists have matching album identities. '
            'Resolve the album collision before merging.',
          ),
        ),
      );
    } on ArtistMergeCreditCollisionException {
      if (!mounted) {
        return;
      }

      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          key: ValueKey<String>('artist-studio-credit-collision-message'),
          content: Text(
            'A song already credits both artists. '
            'Resolve that credit relationship before merging.',
          ),
        ),
      );
    } catch (_) {
      if (!mounted) {
        return;
      }

      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('Could not merge artists.')));
    } finally {
      if (mounted) {
        setState(() {
          _isMerging = false;
        });
      }
    }
  }

  /// Replace: pick a picture, then frame it in the crop editor where
  /// cropping is available; otherwise assign it as picked.
  Future<void> _replaceArtwork(ArtworkCropTarget target) {
    final banner = target == ArtworkCropTarget.artistBanner;
    return _runArtworkAction(() async {
      if (!controller.canCropArtwork) {
        return banner
            ? controller.changeHeaderArtwork(userId: widget.userId)
            : controller.changeTopArtistsArtwork(userId: widget.userId);
      }
      final path = await controller.pickArtworkFile();
      if (path == null || !mounted) return false;
      final decision = await showArtworkCropEditor(
        context,
        imagePath: path,
        target: target,
        previewName: controller.artist?.name,
      );
      if (decision is! ArtworkCropSave) return false;
      return controller.applyArtworkCrop(
        target: target,
        sourcePath: path,
        rect: decision.rect,
        userId: widget.userId,
      );
    }, banner ? 'Banner photo updated.' : 'Portrait updated.');
  }

  /// Reposition: the crop editor on the original picture, with "use the
  /// full original" where a crop exists. The original file is never
  /// changed.
  Future<void> _repositionArtwork(ArtworkCropTarget target) async {
    final messenger = ScaffoldMessenger.of(context);
    final name = target == ArtworkCropTarget.artistBanner
        ? 'banner'
        : 'portrait';

    try {
      final source = await controller.artworkRepositionSource(target);

      if (source == null || !mounted) {
        return;
      }

      final decision = await showArtworkCropEditor(
        context,
        imagePath: source.filePath,
        target: target,
        initialRect: source.rect,
        canReset: source.isRecropping,
        previewName: controller.artist?.name,
      );

      final String? message = switch (decision) {
        ArtworkCropSave(:final rect) =>
          await controller.applyArtworkCrop(
                target: target,
                sourcePath: source.filePath,
                rect: rect,
                userId: widget.userId,
              )
              ? 'The $name was repositioned.'
              : null,
        ArtworkCropReset() =>
          await controller.resetArtworkCrop(target, userId: widget.userId)
              ? 'The full original $name is back.'
              : null,
        null => null,
      };

      if (message != null && mounted) {
        messenger.showSnackBar(SnackBar(content: Text(message)));
      }
    } catch (_) {
      if (mounted) {
        messenger.showSnackBar(
          SnackBar(content: Text('Could not reposition the $name.')),
        );
      }
    }
  }

  /// "Assign to Project", "Show as its own artist" and "Undo my choice".
  Future<void> _openLibraryPlacement() async {
    final service = context.read<LibraryOrganizationService?>();
    final artist = controller.artist;

    if (service == null || artist == null) return;

    await showArtistLibraryPlacement(
      context,
      artistId: artist.artistId,
      artistName: artist.name,
      service: service,
      library: widget.repository,
    );
  }

  Future<void> _removeArtist() async {
    final artist = controller.artist;
    final userId = widget.userId;

    if (artist == null || !controller.canRemoveArtist(userId)) {
      return;
    }

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) {
        return AlertDialog(
          key: const ValueKey<String>('artist-remove-confirmation-dialog'),
          title: Text('Remove ${artist.name}?'),
          content: const Text(
            'This removes the artist entry from Sonus. '
            'Your music and audio files will not be deleted.',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(false),
              child: const Text('Cancel'),
            ),
            FilledButton(
              key: const ValueKey<String>('artist-remove-confirm-button'),
              onPressed: () => Navigator.of(dialogContext).pop(true),
              child: const Text('Remove'),
            ),
          ],
        );
      },
    );

    if (!mounted || confirmed != true) {
      return;
    }

    try {
      final removed = await controller.removeArtist(userId: userId);

      if (!mounted || !removed) {
        return;
      }

      Navigator.of(context).pop(const ArtistStudioRemovedResult());
    } on ArtistStillReferencedException catch (error) {
      if (!mounted) {
        return;
      }

      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          key: const ValueKey<String>('artist-remove-referenced-message'),
          content: Text(artistRemovalBlockedMessage(error.references)),
        ),
      );
    } catch (_) {
      if (!mounted) {
        return;
      }

      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          key: ValueKey<String>('artist-remove-error-message'),
          content: Text('Could not remove artist.'),
        ),
      );
    }
  }

  /// App Update 1.2's permanent-deletion flow, unchanged: its sheet shows
  /// the impact and asks for confirmation.
  Future<void> _deletePermanently() async {
    final artist = controller.artist;
    if (artist == null) return;
    final messenger = ScaffoldMessenger.maybeOf(context);
    final deleted = await showPermanentDeletion(
      context,
      target: PermanentDeletionTarget.artist(controller.artistId),
      name: artist.name,
      artworkPath: controller.portraitPath ?? controller.headerArtworkPath,
    );
    if (!deleted || !mounted) return;
    Navigator.of(context).pop(const ArtistStudioRemovedResult());
    messenger?.showSnackBar(
      SnackBar(
        key: const ValueKey<String>('permanent-deletion-done'),
        content: Text('${artist.name} was permanently deleted.'),
      ),
    );
  }

  Future<void> _runArtworkAction(
    Future<bool> Function() action,
    String successMessage,
  ) async {
    try {
      final changed = await action();

      if (!mounted || !changed) {
        return;
      }

      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(successMessage)));
    } catch (_) {
      if (!mounted) {
        return;
      }

      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Could not update artist artwork.')),
      );
    }
  }
}

class _ArtistStudioNameEditDialog extends StatefulWidget {
  const _ArtistStudioNameEditDialog({required this.initialName});

  final String initialName;

  @override
  State<_ArtistStudioNameEditDialog> createState() =>
      _ArtistStudioNameEditDialogState();
}

class _ArtistStudioNameEditDialogState
    extends State<_ArtistStudioNameEditDialog> {
  late final TextEditingController _controller;
  String? _error;

  @override
  void initState() {
    super.initState();
    _controller = TextEditingController(text: widget.initialName);
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _submit() {
    final name = _controller.text.trim();

    if (name.isEmpty) {
      setState(() => _error = 'Artist name cannot be blank.');
      return;
    }

    Navigator.of(context).pop(name);
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      key: const ValueKey<String>('artist-studio-name-dialog'),
      title: const Text('Edit artist name'),
      content: TextField(
        key: const ValueKey<String>('artist-studio-name-field'),
        controller: _controller,
        autofocus: true,
        textInputAction: TextInputAction.done,
        decoration: InputDecoration(
          labelText: 'Artist name',
          errorText: _error,
        ),
        onChanged: (_) {
          if (_error != null) setState(() => _error = null);
        },
        onSubmitted: (_) => _submit(),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Cancel'),
        ),
        FilledButton(
          key: const ValueKey<String>('artist-studio-name-save'),
          onPressed: _submit,
          child: const Text('Save'),
        ),
      ],
    );
  }
}

/// The artist as the profile and Top Artists show them: the banner across
/// the top, fading into the page, with the portrait and the name over its
/// foot. Updates as soon as either picture changes.
class _ArtistPreview extends StatelessWidget {
  const _ArtistPreview({
    required this.name,
    required this.bannerPath,
    required this.portraitPath,
  });

  final String name;
  final String? bannerPath;
  final String? portraitPath;

  @override
  Widget build(BuildContext context) {
    final tokens = SonusTheme.of(context);
    final colors = tokens.colors;
    final banner = bannerPath;

    return MergeSemantics(
      child: LayoutBuilder(
        builder: (context, constraints) {
          final width = constraints.maxWidth;
          final bannerHeight = (width * 0.42).clamp(120.0, 220.0);
          final portrait = (width * 0.2).clamp(64.0, 88.0);
          // The portrait overlaps the banner's foot as on the profile; the
          // name sits beside it on the page, legible over any photo.
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Stack(
                clipBehavior: Clip.none,
                children: [
                  ClipRRect(
                    key: const ValueKey<String>('artist-studio-preview'),
                    borderRadius: BorderRadius.circular(
                      tokens.metrics.artworkRadius,
                    ),
                    child: SizedBox(
                      height: bannerHeight,
                      child: Stack(
                        fit: StackFit.expand,
                        children: [
                          ColoredBox(color: colors.surface),
                          if (banner != null)
                            Image.file(
                              File(banner),
                              key: const ValueKey<String>(
                                'artist-studio-preview-banner',
                              ),
                              fit: BoxFit.cover,
                              alignment: Alignment.topCenter,
                              cacheWidth:
                                  (width *
                                          MediaQuery.devicePixelRatioOf(
                                            context,
                                          ))
                                      .round(),
                              gaplessPlayback: true,
                              excludeFromSemantics: true,
                              errorBuilder: (context, error, stackTrace) =>
                                  const SizedBox.shrink(),
                            )
                          else
                            Center(
                              child: Text(
                                'No banner photo',
                                style: Theme.of(context).textTheme.bodySmall
                                    ?.copyWith(color: colors.textSecondary),
                              ),
                            ),
                          // The profile's fade into the page.
                          DecoratedBox(
                            decoration: BoxDecoration(
                              gradient: LinearGradient(
                                begin: Alignment.topCenter,
                                end: Alignment.bottomCenter,
                                stops: const [0.45, 1],
                                colors: [
                                  colors.background.withValues(alpha: 0),
                                  colors.background.withValues(alpha: 0.85),
                                ],
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                  Positioned(
                    left: 12,
                    bottom: -portrait / 2,
                    child: ExcludeSemantics(
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          border: Border.all(
                            color: colors.background,
                            width: 3,
                          ),
                        ),
                        child: SonusArtworkImage(
                          key: const ValueKey<String>(
                            'artist-studio-preview-portrait',
                          ),
                          path: portraitPath,
                          size: portrait,
                          circular: true,
                          placeholderIcon: Icons.person_rounded,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
              Padding(
                padding: EdgeInsets.only(left: 12 + portrait + 14, top: 8),
                child: ConstrainedBox(
                  constraints: BoxConstraints(minHeight: portrait / 2),
                  child: Text(
                    name,
                    key: const ValueKey<String>('artist-studio-heading'),
                    maxLines: 3,
                    overflow: TextOverflow.ellipsis,
                    style: Theme.of(context).textTheme.headlineSmall?.copyWith(
                      color: colors.textPrimary,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}

/// Albums, primary songs and collaborations, as the profile counts them.
class _RelationshipStrip extends StatelessWidget {
  const _RelationshipStrip({
    required this.albums,
    required this.songs,
    required this.collaborations,
  });

  final int albums;
  final int songs;
  final int collaborations;

  @override
  Widget build(BuildContext context) {
    final colors = SonusTheme.of(context).colors;
    final text = Theme.of(context).textTheme;
    // Even columns; with large text, whole items that wrap as a group,
    // never a label broken mid-word.
    final large = MediaQuery.textScalerOf(context).scale(10) > 13.5;
    Widget stat(String label, int value) {
      final item = MergeSemantics(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              '$value',
              style: text.titleLarge?.copyWith(
                color: colors.textPrimary,
                fontWeight: FontWeight.w800,
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            ),
            Text(
              label,
              style: text.bodySmall?.copyWith(color: colors.textSecondary),
            ),
          ],
        ),
      );
      return large ? item : Expanded(child: item);
    }

    final stats = [
      stat('Albums', albums),
      stat('Primary songs', songs),
      stat('Collaborations', collaborations),
    ];
    return Padding(
      key: const ValueKey<String>('artist-studio-relationship-summary'),
      padding: const EdgeInsets.symmetric(horizontal: 4),
      child: large
          ? Wrap(spacing: 28, runSpacing: 10, children: stats)
          : Row(crossAxisAlignment: CrossAxisAlignment.start, children: stats),
    );
  }
}

/// One picture of the artist: a preview at its own shape (wide banner or
/// round portrait), what it is for, and Replace, Reposition and Clear.
class _ArtworkSlot extends StatelessWidget {
  const _ArtworkSlot({
    required this.slotKey,
    required this.title,
    required this.description,
    required this.path,
    required this.wide,
    required this.canEdit,
    required this.canReposition,
    required this.replaceKey,
    required this.repositionKey,
    required this.clearKey,
    required this.onReplace,
    required this.onReposition,
    required this.onClear,
  });

  final String slotKey;
  final String title;
  final String description;
  final String? path;
  final bool wide;
  final bool canEdit;
  final bool canReposition;
  final String replaceKey;
  final String repositionKey;
  final String clearKey;
  final VoidCallback onReplace;
  final VoidCallback onReposition;
  final VoidCallback onClear;

  @override
  Widget build(BuildContext context) {
    final tokens = SonusTheme.of(context);
    final colors = tokens.colors;
    final text = Theme.of(context).textTheme;
    final path = this.path;
    final has = path != null;
    const thumbHeight = 56.0;

    final Widget thumb;
    if (wide) {
      thumb = ClipRRect(
        borderRadius: BorderRadius.circular(8),
        child: SizedBox(
          width: thumbHeight * 16 / 9,
          height: thumbHeight,
          child: has
              ? Image.file(
                  File(path),
                  fit: BoxFit.cover,
                  alignment: Alignment.topCenter,
                  cacheWidth:
                      (thumbHeight *
                              16 /
                              9 *
                              MediaQuery.devicePixelRatioOf(context))
                          .round(),
                  gaplessPlayback: true,
                  excludeFromSemantics: true,
                  errorBuilder: (context, error, stackTrace) =>
                      ColoredBox(color: colors.surface),
                )
              : ColoredBox(
                  color: colors.surface,
                  child: Icon(
                    Icons.panorama_outlined,
                    color: colors.textSecondary,
                  ),
                ),
        ),
      );
    } else {
      thumb = SizedBox(
        width: thumbHeight * 16 / 9,
        child: Center(
          child: SonusArtworkImage(
            path: path,
            size: thumbHeight,
            circular: true,
            placeholderIcon: Icons.person_rounded,
          ),
        ),
      );
    }

    return Padding(
      key: ValueKey<String>('artist-studio-slot-$slotKey'),
      padding: const EdgeInsets.symmetric(vertical: 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              ExcludeSemantics(child: thumb),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      style: text.titleSmall?.copyWith(
                        color: colors.textPrimary,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      has ? description : '$description Not set.',
                      style: text.bodySmall?.copyWith(
                        color: colors.textSecondary,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 4,
            runSpacing: 0,
            children: [
              TextButton.icon(
                key: ValueKey<String>(replaceKey),
                onPressed: canEdit ? onReplace : null,
                icon: const Icon(Icons.add_photo_alternate_outlined, size: 18),
                label: Text(has ? 'Replace' : 'Add'),
              ),
              if (has && canReposition)
                TextButton.icon(
                  key: ValueKey<String>(repositionKey),
                  onPressed: canEdit ? onReposition : null,
                  icon: const Icon(Icons.crop_rounded, size: 18),
                  label: const Text('Reposition'),
                ),
              if (has)
                TextButton.icon(
                  key: ValueKey<String>(clearKey),
                  onPressed: canEdit ? onClear : null,
                  icon: const Icon(Icons.hide_image_outlined, size: 18),
                  label: const Text('Clear'),
                ),
            ],
          ),
        ],
      ),
    );
  }
}

/// A Studio action: icon, title and one line of what it does, no frame.
class _StudioAction extends StatelessWidget {
  const _StudioAction({
    required this.actionKey,
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.onTap,
    this.destructive = false,
  });

  final String actionKey;
  final IconData icon;
  final String title;
  final String subtitle;
  final VoidCallback? onTap;
  final bool destructive;

  @override
  Widget build(BuildContext context) {
    final error = Theme.of(context).colorScheme.error;
    return ListTile(
      key: ValueKey<String>(actionKey),
      leading: Icon(icon, color: destructive && onTap != null ? error : null),
      title: Text(
        title,
        style: destructive && onTap != null ? TextStyle(color: error) : null,
      ),
      subtitle: Text(subtitle),
      enabled: onTap != null,
      onTap: onTap,
    );
  }
}
