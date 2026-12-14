import '../../data/repositories/sqlite_song_single_presentation_repository.dart';
import '../../application/profile_title/profile_title_style_repository.dart';
import '../../data/profile_title/sqlite_profile_title_style_repository.dart';
import '../../application/services/song_single_presentation_service.dart';
import '../../../artwork/data/repositories/sqlite_artwork_crop_repository.dart';
import '../../../artwork/application/services/artwork_crop_service.dart';
import 'package:path_provider/path_provider.dart';
import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:provider/provider.dart';

import '../../../../core/database/app_database.dart';
import '../../../audio_lab/application/audio_lab_studio.dart';
import '../../../../core/privacy/online_lookup_consent.dart';
import '../../../artwork/application/services/artwork_assignment_service.dart';
import '../../../artwork/application/services/artwork_file_picker.dart';
import '../../../artwork/data/daos/artwork_asset_dao.dart';
import '../../../artwork/data/repositories/sqlite_artwork_asset_repository.dart';
import '../../../artwork/data/services/file_system_artwork_managed_storage.dart';
import '../../../artwork/presentation/services/file_picker_artwork_file_picker.dart';
import '../../../search/application/repositories/library_search_repository.dart';
import '../../../sync/data/repositories/sync_mutation_transaction_runner.dart';
import '../../../settings/application/controllers/metadata_intelligence_settings_controller.dart';
import '../models/library_navigation_memory.dart';
import '../../application/repositories/library_query_repository.dart';
import '../../application/services/album_edition_management_service.dart';
import '../../application/services/album_edition_track_ordering_service.dart';
import '../../data/repositories/sqlite_album_edition_disc_label_repository.dart';
import '../../domain/repositories/album_edition_disc_label_repository.dart';
import '../../application/services/album_profile_editing_service.dart';
import '../../application/services/artist_creation_service.dart';
import '../../application/services/artist_merge_service.dart';
import '../../application/services/artist_profile_editing_service.dart';
import '../../application/services/artist_retirement_service.dart';
import '../../application/services/external_metadata_application_service.dart';
import '../../application/services/external_metadata_proposal_service.dart';
import '../../../analytics/application/services/listening_artist_attribution.dart';
import '../../application/services/library_organization_service.dart';
import '../../data/daos/album_dao.dart';
import '../../data/daos/metadata_field_state_dao.dart';
import '../../data/repositories/sqlite_album_repository.dart';
import '../../data/repositories/sqlite_metadata_field_state_repository.dart';
import '../../application/services/metadata_provider.dart';
import '../../application/services/song_block_service.dart';
import '../../application/services/track_profile_editing_service.dart';
import '../../data/daos/album_edition_dao.dart';
import '../../data/daos/artist_dao.dart';
import '../../data/daos/library_query_dao.dart';
import '../../data/daos/song_artist_credit_dao.dart';
import '../../data/daos/song_dao.dart';
import '../../data/repositories/sqlite_album_edition_repository.dart';
import '../../data/repositories/sqlite_artist_repository.dart';
import '../../data/repositories/sqlite_artist_reference_repository.dart';
import '../../data/repositories/sqlite_library_organization_repository.dart';
import '../../data/repositories/sqlite_library_query_repository.dart';
import '../../data/repositories/sqlite_song_artist_credit_repository.dart';
import '../../data/repositories/sqlite_song_repository.dart';
import '../../data/services/musicbrainz/musicbrainz_api_client.dart';
import '../../data/services/musicbrainz/musicbrainz_http_transport.dart';
import '../../data/services/musicbrainz/musicbrainz_metadata_provider.dart';
import '../../domain/repositories/song_artist_credit_repository.dart';

class LibraryQueryScope extends StatefulWidget {
  const LibraryQueryScope({super.key, required this.child, this.database});

  final Widget child;
  final AppDatabase? database;

  @override
  State<LibraryQueryScope> createState() => _LibraryQueryScopeState();
}

class _LibraryQueryScopeState extends State<LibraryQueryScope> {
  late final AppDatabase _database;
  late final bool _ownsDatabase;

