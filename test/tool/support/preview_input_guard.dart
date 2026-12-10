// CHART-ADMIN PHASE 2 (owner-authorised 2026-12-10), security: the owner's
// permanent rule is never to unpack application-data archives and never to
// open, read or copy shared_prefs, auth tokens, credentials or session
// records. The read-only test tools that take a file from outside the repo
// (correction previews, migration rehearsal, duplicate preflight) refuse
// such inputs here, before anything is opened.
//
// Pure: it looks at the path only; it never opens the file.

/// Why an input was refused. The message names the rule, never any
/// content.
class PreviewInputRefused implements Exception {
  const PreviewInputRefused(this.path, this.rule);

  final String path;
  final String rule;

  @override
  String toString() => 'Refused input $path: $rule';
}

/// What a tool input is for.
enum PreviewInputKind {
  /// A SQLite listening-database copy (.db, .sqlite, .sqlite3).
  database,

  /// A JSON file this project wrote itself (for example the saved,
  /// non-secret Moments rule starts).
  json,

  /// A folder the tool writes into.
  outputFolder,
}

abstract final class PreviewInputGuard {
  static const _archiveSuffixes = [
    '.tar',
    '.tgz',
    '.tar.gz',
    '.gz',
    '.zip',
    '.7z',
    '.rar',
    '.bz2',
    '.xz',
    '.ab',
    '.apk',
    '.aab',
  ];

  static const _secretSuffixes = [
    '.env',
    '.pem',
    '.key',
    '.jks',
    '.keystore',
    '.p12',
    '.pfx',
    '.preferences_pb',
    '.xml',
  ];

  /// Folder names whose contents are app preferences or secrets.
  static const _forbiddenFolders = {
    'shared_prefs',
    'datastore',
    'app_data',
    'no_backup',
    'credentials',
  };

  /// Words that mark auth, credential or session records in a file name.
  static final _secretName = RegExp(
    r'(auth|credential|token|secret|cookie|password|keystore|session|'
    r'sharedpreferences|flutter_secure_storage|supabase)',
    caseSensitive: false,
  );

  /// Returns [path] when it may be used as [kind]; throws
  /// [PreviewInputRefused] otherwise. A path inside a `phone_backups`
  /// folder is refused unless it is exactly one of [permittedBackupCopies]
  /// (and a database).
  static String check(
    String path, {
    required PreviewInputKind kind,
    Iterable<String> permittedBackupCopies = const [],
  }) {
    final normal = _normal(path);
    if (normal.isEmpty) throw PreviewInputRefused(path, 'no path given');
    final segments = normal.split('/').where((s) => s.isNotEmpty).toList();
    final name = segments.isEmpty ? '' : segments.last;

    for (final suffix in _archiveSuffixes) {
      if (name.endsWith(suffix)) {
        throw PreviewInputRefused(path, 'an archive is never unpacked or read');
      }
    }
    final folders = kind == PreviewInputKind.outputFolder
        ? segments
        : segments.take(segments.length - 1);
    for (final folder in folders) {
      if (_forbiddenFolders.contains(folder)) {
        throw PreviewInputRefused(
          path,
          'app preferences, datastore or app-data trees are never read',
        );
      }
      for (final suffix in _archiveSuffixes) {
        if (folder.endsWith(suffix)) {
          throw PreviewInputRefused(path, 'inside an archive');
        }
      }
    }
    if (kind != PreviewInputKind.outputFolder) {
      for (final suffix in _secretSuffixes) {
        if (name.endsWith(suffix)) {
          throw PreviewInputRefused(
            path,
            'preference, key or credential files are never read',
          );
        }
      }
      if (_secretName.hasMatch(name)) {
        throw PreviewInputRefused(
          path,
          'auth, credential or session records are never read',
        );
      }
    }
    switch (kind) {
      case PreviewInputKind.database:
        if (!(name.endsWith('.db') ||
            name.endsWith('.sqlite') ||
            name.endsWith('.sqlite3'))) {
          throw PreviewInputRefused(path, 'not a database copy');
        }
      case PreviewInputKind.json:
        if (!name.endsWith('.json')) {
          throw PreviewInputRefused(path, 'not a JSON file');
        }
      case PreviewInputKind.outputFolder:
        break;
    }
    if (segments.contains('phone_backups')) {
      final permitted = {for (final p in permittedBackupCopies) _normal(p)}
        ..remove('');
      if (kind != PreviewInputKind.database || !permitted.contains(normal)) {
        throw PreviewInputRefused(
          path,
          'phone_backups is read only through an explicitly permitted '
          'database copy',
        );
      }
    }
    return path;
  }

  /// Lower case, forward slashes, no `.` or `..` segments.
  static String _normal(String path) {
    final parts = <String>[];
    for (final part in path.trim().replaceAll(r'\', '/').split('/')) {
      if (part.isEmpty || part == '.') continue;
      if (part == '..') {
        if (parts.isNotEmpty) parts.removeLast();
        continue;
      }
      parts.add(part.toLowerCase());
    }
    return parts.join('/');
  }
}
