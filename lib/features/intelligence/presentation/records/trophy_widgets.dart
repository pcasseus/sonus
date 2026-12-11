import 'dart:io';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../../../core/design/sonus_theme.dart';
import '../../../../core/design/widgets/sonus_decorations.dart';
import '../../../charts/presentation/controllers/charts_controller.dart';
import '../../domain/records/records_ledger.dart';
import 'trophy_catalog.dart';
import 'trophy_painters.dart';

/// The picture of a record's holder: a song's or album's cover, an
/// artist's portrait. Null when there is none.
typedef RecordArtworkLookup =
    String? Function(RecordSubject subject, String id);

/// The artwork Moments shows for the same song, release or artist (a
/// Single's own cover where chosen, the edition's cover, the portrait).
RecordArtworkLookup recordArtworkOf(BuildContext context) {
  final lookups = context.read<ChartsController?>()?.momentLookups;
  if (lookups == null) return (_, _) => null;
  return (subject, id) => switch (subject) {
    RecordSubject.song => lookups.currentSongCover(id) ?? lookups.songCover(id),
    RecordSubject.album =>
      lookups.currentReleaseCover(id) ?? lookups.releaseCover(id),
    RecordSubject.artist => lookups.artistPortrait(id),
  };
}

/// A holder's artwork, decoded near its size, or a quiet stand-in: an
/// artist's initials, a note or disc for songs and releases.
class RecordArtwork extends StatelessWidget {
  const RecordArtwork({
    super.key,
    required this.path,
    required this.subject,
    required this.name,
    required this.size,
    this.circular = true,
  });

  final String? path;
  final RecordSubject subject;
  final String name;
  final double size;
  final bool circular;

  @override
  Widget build(BuildContext context) {
    final fallback = _Fallback(subject: subject, name: name, size: size);
    final trimmed = path?.trim();
    final Widget image = trimmed == null || trimmed.isEmpty
        ? fallback
        : Image.file(
            File(trimmed),
            width: size,
            height: size,
            fit: BoxFit.cover,
            cacheWidth: (size * MediaQuery.devicePixelRatioOf(context)).round(),
            gaplessPlayback: true,
            excludeFromSemantics: true,
            errorBuilder: (_, _, _) => fallback,
          );
    return SizedBox.square(
      dimension: size,
      child: circular
          ? ClipOval(child: image)
          : ClipRRect(
              borderRadius: BorderRadius.circular(size * 0.06),
              child: image,
            ),
    );
  }
}

class _Fallback extends StatelessWidget {
  const _Fallback({
    required this.subject,
    required this.name,
    required this.size,
  });

  final RecordSubject subject;
  final String name;
  final double size;

  @override
  Widget build(BuildContext context) {
    if (subject != RecordSubject.artist) {
      return SonusArtworkPlaceholder(
        icon: subject == RecordSubject.album
            ? Icons.album_rounded
            : Icons.music_note_rounded,
        iconSize: size * 0.45,
      );
    }
    final colors = SonusTheme.of(context).colors;
    return DecoratedBox(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [colors.artworkPlaceholder, colors.accentPrimary],
        ),
      ),
      child: Center(
        child: Text(
          initialsOf(name),
          textScaler: TextScaler.noScaling,
          style: TextStyle(
            color: colors.onArtworkPlaceholder,
            fontWeight: FontWeight.w900,
            fontSize: size * 0.36,
            letterSpacing: 0.5,
          ),
        ),
      ),
    );
  }
}

/// "Madison Beer" → "MB"; one word → its first letter.
String initialsOf(String name) {
  final words = name
      .split(RegExp(r'\s+'))
      .where((w) => w.isNotEmpty && RegExp(r'[A-Za-z0-9]').hasMatch(w[0]))
      .toList();
  if (words.isEmpty) return name.isEmpty ? '?' : name.characters.first;
  final letters = words.length == 1
      ? words.first.characters.first
      : '${words.first.characters.first}${words.last.characters.first}';
  return letters.toUpperCase();
}

/// One award object of [width], with the record holder's artwork set
/// into it. [ghost] draws an award no one holds yet: dim and colourless.
class TrophyObject extends StatelessWidget {
  const TrophyObject({
    super.key,
    required this.record,
    required this.artwork,
    required this.width,
    this.ghost = false,
  });

  final LedgerRecord record;
  final RecordArtworkLookup artwork;
  final double width;
  final bool ghost;

