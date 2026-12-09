/// Stage 2 restore-order guard: while a signed-in install has not yet read
/// the cloud's stored Moments once (the first `moment_event` catch-up on a
/// server with moment_records_v1), milestone records are not recorded, so
/// a recount from partly synced plays never stores a different record
/// before the original arrives. Held only for the length of that sync
/// pass; a pass that fails releases it, and the next pass holds again.
class MomentRecordsHold {
  MomentRecordsHold();

  /// The app's one hold, shared by sync and Charts.
  static final MomentRecordsHold shared = MomentRecordsHold();

  var _holds = 0;

  bool get held => _holds > 0;

  void hold() => _holds++;

  void release() {
    if (_holds > 0) _holds--;
  }
}