  LibraryQueryRepository? _repository;
  LibrarySearchRepository? _searchRepository;
  ArtworkAssignmentService? _artworkAssignmentService;
  ArtworkCropService? _artworkCropService;
  AlbumProfileEditingService? _albumProfileEditingService;
  AlbumEditionTrackOrderingService? _albumEditionTrackOrderingService;
  AlbumEditionDiscLabelRepository? _discLabelRepository;
  SongSinglePresentationService? _singlePresentationService;
  AlbumEditionManagementService? _albumEditionManagementService;
  LibraryOrganizationService? _libraryOrganizationService;
  ListeningArtistAttribution? _libraryArtistAttribution;
  ArtistCreationService? _artistCreationService;
  ArtistMergeService? _artistMergeService;
  ArtistProfileEditingService? _artistProfileEditingService;
  ArtistRetirementService? _artistRetirementService;
  SongBlockService? _songBlockService;
  SongArtistCreditRepository? _songArtistCreditRepository;
  TrackProfileEditingService? _trackProfileEditingService;

  MetadataProvider? _metadataProvider;
  ExternalMetadataApplicationService? _externalMetadataApplicationService;
  ExternalMetadataProposalService? _externalMetadataProposalService;
  DartIoMusicBrainzHttpTransport? _musicBrainzTransport;
  late final MetadataIntelligenceSettingsController
  _metadataIntelligenceSettingsController;

  /// Profile Title Typography: per-entity hero title styles and the
  /// imported fonts and wordmarks (local only, database version 51),
  /// loaded once.
  late final SqliteProfileTitleStyleRepository _profileTitleStyles;

  /// App Update 1.7 S2-S4: Audio Lab's Song Highlights and Audio Edits.
  late final AudioLabStudio _audioLabStudio;

  @override
  void initState() {
    super.initState();

    _ownsDatabase = widget.database == null;
    _database = widget.database ?? AppDatabase();
    _profileTitleStyles = SqliteProfileTitleStyleRepository(_database);
    _audioLabStudio = AudioLabStudio.forDatabase(_database);
    // Title styles are presentation only: if they cannot be read, every
    // title is simply drawn as the default.
    unawaited(_profileTitleStyles.load().catchError((Object _) {}));

    _metadataIntelligenceSettingsController =
        MetadataIntelligenceSettingsController();

    _metadataIntelligenceSettingsController.addListener(
      _handleMetadataIntelligenceSettingsChanged,
    );

    unawaited(_metadataIntelligenceSettingsController.load());
    unawaited(_initialize());
  }

