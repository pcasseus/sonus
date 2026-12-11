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

/// One award object of [width], with one holder's artwork set into it.
/// [ghost] draws an award no one holds yet: dim and colourless.
class TrophyObject extends StatelessWidget {
  const TrophyObject({
    super.key,
    required this.form,
    required this.subject,
    required this.artwork,
    required this.width,
    this.holder,
    this.ghost = false,
  });

  final TrophyForm form;
  final RecordSubject subject;
  final RecordArtworkLookup artwork;
  final double width;

  /// Whose award this is; null for one no one holds yet.
  final TrophyHolder? holder;
  final bool ghost;

  @override
  Widget build(BuildContext context) {
    final size = Size(width, width * TrophyGeometry.aspect);
    final geometry = TrophyGeometry.of(form);
    final art = geometry.artworkRect(size);
    final holder = this.holder;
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
                  key: ValueKey<String>('trophy-art-${holder.id}'),
                  path: artwork(subject, holder.id),
                  subject: subject,
                  name: holder.name,
                  size: art.width,
                  circular: geometry.circular,
                ),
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

/// Who an award belongs to.
class TrophyHolder {
  const TrophyHolder({required this.id, required this.name, this.subtitle});

  factory TrophyHolder.of(LedgerHolder holder) =>
      TrophyHolder(id: holder.id, name: holder.name, subtitle: holder.subtitle);

  final String id;
  final String name;

  /// A song's or album's artist.
  final String? subtitle;
}

BoxDecoration _brass({double radius = 3}) => BoxDecoration(
  gradient: const LinearGradient(
    begin: Alignment.topCenter,
    end: Alignment.bottomCenter,
    colors: TrophyMetals.plate,
  ),
  borderRadius: BorderRadius.circular(radius),
  border: Border.all(color: TrophyMetals.plateEdge, width: 0.8),
  boxShadow: const [
    BoxShadow(
      color: Color(0x73000000),
      blurRadius: 2.5,
      offset: Offset(0, 1.5),
    ),
  ],
);

/// The engraved brass plaque on the shelf's apron: the record, who holds
/// it, its value, in that order of weight.
class TrophyNameplate extends StatelessWidget {
  const TrophyNameplate({super.key, required this.record});

  final LedgerRecord record;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final plaque = PlaqueText.of(record);
    final unset = record.value == null;
    return DecoratedBox(
      decoration: _brass(),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(8, 6, 8, 7),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              plaque.category.toUpperCase(),
              textAlign: TextAlign.center,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: text.labelSmall?.copyWith(
                color: TrophyMetals.plateInkSoft,
                fontWeight: FontWeight.w800,
                fontSize: 10.5,
                letterSpacing: 0.9,
                height: 1.15,
              ),
            ),
            const SizedBox(height: 3),
            Text(
              plaque.holders,
              textAlign: TextAlign.center,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: text.bodySmall?.copyWith(
                color: TrophyMetals.plateInk,
                fontWeight: FontWeight.w800,
                fontSize: 13,
                height: 1.15,
              ),
            ),
            if (plaque.byline case final byline?)
              Text(
                byline,
                textAlign: TextAlign.center,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: text.labelSmall?.copyWith(
                  color: TrophyMetals.plateInkSoft,
                  fontWeight: FontWeight.w600,
                ),
              ),
            const SizedBox(height: 3),
            Text(
              plaque.value.toUpperCase(),
              textAlign: TextAlign.center,
              maxLines: 2,
              style: text.labelMedium?.copyWith(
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

/// The small brass tag under one award of a shared record: whose it is.
class TrophyHolderTag extends StatelessWidget {
  const TrophyHolderTag({super.key, required this.holder});

  final TrophyHolder holder;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return DecoratedBox(
      decoration: _brass(radius: 2),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Text(
              holder.name,
              textAlign: TextAlign.center,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: text.labelMedium?.copyWith(
                color: TrophyMetals.plateInk,
                fontWeight: FontWeight.w800,
                height: 1.15,
              ),
            ),
            if (holder.subtitle case final subtitle?)
              Text(
                subtitle,
                textAlign: TextAlign.center,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: text.labelSmall?.copyWith(
                  color: TrophyMetals.plateInkSoft,
                  fontWeight: FontWeight.w600,
                ),
              ),
          ],
        ),
      ),
    );
  }
}

