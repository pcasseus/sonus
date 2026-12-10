// Chart Administration (owner-authorised 2026-12-10): a play repository
// may also give every qualified play, counted or not. Optional, so test
// doubles and older sources keep working unchanged.

import '../entities/qualified_play.dart';

/// Every qualified play, counted or not. A qualification correction
/// changes what counts as a stream, never the time that was listened, so
/// listening time is read from these.
abstract interface class AllQualifiedPlays {
  Future<List<QualifiedPlay>> getAllQualified({
    DateTime? qualifiedAtOrAfter,
    DateTime? qualifiedBefore,
  });
}
