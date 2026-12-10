/// The Sonus visual themes.
///
/// The first nine are the historical themes; their keys are permanent and
/// users' choices keep pointing at them even when their designs are
/// modernized (App Update 1.5 Expression, TH-04). New themes are added at
/// the end.
///
/// [storageKey] is the persisted identity of a theme. It must never change
/// once released, because saved preferences, and later backups and cloud
/// sync, refer to it.
enum SonusThemeId {
  concreteSpray('concrete_spray', 'Concrete & Spray'),
  kickflip('kickflip', 'Kickflip'),
  afterHours('after_hours', 'After Hours'),
  y2kReplay('y2k_replay', 'Y2K Replay'),
  neonMixtape('neon_mixtape', 'Neon Mixtape'),
  haze2017('haze_2017', '2017 Haze'),
  monochrome('monochrome', 'Monochrome'),
  daylight('daylight', 'Daylight'),
  evergreen('evergreen', 'Evergreen'),

  /// The Sonus core identity (App Update 1.5 Expression, BR-01).
  sonusSignal('sonus_signal', 'Sonus Signal'),

  // The new Expression launch themes (B3 S4, B3-D3).
  newsprintNight('newsprint_night', 'Newsprint Night'),
  voltage('voltage', 'Voltage'),
  dusk('dusk', 'Dusk'),
  tapeDeck('tape_deck', 'Tape Deck');

  const SonusThemeId(this.storageKey, this.label);

  final String storageKey;
  final String label;

  /// The theme used when a stored value is missing or unreadable, and for
  /// installations that existed before App Update 1.5. Unchanged, so no
  /// existing user's theme moves.
  static const SonusThemeId defaultTheme = concreteSpray;

  /// The theme a brand-new installation starts with (TH-07). Chosen once,
  /// from the persisted install marker; never applied to an existing
  /// installation.
  static const SonusThemeId newInstallTheme = sonusSignal;

  /// The theme stored under [key], or null for an unknown or missing key.
  static SonusThemeId? fromStorageKey(Object? key) {
    for (final id in values) {
      if (id.storageKey == key) {
        return id;
      }
    }

    return null;
  }
}