  Future<void> _initialize() async {
    final database = await _database.database;

    final libraryQueryRepository = SqliteLibraryQueryRepository(
      LibraryQueryDao(database),
    );

    final artworkAssignmentService = ArtworkAssignmentService(
      artworkAssetRepository: SqliteArtworkAssetRepository(
        ArtworkAssetDao(database),
      ),
      artistRepository: SqliteArtistRepository(ArtistDao(database)),
      albumEditionRepository: SqliteAlbumEditionRepository(
        AlbumEditionDao(database),
      ),
      songRepository: SqliteSongRepository(SongDao(database)),
      artworkManagedStorage: FileSystemArtworkManagedStorage(),
      mutationRunner: SyncMutationTransactionRunner(appDatabase: _database),
    );

    // SN-45: crops reuse the same assignment service, so cropped artwork
    // gets the same managed storage, provenance and sync records.
    final artworkCropService = ArtworkCropService(
      assignment: artworkAssignmentService,
      crops: SqliteArtworkCropRepository(database),
      assets: SqliteArtworkAssetRepository(ArtworkAssetDao(database)),
      temporaryDirectory: getTemporaryDirectory,
    );

    final albumProfileEditingService = AlbumProfileEditingService(
      mutationRunner: SyncMutationTransactionRunner(appDatabase: _database),
    );

    final albumEditionTrackOrderingService = AlbumEditionTrackOrderingService(
      mutationRunner: SyncMutationTransactionRunner(appDatabase: _database),
    );

    final albumEditionManagementService = AlbumEditionManagementService(
      mutationRunner: SyncMutationTransactionRunner(appDatabase: _database),
    );

    // Device-local organization: soundtrack grouping, "Assign to Project"
    // and release classification.
    final libraryOrganizationService = LibraryOrganizationService(
      library: libraryQueryRepository,
      collaborators: libraryQueryRepository,
      organization: SqliteLibraryOrganizationRepository(_database),
    );

    final artistCreationService = ArtistCreationService(
      mutationRunner: SyncMutationTransactionRunner(appDatabase: _database),
    );

    final artistProfileEditingService = ArtistProfileEditingService(
      mutationRunner: SyncMutationTransactionRunner(appDatabase: _database),
    );

    // Read-only: which artists are active, kept for history or removable.
    final artistRetirementService = ArtistRetirementService(
      () async => SqliteArtistReferenceRepository(database),
    );

    final artistMergeService = ArtistMergeService(
      mutationRunner: SyncMutationTransactionRunner(appDatabase: _database),
    );

    final songBlockService = SongBlockService(
      mutationRunner: SyncMutationTransactionRunner(appDatabase: _database),
    );

    final songArtistCreditRepository = SqliteSongArtistCreditRepository(
      SongArtistCreditDao(database),
    );

    final trackProfileEditingService = TrackProfileEditingService(
      mutationRunner: SyncMutationTransactionRunner(appDatabase: _database),
    );

    final musicBrainzTransport = DartIoMusicBrainzHttpTransport();

    final metadataProvider = MusicBrainzMetadataProvider(
      client: MusicBrainzApiClient(
        transport: musicBrainzTransport,
        userAgent: 'Sonus/1.0.0 (https://github.com/pcasseus/sonus-next)',
      ),
    );

    final externalMetadataApplicationService =
        ExternalMetadataApplicationService(
          mutationRunner: SyncMutationTransactionRunner(appDatabase: _database),
          organization: SqliteLibraryOrganizationRepository(_database),
        );

    final externalMetadataProposalService = ExternalMetadataProposalService(
      artistRepository: SqliteArtistRepository(ArtistDao(database)),
      albumRepository: SqliteAlbumRepository(AlbumDao(database)),
      albumEditionRepository: SqliteAlbumEditionRepository(
        AlbumEditionDao(database),
      ),
      songRepository: SqliteSongRepository(SongDao(database)),
      metadataFieldStateRepository: SqliteMetadataFieldStateRepository(
        MetadataFieldStateDao(database),
      ),
    );

    if (!mounted) {
      musicBrainzTransport.close();
      return;
    }

    setState(() {
      _repository = libraryQueryRepository;
      _searchRepository = libraryQueryRepository;
      _artworkAssignmentService = artworkAssignmentService;
      _artworkCropService = artworkCropService;
      _albumProfileEditingService = albumProfileEditingService;
      _albumEditionTrackOrderingService = albumEditionTrackOrderingService;
      _discLabelRepository = SqliteAlbumEditionDiscLabelRepository(database);
      // App Update 1.3 (REF-1.3-04): Singles' own dates and covers.
      _singlePresentationService = SongSinglePresentationService(
        presentations: SqliteSongSinglePresentationRepository(
          database,
          appDatabase: _database,
        ),
        songs: SqliteSongRepository(SongDao(database)),
        artwork: artworkAssignmentService,
      );
      _albumEditionManagementService = albumEditionManagementService;
      _libraryOrganizationService = libraryOrganizationService;
      _libraryArtistAttribution = OrganizationArtistAttribution(
        libraryOrganizationService,
      );
      _artistCreationService = artistCreationService;
      _artistProfileEditingService = artistProfileEditingService;
      _artistRetirementService = artistRetirementService;
      _artistMergeService = artistMergeService;
      _songBlockService = songBlockService;
      _songArtistCreditRepository = songArtistCreditRepository;
      _trackProfileEditingService = trackProfileEditingService;
      _metadataProvider = metadataProvider;
      _externalMetadataApplicationService = externalMetadataApplicationService;
      _externalMetadataProposalService = externalMetadataProposalService;
      _musicBrainzTransport = musicBrainzTransport;
    });
  }

  void _handleMetadataIntelligenceSettingsChanged() {
    if (mounted) {
      setState(() {});
    }
  }

