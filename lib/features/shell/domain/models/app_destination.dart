/// The app's destinations. The enum names are permanent (page storage keys
/// and requests from features use them); the order is the order of the
/// original tab strip.
///
/// App Update 1.5 Expression, B4 (NV-01, NV-02): four of them are primary,
/// shown by the floating dock and reached by a sideways swipe; the others
/// open from More as pushed pages with a back control.
///
/// App Update 1.7 (N1, D1): Settings is never a dock destination; the
/// header opens it as a pushed page. It stays in this enum because the
/// names are permanent keys.
enum AppDestination {
  home('Home'),
  hot100('Sonus 100'),
  insights('Insights'),
  tracks('Tracks'),
  library('Library'),
  playlists('Playlists'),
  settings('Settings');

  const AppDestination(this.label);

  final String label;

  /// The four primary destinations, in dock and swipe order (NV-02).
  static const List<AppDestination> primary = [home, hot100, library, insights];

  /// The destinations More opens, in its order.
  static const List<AppDestination> secondary = [tracks, playlists, settings];

  /// Whether the dock shows this destination and a swipe reaches it.
  bool get isPrimary => primary.contains(this);

  /// Its position among [primary], or -1 for a destination More opens.
  int get primaryIndex => primary.indexOf(this);
}