  @override
  Widget build(BuildContext context) {
    final type = record.type;
    final form = type.form;
    final size = Size(width, width * TrophyGeometry.aspect);
    final geometry = TrophyGeometry.of(form);
    final art = geometry.artworkRect(size);
    final holder = record.holders.isEmpty ? null : record.holders.first;
    final colors = SonusTheme.of(context).colors;
    Widget object = SizedBox.fromSize(
      size: size,
      child: CustomPaint(
        painter: TrophyBackPainter(
          form: form,
          crystalTint: colors.accentPrimary,
        ),
        foregroundPainter: TrophyFrontPainter(form: form),
        child: Stack(
          children: [
            if (holder != null && !ghost)
              Positioned.fromRect(
                rect: art,
                child: RecordArtwork(
                  path: artwork(type.subject, holder.id),
                  subject: type.subject,
                  name: holder.name,
                  size: art.width,
                  circular: geometry.circular,
                ),
              ),
            if (record.holders.length > 1 && !ghost)
              Positioned(
                left: art.right - art.width * 0.30,
                top: art.bottom - art.width * 0.30,
                child: _TieBadge(count: record.holders.length, size: art.width),
              ),
          ],
        ),
      ),
    );
    if (ghost) {
      object = Opacity(
        opacity: 0.32,
        child: ColorFiltered(
          colorFilter: const ColorFilter.matrix([
            0.2126, 0.7152, 0.0722, 0, 0, //
            0.2126, 0.7152, 0.0722, 0, 0, //
            0.2126, 0.7152, 0.0722, 0, 0, //
            0, 0, 0, 1, 0, //
          ]),
          child: object,
        ),
      );
    }
    return RepaintBoundary(child: object);
  }
}

/// "+3": more holders share this award than its picture shows.
class _TieBadge extends StatelessWidget {
  const _TieBadge({required this.count, required this.size});

  final int count;
  final double size;

  @override
  Widget build(BuildContext context) {
    final extent = size * 0.42;
    return Container(
      constraints: BoxConstraints(minWidth: extent, minHeight: extent),
      padding: EdgeInsets.symmetric(horizontal: extent * 0.14),
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: TrophyMetals.plateInk,
        borderRadius: BorderRadius.circular(extent),
        border: Border.all(color: const Color(0xFFE2B84E), width: 1.2),
      ),
      child: Text(
        '+${count - 1}',
        textScaler: TextScaler.noScaling,
        style: TextStyle(
          color: const Color(0xFFFFE9A0),
          fontWeight: FontWeight.w900,
          fontSize: extent * 0.42,
        ),
      ),
    );
  }
}

/// The engraved brass nameplate on the shelf's front, under an award.
class TrophyNameplate extends StatelessWidget {
  const TrophyNameplate({super.key, required this.record});

