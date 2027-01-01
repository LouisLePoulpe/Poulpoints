// Heures « flottantes » : une échéance à 09:00 reste à 09:00 dans n'importe
// quel fuseau (voyage, changement d'heure de l'appareil).
//
// Les dates des tâches sont enregistrées sans fuseau (« 2026-11-25T09:00:00.000 »).
// Un DateTime local de Dart, lui, est un instant : s'il a été lu à Paris puis
// que le téléphone passe à New York, il s'affiche à 03:00 et serait réenregistré
// ainsi (puis synchronisé partout). En mémoire, ces dates sont donc des
// « heures murales » : un DateTime marqué UTC dont les champs (jour, heure…)
// sont l'heure affichée, jamais converti.

/// Heure murale portant les mêmes champs que [value].
///
/// Un DateTime local (créé par un sélecteur de date, [DateTime.now]…) est lu
/// tel qu'il s'affiche maintenant ; un DateTime UTC est supposé déjà mural.
DateTime asWall(DateTime value) => value.isUtc
    ? value
    : DateTime.utc(
        value.year,
        value.month,
        value.day,
        value.hour,
        value.minute,
        value.second,
        value.millisecond,
        value.microsecond,
      );

DateTime? asWallOrNull(DateTime? value) => value == null ? null : asWall(value);

/// Heure murale actuelle, selon l'horloge et le fuseau de l'appareil.
DateTime wallNow() => asWall(DateTime.now());

/// Lit une date enregistrée. Sans fuseau (format habituel) : heure murale
/// telle quelle. Avec un fuseau (« Z », « +02:00 ») : instant ramené à
/// l'heure locale actuelle.
DateTime? parseWall(String? text) {
  final parsed = DateTime.tryParse(text ?? '');
  if (parsed == null) return null;
  return asWall(parsed.isUtc ? parsed.toLocal() : parsed);
}

/// Texte enregistré, sans fuseau (même format que les versions précédentes).
String wallToIso(DateTime wall) {
  final text = asWall(wall).toIso8601String();
  return text.endsWith('Z') ? text.substring(0, text.length - 1) : text;
}

/// Le jour, et l'heure si elle compte : « 2026-12-30 », « 2026-12-30T09:00 ».
String doneDateText(DateTime wall, {required bool hasTime}) =>
    wallToIso(wall).substring(0, hasTime ? 16 : 10);

/// La même heure murale en DateTime local (pour les sélecteurs de date et les
/// calculs d'instants), dans le fuseau actuel de l'appareil.
DateTime wallToLocal(DateTime wall) {
  final w = asWall(wall);
  return DateTime(
    w.year,
    w.month,
    w.day,
    w.hour,
    w.minute,
    w.second,
    w.millisecond,
    w.microsecond,
  );
}

/// Instant (ms depuis 1970) de cette heure murale dans le fuseau actuel.
int wallToEpochMs(DateTime wall) => wallToLocal(wall).millisecondsSinceEpoch;
