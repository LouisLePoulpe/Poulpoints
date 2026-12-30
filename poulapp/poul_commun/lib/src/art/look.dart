import 'dart:math';

import 'poulpe_art.g.dart';

/// The parts of a personal octopus, in the order of the workshop.
enum LookPart {
  color,
  hair,
  hairColor,
  eyes,
  glasses,
  mouth,
  beard,
  cheeks,
  hat,
  extra,
}

/// What a personal octopus looks like: a list of choices, never a photo.
///
/// Identifiers are stable. One this version does not know (chosen with a
/// newer app) is kept as it is, and drawn as the default.
class PoulpeLook {
  const PoulpeLook([this._choices = const {}]);

  factory PoulpeLook.decode(String? text) => PoulpeLook({
    for (final pair in (text ?? '').split(';'))
      if (pair.split('=') case [final part, final id] when id.isNotEmpty)
        part: id,
  });

  /// A look nobody chose, from a [seed] so that it can be found again.
  factory PoulpeLook.random(Random random) {
    String any(Iterable<String> ids) =>
        ids.elementAt(random.nextInt(ids.length));
    // Too many accessories at once make a mess.
    String sometimes(LookPart part, double chance) =>
        random.nextDouble() < chance ? any(idsOf(part)) : defaultOf(part);
    return PoulpeLook({
      for (final part in LookPart.values)
        part.name: switch (part) {
          LookPart.color ||
          LookPart.hair ||
          LookPart.hairColor ||
          LookPart.eyes ||
          LookPart.mouth => any(idsOf(part)),
          LookPart.glasses || LookPart.cheeks => sometimes(part, .35),
          _ => sometimes(part, .25),
        },
    });
  }

  final Map<String, String> _choices;

  static Iterable<String> idsOf(LookPart part) => switch (part) {
    LookPart.color => bodyColors.keys,
    LookPart.hairColor => hairColors.keys,
    _ => lookOptions[part.name]!.keys,
  };

  static String labelOf(LookPart part, String id) => switch (part) {
    LookPart.color => bodyColors[id]![0],
    LookPart.hairColor => hairColors[id]![0],
    _ => lookOptions[part.name]![id]!,
  };

  static String defaultOf(LookPart part) => defaultLook[part.name]!;

  /// The choice to draw: always one this version knows.
  String operator [](LookPart part) {
    final id = _choices[part.name];
    return id != null && idsOf(part).contains(id) ? id : defaultOf(part);
  }

  PoulpeLook change(LookPart part, String id) =>
      PoulpeLook({..._choices, part.name: id});

  String encode() {
    final keys = _choices.keys.toList()..sort();
    return [for (final k in keys) '$k=${_choices[k]}'].join(';');
  }

  /// Layers to draw, from back to front.
  List<String> get layers {
    final hat = this[LookPart.hat] != 'none';
    final chosen = this[LookPart.hair];
    final hair = hat ? underHat[chosen] ?? chosen : chosen;
    List<String> art(String name) => personArt[name] ?? const [];
    List<String> part(LookPart p) => art('${p.name}.${this[p]}');
    return [
      if (!hat || chosen != 'bun') ...art('hairBack.$hair'),
      ...art('body'),
      ...part(LookPart.cheeks),
      ...part(LookPart.beard),
      ...art('legs'),
      ...art('hair.$hair'),
      ...part(LookPart.glasses),
      ...part(LookPart.mouth),
      if (this[LookPart.beard] == 'moustache') ...art('moustache'),
      if (this[LookPart.glasses] != 'sun') ...part(LookPart.eyes),
      ...part(LookPart.hat),
      ...part(LookPart.extra),
    ];
  }

  /// In words, for screen readers.
  String get description => [
    for (final part in LookPart.values)
      if (part == LookPart.color ||
          part != LookPart.hairColor && this[part] != defaultOf(part))
        labelOf(part, this[part]).toLowerCase(),
  ].join(', ');

  @override
  bool operator ==(Object other) =>
      other is PoulpeLook && other.encode() == encode();
  @override
  int get hashCode => encode().hashCode;
}