  final LedgerRecord record;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final line = TrophyHolderLine.of(record);
    final unset = record.value == null;
    return DecoratedBox(
      decoration: BoxDecoration(
        gradient: const LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: TrophyMetals.plate,
        ),
        borderRadius: BorderRadius.circular(3),
        border: Border.all(color: const Color(0xFF8E6E2E)),
        boxShadow: const [
          BoxShadow(
            color: Color(0x66000000),
            blurRadius: 3,
            offset: Offset(0, 1.5),
          ),
        ],
      ),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(8, 7, 8, 8),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              engravedTitle(record.type).toUpperCase(),
              textAlign: TextAlign.center,
              maxLines: 3,
              overflow: TextOverflow.ellipsis,
              style: text.labelSmall?.copyWith(
                color: TrophyMetals.plateInkSoft,
                fontWeight: FontWeight.w900,
                letterSpacing: 0.9,
                height: 1.15,
              ),
            ),
            const SizedBox(height: 4),
            Text(
              line.primary,
              textAlign: TextAlign.center,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: text.bodyMedium?.copyWith(
                color: TrophyMetals.plateInk,
                fontWeight: FontWeight.w800,
                height: 1.15,
              ),
            ),
            if (line.secondary case final secondary?)
              Text(
                secondary,
                textAlign: TextAlign.center,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: text.bodySmall?.copyWith(
                  color: TrophyMetals.plateInkSoft,
                  fontWeight: FontWeight.w600,
                ),
              ),
            const SizedBox(height: 4),
            Text(
              trophyValueLine(record).toUpperCase(),
              textAlign: TextAlign.center,
              maxLines: 2,
              style: text.labelLarge?.copyWith(
                color: unset
                    ? TrophyMetals.plateInkSoft
                    : TrophyMetals.plateInk,
                fontWeight: FontWeight.w900,
                letterSpacing: 0.6,
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// What a screen reader hears for an award.
String trophySemantics(LedgerRecord record) {
  final line = TrophyHolderLine.of(record);
  if (record.value == null) return '${record.type.title}. Not set yet.';
  final holder = line.secondary == null
      ? line.primary
      : '${line.primary}, by ${line.secondary}';
  return '${record.type.title}. $holder. ${trophyValueLine(record)}.';
}

/// One exhibit: the award on the shelf and its nameplate, selectable as
/// one. The case lamp brightens over it when pointed at, focused or
/// pressed; the award settles a little when pressed (not with reduced
/// motion). An award no one holds yet is shown but cannot be opened.
class TrophyExhibit extends StatefulWidget {
  const TrophyExhibit({
    super.key,
    required this.record,
    required this.artwork,
    required this.objectWidth,
    required this.onOpen,
  });

  final LedgerRecord record;
  final RecordArtworkLookup artwork;
  final double objectWidth;
  final VoidCallback onOpen;

  /// Space above each award for the lamp's light.
  static const double headroom = 14;

  /// Between the shelf's front edge and the nameplate.
  static const double plateGap = 10;

  @override
  State<TrophyExhibit> createState() => _TrophyExhibitState();
}

class _TrophyExhibitState extends State<TrophyExhibit> {
  bool _hovered = false;
  bool _pressed = false;
  bool _focused = false;

  @override
  Widget build(BuildContext context) {
    final tokens = SonusTheme.of(context);
    final colors = tokens.colors;
    final motion = tokens.motion;
    final record = widget.record;
    final unset = record.value == null;
    final width = widget.objectWidth;
    final lit = _pressed ? 1.0 : (_hovered || _focused ? 0.7 : 0.0);

    final content = Column(
      children: [
        SizedBox(
          height: TrophyExhibit.headroom + width * TrophyGeometry.aspect,
          child: Stack(
            alignment: Alignment.bottomCenter,
            children: [
              Positioned.fill(
                child: TweenAnimationBuilder<double>(
                  tween: Tween(end: lit),
                  duration: motion.short,
                  builder: (_, value, _) => CustomPaint(
                    painter: TrophySpotlightPainter(intensity: value),
                  ),
                ),
              ),
              AnimatedScale(
                scale: _pressed && !motion.reduced ? 0.965 : 1,
                duration: motion.short,
                curve: motion.curve,
                alignment: Alignment.bottomCenter,
                child: TrophyObject(
                  record: record,
                  artwork: widget.artwork,
                  width: width,
                  ghost: unset,
                ),
              ),
            ],
          ),
        ),
        const SizedBox(
          height: TrophyShelfPainter.topDepth * 0.65 + TrophyExhibit.plateGap,
        ),
        Expanded(
          child: Align(
            alignment: Alignment.topCenter,
            child: TrophyNameplate(record: record),
          ),
        ),
        const SizedBox(height: 10),
      ],
    );

    if (unset) {
      return Semantics(
        key: ValueKey<String>('trophy-${record.type.name}'),
        label: trophySemantics(record),
        excludeSemantics: true,
        child: content,
      );
    }
    final radius = BorderRadius.circular(tokens.metrics.cardRadius * 0.6);
    return Semantics(
      button: true,
      label: '${trophySemantics(record)} Opens the record.',
      child: Material(
        type: MaterialType.transparency,
        child: InkWell(
          key: ValueKey<String>('trophy-${record.type.name}'),
          onTap: widget.onOpen,
          onHover: (v) => setState(() => _hovered = v),
          onHighlightChanged: (v) => setState(() => _pressed = v),
          onFocusChange: (v) => setState(() => _focused = v),
          borderRadius: radius,
          hoverColor: Colors.white.withValues(alpha: 0.04),
          highlightColor: Colors.white.withValues(alpha: 0.06),
          splashColor: colors.accentPrimary.withValues(alpha: 0.16),
          focusColor: colors.focus.withValues(alpha: 0.12),
          child: DecoratedBox(
            position: DecorationPosition.foreground,
            decoration: BoxDecoration(
              borderRadius: radius,
              border: _focused
                  ? Border.all(color: colors.focus, width: 2)
                  : null,
            ),
            child: ExcludeSemantics(child: content),
          ),
        ),
      ),
    );
  }
}
