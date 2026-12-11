// ignore_for_file: prefer_initializing_formals

import 'package:flutter/foundation.dart';

import '../../../../core/identity/entity_id.dart';
import '../../../intelligence/application/library_intelligence_service.dart';
import '../../data/living/sqlite_playlist_intelligence_store.dart';
import '../../domain/living/living_playlist.dart';
import '../../domain/living/living_playlist_evaluator.dart';
import '../../domain/living/living_playlist_rules.dart';
import '../../domain/living/sonus_collections.dart';
import '../../domain/presentation/playlist_sleeve_style.dart';

typedef LivingPlaylistClock = DateTime Function();

/// Sonus App Update 1.6: the listener's Living Playlists, the Made by Sonus
/// collections, hand exclusions and vinyl sleeve styles.
///
/// Membership is worked out on demand and remembered per snapshot of the
/// listening data, rules and exclusions: a rebuild, a scroll or opening a
/// playlist again never works it out twice, and nothing is written while
/// music plays.
class LivingPlaylistService extends ChangeNotifier {
  LivingPlaylistService({
    required PlaylistIntelligenceStore store,
    required LibraryIntelligenceService intelligence,
    String Function()? newId,
    LivingPlaylistClock? now,
  }) : _store = store,
       _intelligence = intelligence,
       _newId = newId ?? _defaultId,
       _now = now ?? DateTime.now {
    _intelligence.addListener(_onDataChanged);
  }

  static String _defaultId() =>
      '${LivingPlaylist.idPrefix}${EntityId.playlist().substring('playlist_'.length)}';

  final PlaylistIntelligenceStore _store;
  final LibraryIntelligenceService _intelligence;
  final String Function() _newId;
  final LivingPlaylistClock _now;

  List<LivingPlaylist> _living = const [];
  Map<String, Set<String>> _exclusions = const {};
  Map<String, PlaylistSleeveStyle> _styles = const {};
  bool _loaded = false;
  Future<void>? _loading;
  final Map<String, _Memo> _memo = {};

  LibraryIntelligenceService get intelligence => _intelligence;
  bool get isLoaded => _loaded;
  List<LivingPlaylist> get livingPlaylists => _living;

  LivingPlaylist? livingPlaylist(String id) {
    for (final p in _living) {
      if (p.id == id) return p;
    }
    return null;
  }

  PlaylistSleeveStyle styleFor(String playlistKey) =>
      _styles[playlistKey] ?? PlaylistSleeveStyle.standard;

  Set<String> exclusionsFor(String playlistKey) =>
      _exclusions[playlistKey] ?? const {};

  Future<void> load() => _loading ??= _read().whenComplete(() {
    _loading = null;
  });

  Future<void> _read() async {
    _living = await _store.livingPlaylists();
    _exclusions = await _store.exclusions();
    _styles = await _store.sleeveStyles();
    _loaded = true;
    _memo.clear();
    notifyListeners();
  }

  /// The rules behind [playlistKey]: a Living Playlist's or a collection's.
  LivingPlaylistRules? rulesFor(String playlistKey) =>
      livingPlaylist(playlistKey)?.rules ??
      SonusCollection.byKey(playlistKey)?.rules;

  /// The songs of a Living Playlist or Made by Sonus collection right now.
  Future<LivingPlaylistEvaluation> evaluate(String playlistKey) async {
    if (!_loaded) await load();
    final rules = rulesFor(playlistKey);
    if (rules == null) return LivingPlaylistEvaluation.empty;
    final snapshot = await _intelligence.snapshot();
    final exclusions = exclusionsFor(playlistKey);
    final memo = _memo[playlistKey];
    if (memo != null &&
        identical(memo.snapshot, snapshot) &&
        memo.rules == rules &&
        setEquals(memo.exclusions, exclusions)) {
      return memo.evaluation;
    }
    final evaluation = LivingPlaylistEvaluator.evaluate(
      rules: rules,
      snapshot: snapshot,
      exclusions: exclusions,
    );
    _memo[playlistKey] = _Memo(snapshot, rules, {...exclusions}, evaluation);
    return evaluation;
  }

  /// A preview while rules are being edited (not remembered).
  Future<LivingPlaylistEvaluation> preview(
    LivingPlaylistRules rules, {
    Set<String> exclusions = const {},
  }) async => LivingPlaylistEvaluator.evaluate(
    rules: rules,
    snapshot: await _intelligence.snapshot(),
    exclusions: exclusions,
  );

  Future<LivingPlaylist> create({
    required String name,
    required LivingPlaylistRules rules,
  }) async {
    final trimmed = _validName(name);
    final now = _now().toUtc();
    final playlist = LivingPlaylist(
      id: _newId(),
      name: trimmed,
      rules: rules,
      createdAt: now,
      updatedAt: now,
    );
    await _store.saveLivingPlaylist(playlist);
    await _read();
    return playlist;
  }

  /// Changes the name or rules of a Living Playlist; its identity, sleeve
  /// and exclusions stay.
  Future<LivingPlaylist> update(
    String id, {
    String? name,
    LivingPlaylistRules? rules,
  }) async {
    final current = livingPlaylist(id);
    if (current == null) throw StateError('No Living Playlist $id.');
    final next = current.copyWith(
      name: name == null ? null : _validName(name),
      rules: rules,
      updatedAt: _now().toUtc(),
    );
    if (next.name == current.name && next.rules == current.rules) {
      return current;
    }
    await _store.saveLivingPlaylist(next);
    await _read();
    return next;
  }

  Future<void> delete(String id) async {
    await _store.deleteLivingPlaylist(id);
    await _read();
  }

  Future<void> exclude(String playlistKey, String songId) async {
    await _store.exclude(playlistKey, songId, _now());
    await _read();
  }

  Future<void> include(String playlistKey, String songId) async {
    await _store.include(playlistKey, songId);
    await _read();
  }

  Future<void> saveStyle(String playlistKey, PlaylistSleeveStyle style) async {
    if (style.isStandard) {
      await _store.removeSleeveStyle(playlistKey);
    } else {
      await _store.saveSleeveStyle(playlistKey, style, _now());
    }
    await _read();
  }

  /// A manual playlist was deleted: its sleeve goes with it.
  Future<void> forgetPlaylist(String playlistKey) async {
    if (!_styles.containsKey(playlistKey)) return;
    await _store.removeSleeveStyle(playlistKey);
    await _read();
  }

  void _onDataChanged() {
    _memo.clear();
    notifyListeners();
  }

  static String _validName(String name) {
    final trimmed = name.trim();
    if (trimmed.isEmpty) {
      throw ArgumentError.value(name, 'name', 'A playlist needs a name.');
    }
    return trimmed;
  }

  @override
  void dispose() {
    _intelligence.removeListener(_onDataChanged);
    super.dispose();
  }
}

class _Memo {
  _Memo(this.snapshot, this.rules, this.exclusions, this.evaluation);

  final LibraryIntelligenceSnapshot snapshot;
  final LivingPlaylistRules rules;
  final Set<String> exclusions;
  final LivingPlaylistEvaluation evaluation;
}
