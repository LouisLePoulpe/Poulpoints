import 'dart:math';

import 'package:poul_synchro/account.dart';

import 'art/poulpe.dart';

/// A category as one app keeps it in its own data.
class OwnCategory {
  const OwnCategory(
    this.ref, {
    required this.name,
    required this.color,
    this.chosen = true,
    this.parent,
    this.at = 0,
  });

  /// What that app knows it by.
  final String ref;
  final String name;

  /// ARGB.
  final int color;

  /// False for a colour nobody chose: another one may replace it when two
  /// lists meet for the first time.
  final bool chosen;

  /// The [ref] of the category it is in, null for a main one.
  final String? parent;

  /// When it took this name and colour, in milliseconds; 0 when the app does
  /// not know. See [PoulCategories.compareCategories].
  final int at;
}

/// What an app has to change in its own data. An unknown [ref] is a category
/// to create.
class CategoryChange {
  const CategoryChange(
    this.ref,
    this.name,
    this.color, {
    this.parent,
    this.at = 0,
  }) : removed = false;
  const CategoryChange.removed(this.ref, {this.at = 0})
    : name = '',
      color = 0,
      parent = null,
      removed = true;

  final String ref;
  final String name;
  final int color;

  /// What the app knows the category it is in by, once every change is made.
  final String? parent;
  final bool removed;

  /// When it was made, in milliseconds: the same for every device, however late
  /// it hears of it. An app that dates its own changes uses this one, or what
  /// the person changed since would be lost.
  final int at;

  @override
  String toString() => removed
      ? '-$ref'
      : '$ref: $name $color${parent == null ? '' : ' in $parent'}';
}

/// The categories in the order they are shown: each main one, then what is in
/// it. One level only: what says it is in something unknown, or in something
/// that is itself inside another, is a main one.
List<({T category, bool inside})> categoryTree<T>(
  Iterable<T> all, {
  required String Function(T) ref,
  required String? Function(T) parent,
}) {
  final main = {
    for (final c in all)
      if (parent(c) == null) ref(c),
  };
  bool inside(T c) => main.contains(parent(c)) && parent(c) != ref(c);
  return [
    for (final c in all)
      if (!inside(c)) ...[
        (category: c, inside: false),
        for (final child in all)
          if (inside(child) && parent(child) == ref(c))
            (category: child, inside: true),
      ],
  ];
}

/// The outcome of a comparison: first the app makes the [changes] in its own
/// data, then it calls [commit].
class CategoryStep {
  CategoryStep._(this.changes, this.names, this._commit);

  final List<CategoryChange> changes;

  /// Every category there is once the changes are made: its number, the same
  /// in every app, and its name.
  final Map<String, String> names;
  final void Function() _commit;

  /// Says to the other apps what is new here, and remembers what was agreed.
  void commit() => _commit();
}

/// Where the things of a category that goes away are put, in the apps that
/// want one for everything. The same on every device.
String categoryAfter(Iterable<String> left) => switch ([...left]..sort()) {
  final names when names.contains('Personnel') => 'Personnel',
  [final first, ...] => first,
  _ => 'Personnel',
};

/// The same category, however it is typed.
String categoryKey(String name) =>
    name.trim().replaceAll(RegExp(r'\s+'), ' ').toLowerCase();

typedef _State = ({
  String name,
  int color,
  bool auto,
  bool gone,
  int set,

  /// The number of the category it is in.
  String? parent,
});

/// One level only, whatever was done on each side: what was put in a category
/// that is itself in another goes to the latter, and a circle is undone.
/// The same everywhere for the same [parents].
Map<String, String?> _settled(Map<String, String?> parents) =>
    parents.map((id, parent) {
      final seen = {id};
      String? root;
      for (
        var up = parent;
        up != null && parents.containsKey(up);
        up = parents[up]
      ) {
        if (!seen.add(up)) return MapEntry(id, null);
        root = up;
      }
      return MapEntry(id, root);
    });

