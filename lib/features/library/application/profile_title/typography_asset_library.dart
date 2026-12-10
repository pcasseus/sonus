import 'dart:async';
import 'dart:math' as math;

import 'package:crypto/crypto.dart' as crypto;
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import '../../../../core/typography/sfnt_font_reader.dart';
import '../../domain/profile_title/typography_asset.dart';

/// Where imported fonts and wordmarks are kept: their rows and their
/// content-addressed files. Never the artwork store, never synced.
abstract interface class TypographyAssetStore {
  Future<List<TypographyAsset>> loadAll();

  /// The file's bytes, or null when it is missing or no longer matches its
  /// recorded size and hash (the style then falls back).
  Future<Uint8List?> readFile(TypographyAsset asset);

  /// Stores [bytes] as [fileName] (content addressed). Writing a file that
  /// is already there with the same content changes nothing.
  Future<void> writeFile(String fileName, Uint8List bytes);

  Future<void> insert(TypographyAsset asset);

  /// Removes [asset]'s row, and its file when [deleteFile].
  Future<void> delete(TypographyAsset asset, {required bool deleteFile});
}

/// Registers a font's bytes under a family name for this app process.
typedef TypographyFontRegistrar =
    Future<void> Function(String family, Uint8List bytes);

/// Flutter's runtime loader. A font cannot be unloaded again, so each file
/// is registered at most once per process, under a name taken from its
/// content.
Future<void> registerFontWithFontLoader(String family, Uint8List bytes) {
  final loader = FontLoader(family)
    ..addFont(Future<ByteData>.value(ByteData.sublistView(bytes)));
  return loader.load();
}

/// Whether an asset's file is ready to draw.
enum TypographyAssetStatus {
  /// Not read yet, or being read and (for a font) registered.
  loading,

  /// Read, checked against its hash and (for a font) registered.
  ready,

  /// No row, or its file is missing, damaged or (for a font) failed to
  /// load: titles using it fall back.
  unavailable,
}

/// The imported fonts and wordmarks: their rows, loaded once, and their
/// files, read when first needed (fonts in use are registered at start).
/// Notifies listeners when an asset is added or removed and when a file
/// becomes ready, so titles redraw.
class TypographyAssetLibrary extends ChangeNotifier {
  TypographyAssetLibrary(
    this._store, {
    this.registerFont = registerFontWithFontLoader,
    DateTime Function()? now,
    String Function()? newId,
  }) : _now = now ?? DateTime.now,
       _newId = newId ?? _randomId;

  /// A library over [store] whose rows are known at once (tests and
  /// previews): no load step.
  TypographyAssetLibrary.inMemory(
    InMemoryTypographyAssetStore store, {
    this.registerFont = registerFontWithFontLoader,
  }) : _store = store,
       _now = DateTime.now,
       _newId = _randomId {
    for (final asset in store.rows.values) {
      _assets[asset.id] = asset;
    }
    _loaded = true;
  }

  final TypographyAssetStore _store;

  /// How a font's bytes are registered (Flutter's FontLoader in the app).
  final TypographyFontRegistrar registerFont;
  final DateTime Function() _now;
  final String Function() _newId;

  final Map<String, TypographyAsset> _assets = {};
  final Map<String, Future<void>> _preparing = {};
  final Map<String, TypographyAssetStatus> _status = {};
  final Map<String, Uint8List> _wordmarkBytes = {};
  final Map<String, SfntFontInfo> _fontInfo = {};

  /// Families registered in this process, by content (a font cannot be
  /// unloaded, so it is never registered twice).
  static final Set<String> _registeredFamilies = {};

  bool _loaded = false;
  bool _disposed = false;

  bool get isLoaded => _loaded;

  /// The family name an imported font with [sha256] draws under.
  static String fontFamilyFor(String sha256) =>
      'SonusImportedFont_${sha256.substring(0, 16)}';

  /// Every asset, fonts first, each kind oldest first.
  List<TypographyAsset> get assets {
    final all = _assets.values.toList()
      ..sort((a, b) {
        final kind = a.kind.index.compareTo(b.kind.index);
        return kind != 0 ? kind : a.createdAt.compareTo(b.createdAt);
      });
    return List.unmodifiable(all);
  }

