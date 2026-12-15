import 'package:flutter/material.dart';

import '../../../../../core/design/widgets/sonus_state_view.dart';
import '../../../../../core/lyrics/auto_lyrics/auto_lyrics_service.dart';
import '../../../../../core/lyrics/auto_lyrics/auto_lyrics_status.dart';
import 'auto_lyrics_wording.dart';

/// What the Lyrics page shows for a song without lyrics while AutoLyrics
/// is on (AL5 §3.2, with §7.4).
enum AutoLyricsEmptyKind {
  generating,
  waiting,
  withheld,
  instrumental,
  failed;

  /// Null where the ordinary "No lyrics available" applies: no status, or
  /// a generated result the listener has since removed.
  static AutoLyricsEmptyKind? of(
    AutoLyricsStatus? status, {
    required bool running,
  }) {
    if (status == null) return null;
    if (running) return generating;
    return switch (status.state) {
      AutoLyricsState.none || AutoLyricsState.pending => waiting,
      AutoLyricsState.withheld => withheld,
      AutoLyricsState.skippedInstrumental => instrumental,
      AutoLyricsState.failed => failed,
      AutoLyricsState.generated => null,
    };
  }
}

/// The actions the states offer; a null callback hides its button.
class AutoLyricsEmptyActions {
  const AutoLyricsEmptyActions({
    this.cancel,
    this.generateNow,
    this.tryAgain,
    this.addLyrics,
    this.importFromFile,
  });

  final VoidCallback? cancel;
  final VoidCallback? generateNow;
  final VoidCallback? tryAgain;
  final VoidCallback? addLyrics;
  final VoidCallback? importFromFile;
}

class AutoLyricsEmptyState extends StatelessWidget {
  const AutoLyricsEmptyState({
    super.key,
    required this.kind,
    required this.status,
    required this.modelReady,
    required this.actions,
    this.requestWait,
    this.existingOnRequest = false,
  });

  final AutoLyricsEmptyKind kind;
  final AutoLyricsStatus status;

  /// Whether the lyrics model is downloaded: a waiting song says it is not.
  final bool modelReady;
  final AutoLyricsEmptyActions actions;

  /// The listener asked for this waiting song ("Generate now"); why it has
  /// not started yet. It offers Cancel only.
  final AutoLyricsRequestWait? requestWait;

  /// A waiting song from the existing library, which is not included: it
  /// is made only when the listener asks.
  final bool existingOnRequest;

  String get _waitingMessage {
    if (!modelReady) return AutoLyricsWording.reasonModelMissing;
    return switch (requestWait) {
      AutoLyricsRequestWait.playback => AutoLyricsWording.waitingForPlayback,
      AutoLyricsRequestWait.otherSong => AutoLyricsWording.waitingForOtherSong,
      AutoLyricsRequestWait.rest => AutoLyricsWording.waitingForRest,
      AutoLyricsRequestWait.starting => AutoLyricsWording.waitingStarting,
      null =>
        existingOnRequest
            ? AutoLyricsWording.waitingExisting
            : AutoLyricsWording.waitingMessage,
    };
  }

  @override
  Widget build(BuildContext context) {
    final (icon, title, message) = switch (kind) {
      AutoLyricsEmptyKind.generating => (
        Icons.auto_awesome,
        AutoLyricsWording.generatingTitle,
        AutoLyricsWording.generatingMessage,
      ),
      AutoLyricsEmptyKind.waiting => (
        Icons.schedule,
        AutoLyricsWording.waitingTitle,
        _waitingMessage,
      ),
      AutoLyricsEmptyKind.withheld => (
        Icons.lyrics_outlined,
        AutoLyricsWording.withheldTitle,
        AutoLyricsWording.withheldMessage,
      ),
      AutoLyricsEmptyKind.instrumental => (
        Icons.lyrics_outlined,
        AutoLyricsWording.instrumentalTitle,
        null,
      ),
      AutoLyricsEmptyKind.failed => (
        Icons.error_outline_rounded,
        AutoLyricsWording.failedTitle,
        AutoLyricsWording.failureReason(status),
      ),
    };
    final buttons = <Widget?>[
      ...switch (kind) {
        AutoLyricsEmptyKind.generating => [
          _button('cancel', AutoLyricsWording.cancel, actions.cancel),
        ],
        AutoLyricsEmptyKind.waiting => [
          _button(
            'generate-now',
            AutoLyricsWording.generateNow,
            modelReady && requestWait == null ? actions.generateNow : null,
            primary: true,
          ),
          _button('cancel', AutoLyricsWording.cancel, actions.cancel),
        ],
        AutoLyricsEmptyKind.withheld => [
          _button(
            'add',
            AutoLyricsWording.addLyrics,
            actions.addLyrics,
            primary: true,
          ),
          _button(
            'import',
            AutoLyricsWording.importFromFile,
            actions.importFromFile,
          ),
        ],
        AutoLyricsEmptyKind.instrumental => [
          _button('add', AutoLyricsWording.addLyrics, actions.addLyrics),
        ],
        AutoLyricsEmptyKind.failed => [
          _button(
            'try-again',
            AutoLyricsWording.tryAgain,
            status.canRetryOnRequest ? actions.tryAgain : null,
            primary: true,
          ),
          _button('add', AutoLyricsWording.addLyrics, actions.addLyrics),
        ],
      },
    ].whereType<Widget>().toList();

    return SonusStateView(
      key: ValueKey<String>('lyrics-auto-${kind.name}'),
      icon: icon,
      title: title,
      message: message,
      isError: kind == AutoLyricsEmptyKind.failed,
      action: buttons.isEmpty
          ? null
          : Wrap(
              alignment: WrapAlignment.center,
              spacing: 8,
              runSpacing: 8,
              children: buttons,
            ),
    );
  }

  static Widget? _button(
    String id,
    String label,
    VoidCallback? onPressed, {
    bool primary = false,
  }) {
    if (onPressed == null) return null;
    final key = ValueKey<String>('lyrics-auto-$id');
    const size = Size(48, 48);
    return primary
        ? FilledButton.tonal(
            key: key,
            style: FilledButton.styleFrom(minimumSize: size),
            onPressed: onPressed,
            child: Text(label),
          )
        : TextButton(
            key: key,
            style: TextButton.styleFrom(minimumSize: size),
            onPressed: onPressed,
            child: Text(label),
          );
  }
}