/// A category of this app during the comparison.
class _Item {
  _Item(
    this.ref,
    this.name,
    this.color, {
    this.chosen = true,
    this.isNew = true,
    this.wasParent,
    this.at = 0,
  }) : wasName = name,
       wasColor = color;

  final String ref, wasName;
  final int wasColor;

  /// By what this app knows it.
  final String? wasParent;
  final bool chosen, isNew;
  final int at;
  String name;
  int color;

  /// Met by its number, nothing being agreed yet: whether what this app says
  /// of it is the latest. Null for the others.
  bool? later;
}

/// One list of categories for every app of the person, in their encrypted
/// space. Each app keeps its own copy, in its own way, and remembers what was
/// last agreed next to its own data: what differs from it was changed here,
/// or there.
extension FamilyCategories on PoulAccount {
  static const _type = 'category', _agreed = 'agreed-category';

  static _State? _read(Map<String, Object?>? fields) => switch (fields) {
    {'name': final String name, 'color': final int color}
        when name.trim().isNotEmpty =>
      (
        name: name,
        color: color,
        auto: fields['auto'] == true,
        gone: fields['gone'] == true,
        set: fields['set'] is int ? fields['set']! as int : 0,
        parent: fields['parent'] as String?,
      ),
    _ => null,
  };

  static bool _same(_State a, _State b) =>
      a.name == b.name &&
      a.color == b.color &&
      a.gone == b.gone &&
      a.parent == b.parent;

  /// Another app changed something that [app] has not taken yet.
  bool categoriesWaiting(PoulApp app) {
    if (!signedIn) return false;
    final mine = own(app.name);
    return personal.all(_type).entries.any((e) {
      final there = _read(e.value), agreed = _read(mine.get(_agreed, e.key));
      if (there == null) return false;
      return agreed == null
          ? !there.gone
          : there.set >= agreed.set && !_same(there, agreed);
    });
  }

  /// The names [app] agreed upon, by number: those its other devices follow
  /// too, once its own space was exchanged.
  Map<String, String> agreedCategories(PoulApp app) => {
    for (final MapEntry(key: id, value: fields) in own(
      app.name,
    ).all(_agreed).entries)
      if (_read(fields) case final state? when !state.gone) id: state.name,
  };