  TypographyAsset? asset(String? id) => id == null ? null : _assets[id];

  /// Loads the rows (once).
  Future<void> load() async {
    if (_loaded) return;
    for (final asset in await _store.loadAll()) {
      _assets[asset.id] = asset;
    }
    _loaded = true;
    _notify();
  }

  /// How [id] stands now. Asking starts reading its file if needed.
  TypographyAssetStatus status(String id) {
    if (!_assets.containsKey(id)) {
      return _loaded
          ? TypographyAssetStatus.unavailable
          : TypographyAssetStatus.loading;
    }
    final known = _status[id];
    if (known != null) return known;
    unawaited(prepare(id));
    return _status[id] ?? TypographyAssetStatus.loading;
  }

  /// The family to draw imported font [id] with, once it is registered;
  /// null until then or when it is unavailable.
  ///
  /// Decided by [id]'s row, never by the family alone: a removed font's
  /// family stays registered with Flutter until the app restarts, but with
  /// its row gone nothing draws or offers it again.
  String? fontFamily(String id) {
    final asset = _assets[id];
    if (asset == null || !asset.isFont) return null;
    return status(id) == TypographyAssetStatus.ready
        ? fontFamilyFor(asset.sha256)
        : null;
  }

  /// What imported font [id] draws, once it is ready.
  SfntFontInfo? fontInfo(String id) =>
      status(id) == TypographyAssetStatus.ready ? _fontInfo[id] : null;

  /// Wordmark [id]'s PNG bytes, once read and checked.
  Uint8List? wordmarkBytes(String id) =>
      status(id) == TypographyAssetStatus.ready ? _wordmarkBytes[id] : null;

  /// Reads (and for a font registers) [id]'s file; completes when it is
  /// ready or known to be unavailable. Nothing for an id with no row.
  Future<void> prepare(String id) {
    final asset = _assets[id];
    if (asset == null) return Future<void>.value();
    return _preparing[id] ??= _prepare(id, asset);
  }

  Future<void> _prepare(String id, TypographyAsset asset) async {
    _status[id] = TypographyAssetStatus.loading;
    var status = TypographyAssetStatus.unavailable;
    SfntFontInfo? info;
    Uint8List? wordmark;
    try {
      final bytes = await _store.readFile(asset);
      if (bytes != null) {
        if (asset.isFont) {
          info = readSfntFont(bytes);
          await _register(asset.sha256, bytes);
        } else {
          wordmark = bytes;
        }
        status = TypographyAssetStatus.ready;
      }
    } on Object {
      status = TypographyAssetStatus.unavailable;
    }
    // Removed while it was being read: nothing of it is kept.
    if (!identical(_assets[id], asset)) return;
    if (info != null) _fontInfo[id] = info;
    if (wordmark != null) _wordmarkBytes[id] = wordmark;
    _status[id] = status;
    _notify();
  }

  Future<void> _register(String sha256, Uint8List bytes) async {
    final family = fontFamilyFor(sha256);
    if (_registeredFamilies.contains(family)) return;
    await registerFont(family, bytes);
    _registeredFamilies.add(family);
  }

  /// Registers an imported font's bytes before it is accepted, proving
  /// that it really loads. Throws when it does not.
  Future<void> registerForCheck(String sha256, Uint8List bytes) =>
      _register(sha256, bytes);

  /// Adds a font the listener confirmed at [confirmedAt]. The same file
  /// imported again returns the asset already here.
  Future<TypographyAsset> addFont({
    required Uint8List bytes,
    required String extension,
    required SfntFontInfo info,
    required DateTime confirmedAt,
  }) async {
    final sha = _sha256(bytes);
    for (final existing in _assets.values) {
      if (existing.isFont && existing.sha256 == sha) return existing;
    }
    final asset = TypographyAsset(
      id: _newId(),
      kind: TypographyAssetKind.font,
      fileName: TypographyAsset.fileNameFor(sha, extension),
      sha256: sha,
      byteSize: bytes.length,
      familyName: info.familyName,
      fullName: info.fullName,
      permissionConfirmedAt: confirmedAt.toUtc(),
      createdAt: _now().toUtc(),
    );
    await _store.writeFile(asset.fileName, bytes);
    await _store.insert(asset);
    await _register(sha, bytes);
    _assets[asset.id] = asset;
    _fontInfo[asset.id] = info;
    _status[asset.id] = TypographyAssetStatus.ready;
    _preparing[asset.id] = Future<void>.value();
    _notify();
    return asset;
  }

