import 'dart:convert';
import 'dart:math';

import 'package:poul_synchro/account.dart';

import 'art/poulpe.dart';

/// Something of one app that the others may show: a title, a moment, done or
/// not. Nothing else leaves the app, and only towards the person's own
/// encrypted space.
class FamilyLink {
  FamilyLink({
    required this.app,
    required this.id,
    required this.title,
    required DateTime at,
    this.hasTime = false,
    this.minutes = 0,
    this.done = false,
    this.cancelled = false,
  }) : at = DateTime.utc(
         at.year,
         at.month,
         at.day,
         hasTime ? at.hour : 0,
         hasTime ? at.minute : 0,
       );

  /// Where it lives, and what to ask that app to open: see `PoulFamily.open`.
  final PoulApp app;
  final String id;
  final String title;

  /// Wall-clock time, marked UTC: 09:00 stays 09:00 wherever the phone is.
  final DateTime at;

  /// Without a time, it is for the whole day.
  final bool hasTime;

  /// How long it takes, when the app knows.
  final int minutes;
  final bool done;

  /// It will not happen. Said rather than left out: another installation of
  /// the app may still announce it. Never shown.
  final bool cancelled;

  @override
  bool operator ==(Object other) =>
      other is FamilyLink &&
      other.app == app &&
      other.id == id &&
      other.title == title &&
      other.at == at &&
      other.hasTime == hasTime &&
      other.minutes == minutes &&
      other.done == done &&
      other.cancelled == cancelled;

  @override
  int get hashCode =>
      Object.hash(app, id, title, at, hasTime, minutes, done, cancelled);

  String get _at => at.toIso8601String().substring(0, hasTime ? 16 : 10);

  /// Without a title, the versions that do not know « off » show nothing.
  Map<String, Object?> get _fields => {
    'title': cancelled ? null : title,
    'off': cancelled ? true : null,
    'at': _at,
    'min': minutes,
    'done': done,
  };

  static FamilyLink? _read(PoulApp app, String id, Map<String, Object?> f) {
    final text = f['at'], cancelled = f['off'] == true;
    final title = cancelled ? '' : f['title'];
    if (text is! String || title is! String) return null;
    final at = DateTime.tryParse(text);
    if (at == null) return null;
    return FamilyLink(
      app: app,
      id: id,
      title: title,
      at: at,
      hasTime: text.length > 10,
      minutes: f['min'] is int ? f['min']! as int : 0,
      done: f['done'] == true,
      cancelled: cancelled,
    );
  }
}

extension FamilyLinks on PoulAccount {
  static const _type = 'link', _tidied = 'link-tidied';

  /// What is done and behind: one record a month, one field for each thing,
  /// `[title, when, when…]`. Years of it stay light.
  static const _past = 'link-past';

  static int _when(Map<String, Object?>? link) => switch (link?['set']) {
    final int at => at,
    _ => 0,
  };

  /// The same thing of the same app, whoever announces it.
  static (String, String)? _thing(String id) => switch (id.split('|')) {
    [final app, _, ...final rest] when rest.isNotEmpty => (app, rest.join('|')),
    _ => null,
  };

  /// What the other apps show of [app] from now on; the rest is taken away.
  /// Nothing is sent when nothing changed.
  ///
  /// [scope]: whose data this is. All the devices with the same scope have
  /// the same data, so each may take away what another one put there. Null:
  /// the data of this device alone.
  ///
  /// [past]: the history, done things that nothing will change any more. The
  /// same one may be there several times, on other days.
  void publishLinks(
    PoulApp app,
    Iterable<FamilyLink> links, {
    String? scope,
    Iterable<FamilyLink> past = const [],
  }) {
    final alone = '${app.name}|${personal.device}|';
    final prefix = scope == null ? alone : '${app.name}|$scope|';
    final wanted = {for (final l in links) '$prefix${l.id}': l._fields};
    // Once: what installations that are gone left behind. Those still in use
    // put theirs back the next time they run.
    final tidy = wanted.isNotEmpty && personal.get(_tidied, app.name) == null;
    final gone = <String>[];
    final last = <(String, String), int>{};
    for (final (type, id) in personal.known) {
      if (type != _type || !id.startsWith('${app.name}|')) continue;
      final there = personal.get(type, id);
      if (there == null) continue;
      if (_thing(id) case final thing?) {
        last[thing] = max(last[thing] ?? 0, _when(there));
      }
      if ((tidy || id.startsWith(prefix) || id.startsWith(alone)) &&
          !wanted.containsKey(id)) {
        gone.add(id);
      }
    }
    wanted.removeWhere((id, fields) {
      final there = personal.get(_type, id);
      return there != null &&
          fields.entries.every((f) => there[f.key] == f.value);
    });
    final months = _monthsToWrite(prefix, past);
    if (gone.isEmpty && wanted.isEmpty && months.isEmpty && !tidy) return;
    final now = DateTime.now().millisecondsSinceEpoch;
    edit((p) {
      for (final id in gone) {
        p.remove(_type, id);
      }
      // The last word, even next to a device whose clock is ahead.
      wanted.forEach(
        (id, fields) => p.put(_type, id, {
          ...fields,
          'set': max(now, (last[_thing(id)] ?? 0) + 1),
        }),
      );
      months.forEach((id, fields) => p.put(_past, id, fields));
      if (tidy) p.put(_tidied, app.name, {'v': 1});
    });
  }

  /// The months of the history that are no longer as they were sent.
  Map<String, Map<String, Object?>> _monthsToWrite(
    String prefix,
    Iterable<FamilyLink> past,
  ) {
    final months = <String, Map<String, Object?>>{};
    for (final l in past.toList()..sort((a, b) => a._at.compareTo(b._at))) {
      final month = months['$prefix${l._at.substring(0, 7)}'] ??= {};
      ((month[l.id] ??= <Object?>[l.title]) as List<Object?>).add(l._at);
    }
    for (final MapEntry(key: id, value: there) in personal.all(_past).entries) {
      if (!id.startsWith(prefix)) continue;
      final month = months[id] ??= {};
      for (final MapEntry(:key, :value) in there.entries) {
        if (!month.containsKey(key)) {
          month[key] = null;
        } else if (jsonEncode(month[key]) == jsonEncode(value)) {
          month.remove(key);
        }
      }
    }
    return months..removeWhere((_, fields) => fields.isEmpty);
  }

  /// What the other apps published, their history with it, in no particular
  /// order. When several installations announce the same thing, the last one
  /// to speak is right.
  List<FamilyLink> links({PoulApp? except}) {
    if (!signedIn) return const [];
    final apps = PoulApp.values.asNameMap();
    final latest = <(String, String), Map<String, Object?>>{};
    for (final (type, id) in personal.known) {
      if (type != _type) continue;
      final thing = _thing(id), fields = personal.get(type, id);
      if (thing == null || fields == null) continue;
      final other = latest[thing];
      if (other == null || _when(fields) > _when(other)) latest[thing] = fields;
    }
    return [
      for (final MapEntry(key: (name, id), value: fields) in latest.entries)
        if (apps[name] case final app? when app != except)
          if (FamilyLink._read(app, id, fields) case final link?
              when !link.cancelled)
            link,
      ...{
        for (final MapEntry(key: id, value: month)
            in personal.all(_past).entries)
          if (apps[id.split('|').first] case final app? when app != except)
            for (final MapEntry(key: id, :value) in month.entries)
              if (value case [final String title, ...final days])
                for (final at in days)
                  ?FamilyLink._read(app, id, {
                    'title': title,
                    'at': at,
                    'done': true,
                  }),
      },
    ];
  }
}
