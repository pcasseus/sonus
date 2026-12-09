import 'package:flutter/foundation.dart';

import '../../../../core/typography/typography_files.dart';

/// What an imported typography file is.
enum TypographyAssetKind {
  /// A TTF/OTF font, drawing any title.
  font('font'),

  /// A transparent PNG lettering one exact title.
  wordmark('wordmark');

  const TypographyAssetKind(this.storageName);
  final String storageName;

  static TypographyAssetKind? fromStorage(Object? name) {
    for (final value in values) {
      if (value.storageName == name) return value;
    }
    return null;
  }
}

/// A font or wordmark the listener imported for Profile Title Typography,
/// and confirmed they may use. Kept on this device and in local backups
/// only: never uploaded, never an artwork asset, never synced.
///
/// The file is content addressed: `<sha256>.<ttf|otf|png>` in the
/// typography folder, so the same file is stored once however often it is
/// imported or restored.
@immutable
class TypographyAsset {
  const TypographyAsset({
    required this.id,
    required this.kind,
    required this.fileName,
    required this.sha256,
    required this.byteSize,
    required this.permissionConfirmedAt,
    required this.createdAt,
    this.familyName,
    this.fullName,
    this.pixelWidth,
    this.pixelHeight,
    this.titleSnapshot = '',
  });

  final String id;
  final TypographyAssetKind kind;

  /// `<sha256>.<ext>`, relative to the typography folder.
  final String fileName;
  final String sha256;
  final int byteSize;

  /// A font's family and full name, as read from its `name` table.
  final String? familyName;
  final String? fullName;

  /// A wordmark's size in pixels.
  final int? pixelWidth;
  final int? pixelHeight;

  /// A wordmark's exact title: it is drawn only while the title is this.
  /// Empty for a font.
  final String titleSnapshot;

  /// When the listener confirmed they may use this file.
  final DateTime permissionConfirmedAt;
  final DateTime createdAt;

  bool get isFont => kind == TypographyAssetKind.font;
  bool get isWordmark => kind == TypographyAssetKind.wordmark;

  /// The name shown for a font: its full name, else its family.
  String get displayName => fullName ?? familyName ?? fileName;

  /// A wordmark's width over its height.
  double get aspectRatio =>
      (pixelWidth ?? 1) / ((pixelHeight ?? 1) == 0 ? 1 : pixelHeight!);

  /// The only file names a typography asset may have.
  static final RegExp fileNamePattern = typographyFileNamePattern;

  /// The content-addressed file name for [sha256] with [extension]
  /// (`ttf`, `otf` or `png`).
  static String fileNameFor(String sha256, String extension) =>
      '$sha256.$extension';

  Map<String, Object?> toRow() => {
    'id': id,
    'kind': kind.storageName,
    'file_name': fileName,
    'sha256': sha256,
    'byte_size': byteSize,
    'family_name': familyName,
    'full_name': fullName,
    'pixel_width': pixelWidth,
    'pixel_height': pixelHeight,
    'title_snapshot': titleSnapshot,
    'permission_confirmed_at': permissionConfirmedAt.toUtc().toIso8601String(),
    'created_at': createdAt.toUtc().toIso8601String(),
  };

  /// Reads a stored row; null for a row that is not a usable asset (an
  /// unknown kind, an unsafe file name, unreadable dates).
  static TypographyAsset? fromRow(Map<String, Object?> row) {
    final kind = TypographyAssetKind.fromStorage(row['kind']);
    final id = row['id'];
    final fileName = row['file_name'];
    final sha = row['sha256'];
    final size = row['byte_size'];
    final confirmed = DateTime.tryParse('${row['permission_confirmed_at']}');
    final created = DateTime.tryParse('${row['created_at']}');
    if (kind == null ||
        id is! String ||
        fileName is! String ||
        !fileNamePattern.hasMatch(fileName) ||
        sha is! String ||
        !fileName.startsWith(sha) ||
        size is! int ||
        confirmed == null ||
        created == null) {
      return null;
    }
    final title = row['title_snapshot'];
    return TypographyAsset(
      id: id,
      kind: kind,
      fileName: fileName,
      sha256: sha,
      byteSize: size,
      familyName: row['family_name'] as String?,
      fullName: row['full_name'] as String?,
      pixelWidth: row['pixel_width'] as int?,
      pixelHeight: row['pixel_height'] as int?,
      titleSnapshot: title is String ? title : '',
      permissionConfirmedAt: confirmed.toUtc(),
      createdAt: created.toUtc(),
    );
  }

  @override
  bool operator ==(Object other) =>
      other is TypographyAsset &&
      other.id == id &&
      other.kind == kind &&
      other.fileName == fileName &&
      other.sha256 == sha256 &&
      other.byteSize == byteSize &&
      other.familyName == familyName &&
      other.fullName == fullName &&
      other.pixelWidth == pixelWidth &&
      other.pixelHeight == pixelHeight &&
      other.titleSnapshot == titleSnapshot &&
      other.permissionConfirmedAt == permissionConfirmedAt &&
      other.createdAt == createdAt;

  @override
  int get hashCode => Object.hash(
    id,
    kind,
    fileName,
    sha256,
    byteSize,
    familyName,
    fullName,
    pixelWidth,
    pixelHeight,
    titleSnapshot,
    permissionConfirmedAt,
    createdAt,
  );
}
