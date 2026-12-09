// ignore_for_file: prefer_initializing_formals

import 'dart:developer' as developer;

import 'package:flutter/foundation.dart';

import '../../../analytics/domain/repositories/qualified_play_repository.dart';
import '../../../charts/application/services/this_week_chart_service.dart';
import '../../../charts/domain/entities/chart_snapshot.dart';
import '../../../charts/domain/models/chart_type.dart';
import '../../../charts/domain/models/chart_week.dart';
import '../../../charts/domain/services/chart_week_resolver.dart';

/// The Songs chart week in progress, for This Week's Top 10
/// (EXPR-1.5-ACCEPTANCE item 8). Built in memory, never stored.
@immutable
class CurrentChartWeek {
  const CurrentChartWeek({
    required this.week,
    this.snapshot,
    this.previousWeekHadListening = true,
  });

  /// The week in progress: Sunday 00:00 local to the next Sunday, as the
  /// app's [ChartWeekResolver] decides.
  final ChartWeek week;

  /// The provisional weekly-streams chart so far (not finalized); null
  /// when it could not be built.
  final ChartSnapshot? snapshot;

  /// Whether anything qualified in the previous week. When nothing did,
  /// there is no previous chart and every song this week is new or back,
  /// so movement is defined even though no previous week is stored.
  /// Assumed true when unknown.
  final bool previousWeekHadListening;
}

/// Reads the week in progress through the existing provisional chart
/// ([ThisWeekChartService], the same ranking and eligibility as a
/// finalized week: week streams, then the most recent play, then id).
///
/// Read-only: it never finalizes, stores or publishes anything, so it
/// never makes a Moment or a chart week. Never throws: a failed build
/// leaves [CurrentChartWeek.snapshot] null.
class CurrentChartWeekReader {
  const CurrentChartWeekReader({
    required ThisWeekChartService thisWeek,
    required QualifiedPlayRepository qualifiedPlays,
    required DateTime Function() nowLocal,
    ChartWeekResolver weekResolver = const ChartWeekResolver(),
  }) : _thisWeek = thisWeek,
       _qualifiedPlays = qualifiedPlays,
       _nowLocal = nowLocal,
       _weekResolver = weekResolver;

  final ThisWeekChartService _thisWeek;
  final QualifiedPlayRepository _qualifiedPlays;
  final DateTime Function() _nowLocal;
  final ChartWeekResolver _weekResolver;

  Future<CurrentChartWeek> read() async {
    final reference = _nowLocal();
    final week = _weekResolver.resolve(reference);
    final previous = _weekResolver.resolve(
      DateTime(reference.year, reference.month, reference.day - 7, 12),
    );
    final built = _build(reference);
    final hadListening = _hadListening(previous);
    return CurrentChartWeek(
      week: week,
      snapshot: await built,
      previousWeekHadListening: await hadListening,
    );
  }

  Future<ChartSnapshot?> _build(DateTime reference) async {
    try {
      return (await _thisWeek.load(
        chartType: ChartType.songs,
        referenceLocal: reference,
      )).snapshot;
    } catch (error, stackTrace) {
      _log('the week in progress', error, stackTrace);
      return null;
    }
  }

  Future<bool> _hadListening(ChartWeek week) async {
    try {
      return (await _qualifiedPlays.getAll(
        qualifiedAtOrAfter: week.startUtc,
        qualifiedBefore: week.endUtc,
      )).isNotEmpty;
    } catch (error, stackTrace) {
      _log("the previous week's listening", error, stackTrace);
      return true;
    }
  }

  static void _log(String what, Object error, StackTrace stackTrace) {
    developer.log(
      "This Week's Top 10 could not read $what (${error.runtimeType})",
      name: 'sonus.homecoming',
      level: 900,
      error: error,
      stackTrace: stackTrace,
    );
  }
}
