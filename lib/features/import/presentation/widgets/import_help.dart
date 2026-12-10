import 'package:flutter/material.dart';

import '../../../../core/design/sonus_theme.dart';
import '../../../../core/design/widgets/sonus_info_sheet.dart';

/// The supplementary instructions of the import screens, opened from their
/// information buttons instead of filling the pages (EXPR-1.5-ACCEPTANCE
/// items 14 and 39). Errors, warnings, validation messages and import
/// results never move here.
abstract final class ImportHelp {
  static const String _supportedFiles =
      'Only MP3 files are supported right now.';

  /// The Imports page: how importing works.
  static const List<SonusInfoSection> workflow = [
    SonusInfoSection(
      title: 'Two ways to import',
      body:
          'Import one MP3 from anywhere on your device, or import an '
          'organized music folder of artists and albums.',
    ),
    SonusInfoSection(
      title: 'What Sonus reads',
      body:
          "Sonus reads each song's embedded metadata when available. "
          'Anything missing is filled in from the file and folder names.',
    ),
    SonusInfoSection(
      title: 'Import Review',
      body:
          "Songs Sonus couldn't identify confidently wait in Import Review "
          'with the reasons, and so do files that might be different '
          'recordings.',
    ),
    SonusInfoSection(
      title: 'Saved music folders',
      body:
          'A folder you import is saved, so you can scan it again for new '
          'music.',
    ),
    SonusInfoSection(title: 'Supported files', body: _supportedFiles),
  ];

  /// The folder import card: the structure folders must follow.
  static const List<SonusInfoSection> folderStructure = [
    SonusInfoSection(
      body: 'Folder imports must follow this structure:',
      child: ImportFolderStructureDiagram(),
    ),
    SonusInfoSection(
      title: 'Rules',
      body:
          'Artist folders may contain only album folders, and album '
          'folders may contain only MP3 files.',
    ),
    SonusInfoSection(title: 'Supported files', body: _supportedFiles),
  ];

  /// The saved folders section of the Imports page.
  static const List<SonusInfoSection> savedFolders = [
    SonusInfoSection(
      body:
          'Scan these folders again to add new music and detect files that '
          'are no longer available.',
    ),
  ];

  /// The review page: how reviewing works.
  static const List<SonusInfoSection> metadataReview = [
    SonusInfoSection(
      title: 'How to review',
      body:
          'Browse unresolved songs with Previous and Next. Correct anything '
          'that needs attention, then save when this song has been '
          'reviewed.',
    ),
    SonusInfoSection(
      title: 'Why a song is here',
      body:
          'Each song lists its reasons: details that are missing, such as an '
          'unknown album or a track number, or details Sonus guessed from '
          'the file or folder name.',
    ),
    SonusInfoSection(
      title: 'Corrections made elsewhere',
      body:
          'A song you correct in Track Studio or Release Studio leaves this '
          'list by itself once nothing is left to check. Missing details '
          'count as soon as they are filled in; guessed details once you '
          'have set them yourself.',
    ),
  ];
}

/// The Artist / Album / song folder structure, drawn with folder and file
/// icons rather than box-drawing characters, and read to screen readers as
/// one sentence.
class ImportFolderStructureDiagram extends StatelessWidget {
  const ImportFolderStructureDiagram({super.key});

  static const List<(int, IconData, String)> _rows = [
    (0, Icons.folder_outlined, 'Music Folder'),
    (1, Icons.folder_outlined, 'Artist'),
    (2, Icons.folder_outlined, 'Album'),
    (3, Icons.audio_file_outlined, '01 - Song.mp3'),
    (3, Icons.audio_file_outlined, '02 - Song.mp3'),
  ];

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = SonusTheme.of(context).colors;

    return Semantics(
      container: true,
      label:
          'Music Folder, containing Artist folders, each containing Album '
          'folders of MP3 files such as 01 - Song.mp3.',
      excludeSemantics: true,
      child: Container(
        key: const ValueKey<String>('import-folder-structure-diagram'),
        width: double.infinity,
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: theme.colorScheme.surfaceContainerHighest,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: colors.divider),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            for (final (depth, icon, name) in _rows)
              Padding(
                padding: EdgeInsets.only(left: depth * 18.0, top: 3, bottom: 3),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Icon(icon, size: 20, color: colors.textSecondary),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        name,
                        style: theme.textTheme.bodyMedium?.copyWith(
                          color: colors.textPrimary,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
          ],
        ),
      ),
    );
  }
}