  /// Compares the list of [app] with the common one. To call when its own
  /// space and the personal one were both just exchanged.
  ///
  /// The last one to speak is right and nobody is asked anything; a category
  /// removed on one side goes away on the other.
  ///
  /// [byName]: that app has no other reference than the name; two categories
  /// that end up with the same one become one. [renamed]: the new names given
  /// here since the last time, by number.
  ///
  /// An app whose devices share their categories may receive one from another
  /// device before it hears that it was agreed upon: [OwnCategory.at], and
  /// [removed] for those thrown away here (when, by ref), then tell who spoke
  /// last.
  CategoryStep compareCategories(
    PoulApp app,
    Iterable<OwnCategory> here, {
    bool byName = false,
    Map<String, String> renamed = const {},
    Map<String, int> removed = const {},
  }) {
    final agreed = <String, _State>{}, refs = <String, String>{};
    for (final MapEntry(key: id, value: fields) in own(
      app.name,
    ).all(_agreed).entries) {
      final state = _read(fields);
      if (state == null) continue;
      agreed[id] = state;
      refs[id] = fields['ref'] as String? ?? state.name;
    }
    // What is common now. This device may not have received yet what another
    // one already agreed upon: the latter is then the newest.
    final there = {...agreed};
    for (final MapEntry(key: id, value: fields)
        in personal.all(_type).entries) {
      final state = _read(fields);
      if (state != null && state.set >= (agreed[id]?.set ?? 0)) {
        there[id] = state;
      }
    }

    final items = [
      for (final c in here)
        _Item(
          c.ref,
          c.name,
          c.color,
          chosen: c.chosen,
          isNew: false,
          wasParent: c.parent,
          at: c.at,
        ),
    ];
    final byRef = {for (final item in items) item.ref: item};
    final next = {...there};
    final tied = <String, _Item>{};
    final leaving = <_Item, String>{};
    final ids = there.keys.toList()..sort();

    // Known on both sides.
    for (final id in ids) {
      final before = agreed[id], now = there[id]!;
      if (before == null || before.gone) continue;
      final item = byRef[renamed[id]] ?? byRef[refs[id]];
      if (item == null) {
        next[id] = _with(now, gone: true);
      } else if (now.gone) {
        leaving[item] = id;
      } else {
        tied[id] = item;
        if (item.wasName == before.name && now.name != before.name) {
          item.name = now.name;
        }
        if (item.wasColor == before.color && now.color != before.color) {
          item.color = now.color;
        }
      }
    }

    // New there.
    for (final id in ids) {
      final before = agreed[id], now = there[id]!;
      if (now.gone || !(before?.gone ?? true)) continue;
      // Another device of this app already has it, and this one got it that
      // way: the same number. What changed it last counts.
      final ref = refs[id] ?? id, same = byName ? null : byRef[ref];
      if (same != null && !tied.containsValue(same)) {
        same.later = same.at > now.set;
        if (!same.later!) {
          same.name = now.name;
          same.color = now.color;
        }
        tied[id] = same;
        continue;
      }
      if (!byName && (removed[ref] ?? 0) > now.set) {
        next[id] = _with(now, gone: true);
        continue;
      }
      final key = categoryKey(now.name);
      _Item? twin;
      for (final free in [true, false]) {
        for (final exact in [true, false]) {
          for (final item in items) {
            twin ??=
                tied.containsValue(item) != free &&
                    (exact
                        ? item.name == now.name
                        : categoryKey(item.name) == key)
                ? item
                : null;
          }
        }
      }
      if (twin == null) {
        items.add(twin = _Item(byName ? now.name : ref, now.name, now.color));
      } else if (!tied.containsValue(twin)) {
        // The two lists meet: a chosen colour wins over the others.
        twin.name = now.name;
        if (!now.auto || !twin.chosen) twin.color = now.color;
      }
      tied[id] = twin;
    }

    // New here.
    for (final item in items) {
      if (tied.containsValue(item) || leaving.containsKey(item)) continue;
      final id = _newId(item.name, next);
      next[id] = (
        name: item.name,
        color: item.color,
        auto: !item.chosen,
        gone: false,
        set: there[id]?.set ?? 0,
        parent: null,
      );
      tied[id] = item;
    }

    // Two names that became the same one.
    final merged = <_Item, _Item>{};
    if (byName) {
      final kept = <String, _Item>{};
      for (final item in items) {
        if (tied.containsValue(item) && item.name == item.wasName) {
          kept.putIfAbsent(item.name, () => item);
        }
      }
      for (final item in items) {
        if (!tied.containsValue(item)) continue;
        final other = kept.putIfAbsent(item.name, () => item);
        if (other != item) merged[item] = other;
      }
      tied.updateAll((_, item) => merged[item] ?? item);
    }

    // Which one is in which. What was changed here counts, otherwise what was
    // said there.
    final numbers = <_Item, String>{};
    for (final id in tied.keys.toList()..sort()) {
      numbers.putIfAbsent(tied[id]!, () => id);
    }
    final parents = _settled({
      for (final MapEntry(key: id, value: item) in tied.entries)
        id: () {
          final state = there[id], before = agreed[id];
          // One that comes back does not go where it was.
          final now = state == null || state.gone ? null : state.parent;
          final up = byRef[item.wasParent];
          final here = merged[up] ?? up;
          if (item.later case final later?) {
            return !later
                ? now
                : here == item
                ? null
                : numbers[here];
          }
          if (here == item || !numbers.containsKey(here)) {
            // None here, or none any more.
            final was = before == null || before.gone
                ? null
                : tied[before.parent];
            return was == null || was == item ? now : null;
          }
          final known = before != null && !before.gone;
          if (known ? tied[before.parent] == here : tied[now] != null) {
            return now;
          }
          return numbers[here];
        }(),
    });

    tied.forEach((id, item) {
      final state = next[id]!;
      next[id] = (
        name: item.name,
        color: item.color,
        auto: state.auto && state.color == item.color,
        gone: false,
        set: state.set,
        // Two that took the same name are not one in the other.
        parent: tied[parents[id]]?.name == item.name ? null : parents[id],
      );
    });

    final clock = DateTime.now().millisecondsSinceEpoch;
    final outgoing = <String, Map<String, Object?>>{};
    next.updateAll((id, state) {
      final old = there[id];
      if (old != null && _same(old, state) && old.auto == state.auto) {
        return state;
      }
      // Always after what it replaces, even next to a clock that is ahead.
      final set = max(clock, (old?.set ?? 0) + 1);
      outgoing[id] = {
        if (old?.name != state.name) 'name': state.name,
        if (old?.color != state.color) 'color': state.color,
        if ((old?.auto ?? false) != state.auto)
          'auto': state.auto ? true : null,
        if ((old?.gone ?? false) != state.gone)
          'gone': state.gone ? true : null,
        if (old?.parent != state.parent) 'parent': state.parent,
        'set': set,
      };
      return (
        name: state.name,
        color: state.color,
        auto: state.auto,
        gone: state.gone,
        set: set,
        parent: state.parent,
      );
    });
    final remembered = <String, Map<String, Object?>>{};
    next.forEach((id, state) {
      final before = agreed[id], item = tied[id];
      if (before == null && item == null) return;
      final ref = item == null
          ? refs[id]!
          : byName
          ? item.name
          : item.ref;
      if (before != null &&
          _same(before, state) &&
          before.set == state.set &&
          refs[id] == ref) {
        return;
      }
      remembered[id] = {
        'ref': ref,
        'name': state.name,
        'color': state.color,
        if ((before?.gone ?? false) != state.gone)
          'gone': state.gone ? true : null,
        if (before?.parent != state.parent) 'parent': state.parent,
        'set': state.set,
      };
    });

    String? parentOf(_Item item) {
      final up = tied[next[numbers[item]]?.parent];
      return up == null || up == item
          ? null
          : byName
          ? up.name
          : up.ref;
    }

    return CategoryStep._(
      [
        for (final item in items)
          if (merged[item] ?? item case final kept)
            if (leaving[item] case final id? when !tied.containsValue(kept))
              CategoryChange.removed(item.ref, at: next[id]?.set ?? 0)
            else if (item.isNew ||
                kept.name != item.wasName ||
                kept.color != item.wasColor ||
                parentOf(kept) != item.wasParent)
              CategoryChange(
                item.ref,
                kept.name,
                kept.color,
                parent: parentOf(kept),
                at: next[numbers[kept]]?.set ?? 0,
              ),
      ],
      {
        for (final MapEntry(key: id, value: item) in tied.entries)
          id: item.name,
      },
      () {
        if (outgoing.isNotEmpty) {
          edit((p) => outgoing.forEach((id, f) => p.put(_type, id, f)));
        }
        if (remembered.isNotEmpty) {
          editOwn(
            app.name,
            (own) => remembered.forEach((id, f) => own.put(_agreed, id, f)),
          );
        }
      },
    );
  }

  static _State _with(_State state, {required bool gone}) => (
    name: state.name,
    color: state.color,
    auto: state.auto,
    gone: gone,
    set: state.set,
    parent: state.parent,
  );

  /// Made from the name: two apps that create the same one, each on its side,
  /// agree without having met. A removed one comes back under its number.
  static String _newId(String name, Map<String, _State> taken) {
    for (var n = 1; ; n++) {
      final id = fingerprint(
        'poul-categorie|${categoryKey(name)}|$n',
      ).substring(0, 32);
      if (taken[id]?.gone ?? true) return id;
    }
  }
}