/// What a screen reader hears for a record's display.
String trophySemantics(LedgerRecord record) {
  final plaque = PlaqueText.of(record);
  if (record.value == null) return '${record.type.title}. Not set yet.';
  final holder = plaque.byline == null
      ? plaque.holders
      : '${plaque.holders}, by ${plaque.byline}';
  return '${record.type.title}. $holder. ${plaque.value}.';
}

/// What a screen reader hears for one holder's award on a shared record.
String sharedAwardSemantics(LedgerRecord record, TrophyHolder holder) {
  final by = holder.subtitle == null ? '' : ', by ${holder.subtitle}';
  return '${record.type.title}, shared. ${holder.name}$by. '
      '${PlaqueText.of(record).value}. Opens the record.';
}

/// Something in the case that can be selected: the lamp over it brightens
/// when it is pointed at, focused or pressed, and it settles a little when
/// pressed (not with reduced motion). Without [onTap] it is only read.
class TrophyPressable extends StatefulWidget {
  const TrophyPressable({
    super.key,
    required this.label,
    required this.onTap,
    required this.builder,
  });

  final String label;
  final VoidCallback? onTap;

  /// Builds the content for how lit it is (0 to 1) and whether pressed.
  final Widget Function(BuildContext context, double lit, bool pressed) builder;

  @override
  State<TrophyPressable> createState() => _TrophyPressableState();
}

class _TrophyPressableState extends State<TrophyPressable> {
  bool _hovered = false;
  bool _pressed = false;
  bool _focused = false;

  @override
  Widget build(BuildContext context) {
    final tokens = SonusTheme.of(context);
    final colors = tokens.colors;
    final lit = _pressed ? 1.0 : (_hovered || _focused ? 0.7 : 0.0);
    final onTap = widget.onTap;
    if (onTap == null) {
      return Semantics(
        label: widget.label,
        excludeSemantics: true,
        child: widget.builder(context, 0, false),
      );
    }
    final radius = BorderRadius.circular(tokens.metrics.cardRadius * 0.6);
    return Semantics(
      button: true,
      label: widget.label,
      child: Material(
        type: MaterialType.transparency,
        child: InkWell(
          onTap: onTap,
          onHover: (v) => setState(() => _hovered = v),
          onHighlightChanged: (v) => setState(() => _pressed = v),
          onFocusChange: (v) => setState(() => _focused = v),
          borderRadius: radius,
          hoverColor: Colors.white.withValues(alpha: 0.03),
          highlightColor: Colors.white.withValues(alpha: 0.05),
          splashColor: const Color(0xFFFFE2B0).withValues(alpha: 0.14),
          focusColor: colors.focus.withValues(alpha: 0.10),
          child: DecoratedBox(
            position: DecorationPosition.foreground,
            decoration: BoxDecoration(
              borderRadius: radius,
              border: _focused
                  ? Border.all(color: colors.focus, width: 2)
                  : null,
            ),
            child: ExcludeSemantics(
              child: TweenAnimationBuilder<double>(
                tween: Tween(end: lit),
                duration: tokens.motion.short,
                builder: (context, value, _) =>
                    widget.builder(context, value, _pressed),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// An award standing in its lamp's light: the light, then the object,
/// settling when pressed.
class LitTrophy extends StatelessWidget {
  const LitTrophy({
    super.key,
    required this.lit,
    required this.pressed,
    required this.child,
    required this.height,
  });

  final double lit;
  final bool pressed;
  final double height;
  final Widget child;

  /// Space above each award for the lamp's light.
  static const double headroom = 14;

  @override
  Widget build(BuildContext context) {
    final motion = SonusTheme.of(context).motion;
    return SizedBox(
      height: headroom + height,
      child: Stack(
        alignment: Alignment.bottomCenter,
        children: [
          Positioned.fill(
            child: CustomPaint(painter: TrophySpotlightPainter(intensity: lit)),
          ),
          AnimatedScale(
            scale: pressed && !motion.reduced ? 0.965 : 1,
            duration: motion.short,
            curve: motion.curve,
            alignment: Alignment.bottomCenter,
            child: child,
          ),
        ],
      ),
    );
  }
}
