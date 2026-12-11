/// The Sonus Moments publishers (SN-45). Sonus Daily and PulsePop report the
/// same verified chart facts in different voices; Sonus Base (App Update
/// 1.6) writes only its own statistics, records and forecast stories, so no
/// event is ever told twice by two accounts.
enum MomentPublisher {
  /// Polished, informative, factual.
  sonusDaily('Sonus Daily', '@sonusdaily'),

  /// Energetic and conversational, still exact.
  pulsePop('PulsePop', '@pulsepop'),

  /// App Update 1.6: statistics, records, chart battles and forecasts.
  /// Every number from finalized charts, published forecasts or counted
  /// listening; every prediction labelled as one.
  sonusBase('Sonus Base', '@sonusbase');

  const MomentPublisher(this.label, this.handle);

  /// The publishers that tell recorded chart events, from the approved
  /// headline catalog. Sonus Base writes its own posts instead.
  static const List<MomentPublisher> chartDesks = [sonusDaily, pulsePop];

  final String label;
  final String handle;
}
