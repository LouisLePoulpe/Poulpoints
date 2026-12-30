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

  @override
  bool operator ==(Object other) =>
      other is FamilyLink &&
      other.app == app &&
      other.id == id &&
      other.title == title &&
      other.at == at &&
      other.hasTime == hasTime &&
      other.minutes == minutes &&
      other.done == done;

  @override
  int get hashCode => Object.hash(app, id, title, at, hasTime, minutes, done);

  Map<String, Object?> get _fields => {
    'title': title,
    'at': at.toIso8601String().substring(0, hasTime ? 16 : 10),
    'min': minutes,
    'done': done,
  };

  static FamilyLink? _read(PoulApp app, String id, Map<String, Object?> f) {
    final text = f['at'], title = f['title'];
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
    );
  }
}

extension FamilyLinks on PoulAccount {
  static const _type = 'link';

  /// What the other apps show of [app] from now on; the rest is taken away.
  /// Nothing is sent when nothing changed.
  ///
  /// [scope]: whose data this is. All the devices with the same scope have
  /// the same data, so each may take away what another one put there. Null:
  /// the data of this device alone.
  void publishLinks(PoulApp app, Iterable<FamilyLink> links, {String? scope}) {
    final alone = '${app.name}|${personal.device}|';
    final prefix = scope == null ? alone : '${app.name}|$scope|';
    final wanted = {for (final l in links) '$prefix${l.id}': l._fields};
    final gone = [
      for (final (type, id) in personal.known)
        if (type == _type &&
            (id.startsWith(prefix) || id.startsWith(alone)) &&
            !wanted.containsKey(id) &&
            personal.get(type, id) != null)
          id,
    ];
    wanted.removeWhere((id, fields) {
      final there = personal.get(_type, id);
      return there != null &&
          fields.entries.every((f) => there[f.key] == f.value);
    });
    if (gone.isEmpty && wanted.isEmpty) return;
    edit((p) {
      for (final id in gone) {
        p.remove(_type, id);
      }
      wanted.forEach((id, fields) => p.put(_type, id, fields));
    });
  }

  /// What the other apps published, in no particular order.
  List<FamilyLink> links({PoulApp? except}) {
    if (!signedIn) return const [];
    final apps = PoulApp.values.asNameMap();
    return [
      for (final (type, id) in personal.known)
        if (type == _type)
          if (id.split('|') case [
            final name,
            _,
            ...final rest,
          ] when rest.isNotEmpty)
            if (apps[name] case final app? when app != except)
              if (personal.get(type, id) case final fields?)
                ?FamilyLink._read(app, rest.join('|'), fields),
    ];
  }
}
