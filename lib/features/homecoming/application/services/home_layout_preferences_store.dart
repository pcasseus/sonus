// ignore_for_file: prefer_initializing_formals

import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../models/home_layout.dart';

typedef HomeLayoutGetString = Future<String?> Function(String key);
typedef HomeLayoutSetString = Future<void> Function(String key, String value);

/// What was read, with anything that had to fall back.
@immutable
class HomeLayoutStoreSnapshot {
  const HomeLayoutStoreSnapshot({required this.layout, required this.issues});

  final HomeLayout layout;

  /// Unreadable or unsupported stored content. Empty when the stored
  /// document was valid (or absent).
  final List<String> issues;
}

/// Device-local storage of the Home layout (D11) in SharedPreferences.
///
/// One versioned JSON document under [key]:
/// `{"version":1,"order":["continue_listening",...],"hidden":[...]}`.
/// Section ids are stable, so a later backup or sync contract can take the
/// document unchanged. Nothing here touches SQLite, backups or sync.
class HomeLayoutPreferencesStore {
  HomeLayoutPreferencesStore({SharedPreferencesAsync? preferences})
    : _preferences = preferences;

  @visibleForTesting
  HomeLayoutPreferencesStore.forTesting({
    required HomeLayoutGetString getString,
    required HomeLayoutSetString setString,
  }) : _preferences = null,
       _getStringOverride = getString,
       _setStringOverride = setString;

  static const String key = 'home.layout';
  static const int version = 1;

  SharedPreferencesAsync? _preferences;
  HomeLayoutGetString? _getStringOverride;
  HomeLayoutSetString? _setStringOverride;

  // Created on first use, so constructing the store never touches the
  // platform plugin.
  SharedPreferencesAsync get _platform =>
      _preferences ??= SharedPreferencesAsync();

  Future<String?> _getString(String key) =>
      (_getStringOverride ?? _platform.getString)(key);

  Future<void> _setString(String key, String value) =>
      (_setStringOverride ?? _platform.setString)(key, value);

  /// Reads the layout. Absent, corrupt or unsupported content gives the
  /// default layout (unsupported content is reported, never overwritten
  /// here); unknown section ids are ignored and missing ones restored.
  /// Storage failures are thrown to the caller.
  Future<HomeLayoutStoreSnapshot> load() async => decode(await _getString(key));

  /// Writes [layout].
  Future<void> save(HomeLayout layout) =>
      _setString(key, jsonEncode(encode(layout)));

  @visibleForTesting
  static Map<String, Object?> encode(HomeLayout layout) => {
    'version': version,
    'order': [for (final section in layout.order) section.storageId],
    'hidden': [
      for (final section in layout.order)
        if (layout.hidden.contains(section)) section.storageId,
    ],
  };

  @visibleForTesting
  static HomeLayoutStoreSnapshot decode(String? stored) {
    if (stored == null) {
      return HomeLayoutStoreSnapshot(
        layout: HomeLayout.defaults,
        issues: const [],
      );
    }

    final issues = <String>[];
    Object? json;
    try {
      json = jsonDecode(stored);
    } on FormatException {
      json = null;
    }
    if (json is! Map<String, Object?>) {
      return HomeLayoutStoreSnapshot(
        layout: HomeLayout.defaults,
        issues: const ['layout: unreadable'],
      );
    }

    final storedVersion = json['version'];
    if (storedVersion != version) {
      return HomeLayoutStoreSnapshot(
        layout: HomeLayout.defaults,
        issues: ['layout: unsupported version $storedVersion'],
      );
    }

    List<HomeSectionId> sections(String field) {
      final value = json as Map<String, Object?>;
      final raw = value[field];
      if (raw == null) return const [];
      if (raw is! List) {
        issues.add('$field: not a list');
        return const [];
      }
      final result = <HomeSectionId>[];
      for (final id in raw) {
        final section = HomeSectionId.fromStorageId(id);
        if (section == null) {
          issues.add('$field: unknown section $id');
        } else {
          result.add(section);
        }
      }
      return result;
    }

    final order = sections('order');
    final hidden = sections('hidden');
    return HomeLayoutStoreSnapshot(
      layout: HomeLayout(
        order: order.isEmpty ? HomeLayout.defaultOrder : order,
        hidden: hidden,
      ),
      issues: List.unmodifiable(issues),
    );
  }
}