  /// Adds a wordmark for exactly [title], confirmed at [confirmedAt]. The
  /// same picture for the same title returns the asset already here.
  Future<TypographyAsset> addWordmark({
    required Uint8List bytes,
    required int width,
    required int height,
    required String title,
    required DateTime confirmedAt,
  }) async {
    final sha = _sha256(bytes);
    for (final existing in _assets.values) {
      if (existing.isWordmark &&
          existing.sha256 == sha &&
          existing.titleSnapshot == title) {
        return existing;
      }
    }
    final asset = TypographyAsset(
      id: _newId(),
      kind: TypographyAssetKind.wordmark,
      fileName: TypographyAsset.fileNameFor(sha, 'png'),
      sha256: sha,
      byteSize: bytes.length,
      pixelWidth: width,
      pixelHeight: height,
      titleSnapshot: title,
      permissionConfirmedAt: confirmedAt.toUtc(),
      createdAt: _now().toUtc(),
    );
    await _store.writeFile(asset.fileName, bytes);
    await _store.insert(asset);
    _assets[asset.id] = asset;
    _wordmarkBytes[asset.id] = bytes;
    _status[asset.id] = TypographyAssetStatus.ready;
    _preparing[asset.id] = Future<void>.value();
    _notify();
    return asset;
  }

  /// Removes [id] at the listener's request: its row, and its file when no
  /// other asset shares it. Never called automatically.
  ///
  /// A font's family stays registered with Flutter until the app restarts
  /// (it cannot be unloaded), but everything here is decided by the row:
  /// from now on the font is not listed, not drawn and not described.
  /// Importing the same file again adds a new row and draws it again.
  Future<void> remove(String id) async {
    final asset = _assets[id];
    if (asset == null) return;
    final shared = _assets.values.any(
      (other) => other.id != id && other.fileName == asset.fileName,
    );
    await _store.delete(asset, deleteFile: !shared);
    _assets.remove(id);
    _status.remove(id);
    _preparing.remove(id);
    _wordmarkBytes.remove(id);
    _fontInfo.remove(id);
    _notify();
  }

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }

  static String _sha256(Uint8List bytes) =>
      crypto.sha256.convert(bytes).toString();

  static final math.Random _random = math.Random.secure();

  static String _randomId() {
    final bytes = List<int>.generate(16, (_) => _random.nextInt(256));
    return bytes.map((b) => b.toRadixString(16).padLeft(2, '0')).join();
  }
}

/// Typography assets kept in memory only (tests and previews).
class InMemoryTypographyAssetStore implements TypographyAssetStore {
  InMemoryTypographyAssetStore({
    Iterable<TypographyAsset> assets = const [],
    Map<String, Uint8List> files = const {},
  }) : rows = {for (final asset in assets) asset.id: asset},
       files = Map.of(files);

  final Map<String, TypographyAsset> rows;

  /// File bytes by file name.
  final Map<String, Uint8List> files;

  @override
  Future<List<TypographyAsset>> loadAll() async => rows.values.toList();

  @override
  Future<Uint8List?> readFile(TypographyAsset asset) async {
    final bytes = files[asset.fileName];
    if (bytes == null ||
        bytes.length != asset.byteSize ||
        crypto.sha256.convert(bytes).toString() != asset.sha256) {
      return null;
    }
    return bytes;
  }

  @override
  Future<void> writeFile(String fileName, Uint8List bytes) async {
    files.putIfAbsent(fileName, () => bytes);
  }

  @override
  Future<void> insert(TypographyAsset asset) async => rows[asset.id] = asset;

  @override
  Future<void> delete(TypographyAsset asset, {required bool deleteFile}) async {
    rows.remove(asset.id);
    if (deleteFile) files.remove(asset.fileName);
  }
}
