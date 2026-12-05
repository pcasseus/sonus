import 'dart:async';
import 'dart:developer' as developer;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../../home/presentation/pages/home_page.dart';
import '../pages/homecoming_page.dart';

/// Which Home the Home tab shows (App Update 1.4 Phase 4, reversible
/// integration). The original Home is the production default.
enum HomeVariant {
  original('original'),
  livingMagazine('living_magazine');

  const HomeVariant(this.storageId);

  /// Stored in the preview preference; never rename.
  final String storageId;

  static HomeVariant fromStorageId(Object? id) => values.firstWhere(
    (variant) => variant.storageId == id,
    orElse: () => HomeVariant.original,
  );
}

/// The Home preview exists in debug and profile builds only. An ordinary
/// release build (`kReleaseMode`) never offers it, never reads or writes its
/// preference, and always shows the original Home, whatever is defined at
/// build time.
const bool homePreviewAvailable = !kReleaseMode;

/// Where the preview choice is kept.
abstract interface class HomeVariantStore {
  Future<String?> read();
  Future<void> write(String storageId);
}

/// Device-local preference (debug / profile builds only).
class PreferencesHomeVariantStore implements HomeVariantStore {
  PreferencesHomeVariantStore([SharedPreferencesAsync? preferences])
    : _preferences = preferences;

  static const String key = 'preview.home_variant';

  SharedPreferencesAsync? _preferences;
  SharedPreferencesAsync get _platform =>
      _preferences ??= SharedPreferencesAsync();

  @override
  Future<String?> read() => _platform.getString(key);

  @override
  Future<void> write(String storageId) => _platform.setString(key, storageId);
}

/// The current Home variant. Unavailable (release builds): always
/// [HomeVariant.original]; no store is created, read or written.
class HomeVariantController extends ChangeNotifier {
  HomeVariantController({
    bool available = homePreviewAvailable,
    HomeVariantStore Function()? store,
  }) : isAvailable = available,
       _store = available ? (store ?? PreferencesHomeVariantStore.new)() : null;

  /// Whether the preview may be offered at all.
  final bool isAvailable;

  final HomeVariantStore? _store;
  HomeVariant _variant = HomeVariant.original;
  bool _disposed = false;

  HomeVariant get variant => isAvailable ? _variant : HomeVariant.original;

  /// Reads the stored choice (available builds only).
  Future<void> load() async {
    final store = _store;
    if (store == null) return;
    try {
      final stored = HomeVariant.fromStorageId(await store.read());
      if (_disposed || stored == _variant) return;
      _variant = stored;
      notifyListeners();
    } catch (error, stackTrace) {
      developer.log(
        'Could not read the Home preview choice',
        name: 'sonus.homecoming',
        error: error,
        stackTrace: stackTrace,
      );
    }
  }

  /// Chooses a Home (available builds only; otherwise ignored).
  Future<void> select(HomeVariant variant) async {
    final store = _store;
    if (store == null || variant == _variant) return;
    _variant = variant;
    notifyListeners();
    try {
      await store.write(variant.storageId);
    } catch (error, stackTrace) {
      developer.log(
        'Could not store the Home preview choice',
        name: 'sonus.homecoming',
        error: error,
        stackTrace: stackTrace,
      );
    }
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }
}

/// Provides the [HomeVariantController] (mounted at the app root).
class HomeVariantScope extends StatefulWidget {
  const HomeVariantScope({
    super.key,
    required this.child,
    this.available = homePreviewAvailable,
    this.store,
  });

  final Widget child;

  /// Tests only: whether this build offers the preview.
  final bool available;

  /// Tests only: where the choice is kept.
  final HomeVariantStore Function()? store;

  @override
  State<HomeVariantScope> createState() => _HomeVariantScopeState();
}

class _HomeVariantScopeState extends State<HomeVariantScope> {
  late final HomeVariantController _controller = HomeVariantController(
    available: widget.available,
    store: widget.store,
  );

  @override
  void initState() {
    super.initState();
    unawaited(_controller.load());
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) =>
      ChangeNotifierProvider<HomeVariantController>.value(
        value: _controller,
        child: widget.child,
      );
}

/// The Home tab's page: the original Home unless an available preview
/// chose the Living Magazine.
class HomeDestination extends StatelessWidget {
  const HomeDestination({super.key, this.original, this.livingMagazine});

  /// Tests only: replaces the original Home.
  final Widget? original;

  /// Tests only: replaces the Living Magazine.
  final Widget? livingMagazine;

  static HomeVariant variantOf(BuildContext context) {
    // A compile-time constant: release builds always show the original.
    if (!homePreviewAvailable) return HomeVariant.original;
    try {
      return context.watch<HomeVariantController?>()?.variant ??
          HomeVariant.original;
    } on ProviderNotFoundException {
      return HomeVariant.original;
    }
  }

  @override
  Widget build(BuildContext context) => switch (variantOf(context)) {
    HomeVariant.original => original ?? const HomePage(),
    HomeVariant.livingMagazine => livingMagazine ?? const HomecomingPage(),
  };
}