  @override
  Widget build(BuildContext context) {
    return MultiProvider(
      providers: [
        ChangeNotifierProvider<MetadataIntelligenceSettingsController>.value(
          value: _metadataIntelligenceSettingsController,
        ),
        ChangeNotifierProvider<ProfileTitleStyleRepository?>.value(
          value: _profileTitleStyles,
        ),
        // Where the Artist Roster left off: in memory only, one per app
        // process (App Update 1.1).
        Provider<LibraryNavigationMemory>.value(
          value: LibraryNavigationMemory.shared,
        ),
        Provider<AppDatabase>.value(value: _database),
        // App Update 1.7 S2-S4: read by Audio Lab and the Track Studio entry.
        Provider<AudioLabStudio?>.value(value: _audioLabStudio),
        Provider<LibraryQueryRepository?>.value(value: _repository),
        Provider<LibrarySearchRepository?>.value(value: _searchRepository),
        Provider<ArtworkAssignmentService?>.value(
          value: _artworkAssignmentService,
        ),
        Provider<ArtworkCropService?>.value(value: _artworkCropService),
        Provider<AlbumProfileEditingService?>.value(
          value: _albumProfileEditingService,
        ),
        Provider<AlbumEditionTrackOrderingService?>.value(
          value: _albumEditionTrackOrderingService,
        ),
        Provider<SongSinglePresentationService?>.value(
          value: _singlePresentationService,
        ),
        Provider<AlbumEditionDiscLabelRepository?>.value(
          value: _discLabelRepository,
        ),
        Provider<AlbumEditionManagementService?>.value(
          value: _albumEditionManagementService,
        ),
        Provider<LibraryOrganizationService?>.value(
          value: _libraryOrganizationService,
        ),
        Provider<ListeningArtistAttribution?>.value(
          value: _libraryArtistAttribution,
        ),
        Provider<ArtistCreationService?>.value(value: _artistCreationService),
        Provider<ArtistProfileEditingService?>.value(
          value: _artistProfileEditingService,
        ),
        Provider<ArtistRetirementService?>.value(
          value: _artistRetirementService,
        ),
        Provider<ArtistMergeService?>.value(value: _artistMergeService),
        Provider<SongBlockService?>.value(value: _songBlockService),
        Provider<SongArtistCreditRepository?>.value(
          value: _songArtistCreditRepository,
        ),
        Provider<TrackProfileEditingService?>.value(
          value: _trackProfileEditingService,
        ),
        Provider<OnlineLookupConsent?>.value(
          value: _SettingsOnlineLookupConsent(
            _metadataIntelligenceSettingsController,
          ),
        ),
        Provider<MetadataProvider?>.value(
          value:
              _metadataIntelligenceSettingsController
                  .onlineMetadataLookupEnabled
              ? _metadataProvider
              : null,
        ),
        Provider<ExternalMetadataApplicationService?>.value(
          value: _externalMetadataApplicationService,
        ),
        Provider<ExternalMetadataProposalService?>.value(
          value: _externalMetadataProposalService,
        ),
        Provider<ArtworkFilePicker>.value(
          value: const FilePickerArtworkFilePicker(),
        ),
      ],
      child: widget.child,
    );
  }

  @override
  void dispose() {
    _metadataIntelligenceSettingsController.removeListener(
      _handleMetadataIntelligenceSettingsChanged,
    );
    _metadataIntelligenceSettingsController.dispose();
    _profileTitleStyles.dispose();
    _musicBrainzTransport?.close();

    if (_ownsDatabase) {
      unawaited(_database.close());
    }

    super.dispose();
  }
}

/// Exposes the settings' online lookup consent without exposing the
/// settings controller itself, which is a ChangeNotifier.
class _SettingsOnlineLookupConsent implements OnlineLookupConsent {
  const _SettingsOnlineLookupConsent(this._settings);

  final OnlineLookupConsent _settings;

  @override
  bool get isOnlineLookupAccepted => _settings.isOnlineLookupAccepted;

  @override
  Future<void> acceptOnlineLookup() => _settings.acceptOnlineLookup();
}
