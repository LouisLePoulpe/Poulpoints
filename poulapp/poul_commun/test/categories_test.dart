import 'dart:io';
import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:poul_commun/poul_commun.dart';

import '../../poul_synchro/test/fake_eurobase.dart';

const red = 0xFFD32F2F, blue = 0xFF2F6BEA, green = 0xFF5B9A2B;

/// The categories of one app, kept in its own way: by number like PoulPlan,
/// or by name like PoulPoints.
class Side {
  Side(this.app, this.account);

  final PoulApp app;
  final PoulAccount account;
  final own = <String, OwnCategory>{};
  final renamed = <String, String>{};
  final removed = <String, int>{};
  Map<String, String> names = {};
  bool get byName => app == PoulApp.points;

  /// Name to colour.
  Map<String, int> get list => {for (final c in own.values) c.name: c.color};
  String ref(String name) => own.values.firstWhere((c) => c.name == name).ref;

  /// Name to the name of what it is in.
  Map<String, String> get inside => {
    for (final c in own.values)
      if (own[c.parent] case final up?) c.name: up.name,
  };

  void _put(OwnCategory old, {String? name, int? color}) =>
      own[name != null && byName ? name : old.ref] = OwnCategory(
        name != null && byName ? name : old.ref,
        name: name ?? old.name,
        color: color ?? old.color,
        parent: old.parent,
      );

  void put(String name, {String? into}) {
    final old = own[ref(name)]!;
    own[old.ref] = OwnCategory(
      old.ref,
      name: name,
      color: old.color,
      parent: into == null ? null : ref(into),
    );
  }

  void add(String name, int color, {bool chosen = true, String? ref}) {
    final key = byName ? name : ref ?? 'local-$name';
    own[key] = OwnCategory(key, name: name, color: color, chosen: chosen);
  }

  void paint(String name, int color) {
    _put(own[ref(name)]!, color: color);
  }

  void rename(String from, String to) {
    final old = own[ref(from)]!;
    if (!byName) return _put(old, name: to);
    own.remove(old.ref);
    _put(old, name: to);
    for (final c in [...own.values]) {
      if (c.parent == from) put(c.name, into: to);
    }
    for (final MapEntry(key: id, value: name) in names.entries) {
      if ((renamed[id] ?? name) == from) renamed[id] = to;
    }
  }

  /// What was in it is then a main one.
  void remove(String name) {
    final gone = ref(name);
    own.remove(gone);
    for (final c in [...own.values]) {
      if (c.parent == gone) put(c.name);
    }
  }

  /// As the apps do; the changes made to its own data.
  Future<List<CategoryChange>> sync() async {
    await account.exchangeOwn(app.name);
    await account.exchangePersonal();
    final step = compare();
    apply(step);
    if (account.personal.hasUnsent) await account.exchangePersonal();
    if (account.own(app.name).hasUnsent) await account.exchangeOwn(app.name);
    return step.changes;
  }

  CategoryStep compare() => account.compareCategories(
    app,
    own.values,
    byName: byName,
    renamed: renamed,
    removed: removed,
  );

  void apply(CategoryStep step) {
    // All at once: names may be exchanged.
    for (final c in step.changes) {
      if (c.removed || byName) own.remove(c.ref);
    }
    for (final c in step.changes) {
      if (c.removed) continue;
      final key = byName ? c.name : c.ref;
      own[key] = OwnCategory(
        key,
        name: c.name,
        color: c.color,
        parent: c.parent,
      );
    }
    for (final c in own.values) {
      expect(c.parent == null || own.containsKey(c.parent), isTrue);
      expect(own[c.parent]?.parent, isNull, reason: 'One level only');
    }
    step.commit();
    names = step.names;
    renamed.clear();
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late FakeEurobase server;
  late Side plan, points;

  PoulAccount app() => PoulAccount(
    Eurobase(server.url, FakeEurobase.key),
    MemoryAccountStore(),
    derive: (email, password) async =>
        AccountKey.fromPassword(email, password, iterations: 2),
  )..open();

  setUp(() async {
    HttpOverrides.global = null;
    server = await FakeEurobase.start();
    plan = Side(PoulApp.plan, app());
    points = Side(PoulApp.points, app());
    await plan.account.create(
      email: 'lou@example.com',
      password: 'mot de passe',
      name: 'Lou',
    );
    await points.account.signIn('lou@example.com', 'mot de passe');
    // By hand, one exchange at a time.
    await plan.account.stop();
    await points.account.stop();
  });
  tearDown(() => server.stop());

  /// Until nobody has anything left to say.
  Future<void> settle() async {
    for (var i = 0; ; i++) {
      final a = await plan.sync(), b = await points.sync();
      await plan.account.exchangePersonal();
      // What was only put right, without any change to either list, still has
      // to be agreed upon.
      if (a.isEmpty &&
          b.isEmpty &&
          i > 0 &&
          !plan.account.categoriesWaiting(PoulApp.plan) &&
          !points.account.categoriesWaiting(PoulApp.points)) {
        break;
      }
      expect(i, lessThan(5), reason: 'They never agree: $a $b');
    }
  }

  test('the two lists meet: the same names are one', () async {
    plan
      ..add('Travail', red, ref: 'default-work')
      ..add('Famille', blue);
    points
      ..add('travail ', green, chosen: false)
      ..add('Jardin', green);
    await settle();
    expect(plan.list, {'Travail': red, 'Famille': blue, 'Jardin': green});
    expect(points.list, plan.list);
    // The events keep the number they know.
    expect(plan.ref('Travail'), 'default-work');
  });

  test('both joined without seeing each other: still one of each', () async {
    plan.add('Travail', red);
    points.add('Travail', blue);
    for (final side in [plan, points]) {
      side.apply(side.compare());
    }
    await settle();
    expect(plan.list.keys, ['Travail']);
    expect(points.list, plan.list);
  });

  test('a chosen colour wins over one nobody chose, both ways', () async {
    plan
      ..add('Travail', red, chosen: false)
      ..add('Santé', red);
    points
      ..add('Travail', blue)
      ..add('Santé', green, chosen: false);
    await settle();
    expect(plan.list, {'Travail': blue, 'Santé': red});
    expect(points.list, plan.list);
  });

  group('once shared', () {
    setUp(() async {
      plan
        ..add('Travail', red, ref: 'default-work')
        ..add('Famille', blue);
      await settle();
    });

    test('renamed and painted, in both directions', () async {
      points
        ..rename('Travail', 'Boulot')
        ..paint('Famille', green);
      await settle();
      expect(plan.list, {'Boulot': red, 'Famille': green});
      expect(plan.ref('Boulot'), 'default-work');
      plan
        ..rename('Boulot', 'Bureau')
        ..paint('Famille', red);
      expect((await plan.sync()), isEmpty);
      final changes = await points.sync();
      expect(changes.map((c) => (c.ref, c.name)), {
        ('Boulot', 'Bureau'),
        ('Famille', 'Famille'),
      });
      expect(points.list, {'Bureau': red, 'Famille': red});
    });

    test('one renames, the other paints: both count', () async {
      plan.rename('Travail', 'Boulot');
      points.paint('Travail', green);
      await settle();
      expect(plan.list, {'Boulot': green, 'Famille': blue});
      expect(points.list, plan.list);
    });

    test('removed in one, gone from the other', () async {
      points.remove('Travail');
      await settle();
      expect(plan.list, {'Famille': blue});
      plan.remove('Famille');
      await settle();
      expect(points.list, isEmpty);
    });

    test('created again: it comes back under its number', () async {
      points.remove('Travail');
      await settle();
      points.add('Travail', green);
      await settle();
      expect(plan.list, {'Famille': blue, 'Travail': green});
      expect(plan.ref('Travail'), 'default-work');
    });

    test('two names exchanged are not mixed up', () async {
      plan
        ..rename('Travail', '…')
        ..rename('Famille', 'Travail')
        ..rename('…', 'Famille');
      await settle();
      expect(points.list, {'Travail': blue, 'Famille': red});
      expect(plan.list, points.list);
    });

    test('renamed like another one: PoulPoints makes them one', () async {
      plan.rename('Travail', 'Famille');
      await settle();
      expect(points.list.keys, ['Famille']);
      expect(plan.own.values.map((c) => c.name), ['Famille', 'Famille']);
      expect(plan.own.values.map((c) => c.color).toSet(), hasLength(1));
    });

    test('a new name taken by an old number: two categories', () async {
      points.rename('Travail', 'Boulot');
      await settle();
      points.add('Travail', green);
      await settle();
      expect(plan.list, {'Boulot': red, 'Famille': blue, 'Travail': green});
      expect(plan.ref('Boulot'), 'default-work');
    });

    test('an old copy of the common list changes nothing back', () async {
      // Another device of PoulPoints, that has the agreement but not yet the
      // common list that goes with it.
      final late = Side(PoulApp.points, app());
      await late.account.signIn('lou@example.com', 'mot de passe');
      await late.account.stop();
      points.rename('Travail', 'Boulot');
      await points.sync();
      await late.account.exchangeOwn('points');
      late
        ..add('Boulot', red)
        ..add('Famille', blue);
      final step = late.compare();
      expect(step.changes, isEmpty);
      expect(step.names.values.toSet(), {'Boulot', 'Famille'});
      late.apply(step);
      expect(late.account.personal.hasUnsent, isFalse);
      await late.account.exchangePersonal();
      expect(late.compare().changes, isEmpty);
    });

    test(
      'after a device whose clock is ahead, the next change still counts',
      () async {
        final id = plan.names.keys.firstWhere(
          (id) => plan.names[id] == 'Travail',
        );
        plan.account.edit(
          (p) => p.put('category', id, {
            'color': blue,
            'set': DateTime(2100).millisecondsSinceEpoch,
          }),
        );
        await settle();
        expect(points.list['Travail'], blue);
        points.paint('Travail', green);
        await settle();
        expect(plan.list['Travail'], green);
      },
    );

    test('put in another one, and out of it, in both directions', () async {
      points.add('Jardin', green);
      points.put('Jardin', into: 'Famille');
      await settle();
      expect(plan.inside, {'Jardin': 'Famille'});
      // What it is in changes its name: PoulPoints, which knows it by name, too.
      plan.rename('Famille', 'Maison');
      await settle();
      expect(points.inside, {'Jardin': 'Maison'});
      points.rename('Maison', 'Chez nous');
      await settle();
      expect(plan.inside, {'Jardin': 'Chez nous'});
      plan.put('Jardin', into: 'Travail');
      await settle();
      expect(points.inside, {'Jardin': 'Travail'});
      points.put('Jardin');
      await settle();
      expect(plan.inside, isEmpty);
      expect(plan.list.keys, contains('Jardin'));
    });

    test('a main one goes away: what was in it stays', () async {
      plan.add('Jardin', green);
      plan.put('Jardin', into: 'Famille');
      await settle();
      points.remove('Famille');
      await settle();
      expect(plan.list, {'Travail': red, 'Jardin': green});
      expect(plan.inside, isEmpty);
      // Nor does it go back in when the other one comes back.
      plan.add('Famille', blue, ref: 'again');
      await settle();
      expect(points.inside, isEmpty);
    });

    test('put in one another at the same time: still one level', () async {
      plan.add('Jardin', green);
      await settle();
      plan.put('Jardin', into: 'Famille');
      points.put('Famille', into: 'Travail');
      await settle();
      expect(plan.inside, {'Jardin': 'Travail', 'Famille': 'Travail'});
      expect(points.inside, plan.inside);
      plan
        ..put('Jardin')
        ..put('Famille');
      await settle();
      plan.put('Jardin', into: 'Famille');
      points.put('Famille', into: 'Jardin');
      await settle();
      expect(points.inside, plan.inside);
    });

    test('a version that knows nothing of it does not undo it', () async {
      plan.add('Jardin', green);
      plan.put('Jardin', into: 'Famille');
      await plan.sync();
      // PoulPoints 0.12 : it agrees without a word about what is in what.
      await points.account.exchangePersonal();
      final id = points.account.personal
          .all('category')
          .entries
          .firstWhere((e) => e.value['name'] == 'Jardin')
          .key;
      points.add('Jardin', green);
      points.account.editOwn(
        'points',
        (own) => own.put('agreed-category', id, {
          'ref': 'Jardin',
          'name': 'Jardin',
          'color': green,
          'set': points.account.personal.get('category', id)!['set'],
        }),
      );
      await settle();
      expect(points.inside, {'Jardin': 'Famille'});
      expect(plan.inside, points.inside);
    });

    test('nothing to say, nothing sent', () async {
      await settle();
      final files = server.tables['poul_fichiers']!.length;
      await settle();
      expect(server.tables['poul_fichiers']!.length, files);
    });

    test('the server only sees sealed files', () async {
      expect('${server.tables}', isNot(contains('Travail')));
    });
  });

  test('whatever is done on both sides, they end up alike', () async {
    for (var seed = 0; seed < 12; seed++) {
      final random = Random(seed);
      T pick<T>(List<T> of) => of[random.nextInt(of.length)];
      const names = ['A', 'B', 'C', 'D', 'E'];
      for (var round = 0; round < 6; round++) {
        for (final side in [plan, points]) {
          for (var n = random.nextInt(4); n > 0; n--) {
            final free = names.where((n) => !side.list.containsKey(n)).toList();
            final taken = side.list.keys.toList();
            switch (random.nextInt(6)) {
              case 0 when free.isNotEmpty:
                side.add(
                  pick(free),
                  pick([red, blue, green]),
                  ref: '$seed$round$n',
                );
              case 1 when free.isNotEmpty && taken.isNotEmpty:
                side.rename(pick(taken), pick(free));
              case 2 when taken.isNotEmpty:
                side.paint(pick(taken), pick([red, blue, green]));
              case 3 when taken.isNotEmpty:
                side.remove(pick(taken));
              case 4 when taken.length > 1:
                // As the apps allow: into a main one, and not when it has some.
                final name = pick(taken), into = pick(taken);
                if (name != into &&
                    !side.inside.containsKey(into) &&
                    !side.inside.containsValue(name)) {
                  side.put(name, into: into);
                }
              case 5 when taken.isNotEmpty:
                side.put(pick(taken));
            }
          }
          if (random.nextBool()) await side.sync();
        }
        await settle();
        expect(points.list, plan.list, reason: 'seed $seed, round $round');
        expect(points.inside, plan.inside, reason: 'seed $seed, round $round');
      }
    }
  });

  group('received, then stopped before it was noted', () {
    late String jardin;
    setUp(() async {
      points.add('Jardin', green);
      await points.sync();
      await plan.account.exchangePersonal();
      // Written in PoulPlan's own data, and nothing else.
      jardin = plan.compare().changes.single.ref;
    });

    void received(int at) => plan.own[jardin] = OwnCategory(
      jardin,
      name: 'Jardin',
      color: green,
      at: at,
    );
    int said() => plan.account.personal.all('category')[jardin]!['set']! as int;

    test('renamed elsewhere meanwhile: still one category', () async {
      received(said());
      points.rename('Jardin', 'Potager');
      await settle();
      expect(plan.list, {'Potager': green});
      expect(points.list, {'Potager': green});
    });

    test('changed here meanwhile: the others follow', () async {
      received(said() + 1);
      plan.rename('Jardin', 'Potager');
      plan.own[jardin] = OwnCategory(
        jardin,
        name: 'Potager',
        color: blue,
        at: said() + 1,
      );
      await settle();
      expect(points.list, {'Potager': blue});
      expect(plan.list, {'Potager': blue});
    });

    test('thrown away here meanwhile: gone everywhere', () async {
      plan.removed[jardin] = said() + 1;
      await settle();
      expect(plan.list, isEmpty);
      expect(points.list, isEmpty);
    });
  });

  test('a change carries its date: the same on every device', () async {
    points.add('Jardin', green);
    await points.sync();
    int said() =>
        points.account.personal.all('category').values.single['set']! as int;
    expect((await plan.sync()).single.at, said());
    points.rename('Jardin', 'Potager');
    await points.sync();
    expect((await plan.sync()).single.at, said());
    points.remove('Potager');
    await points.sync();
    final gone = (await plan.sync()).single;
    expect((gone.removed, gone.at), (true, said()));
  });

  test('the order they are shown in', () {
    String show(Map<String, String?> all) => categoryTree(
      all.entries,
      ref: (c) => c.key,
      parent: (c) => c.value,
    ).map((c) => '${c.inside ? '·' : ''}${c.category.key}').join(' ');
    expect(
      show({'A': null, 'c': 'B', 'B': null, 'a': 'A', 'b': 'A'}),
      'A ·a ·b B ·c',
    );
    // In something unknown, in itself, in one another: all of them are shown.
    expect(show({'A': '?', 'B': 'B', 'C': 'D', 'D': 'C'}), 'A B C D');
    expect(show({'A': null, 'B': 'A', 'C': 'B'}), 'A ·B C');
  });

  test('where things go when their category goes away', () {
    expect(categoryAfter(['Travail', 'Personnel']), 'Personnel');
    expect(categoryAfter(['Travail', 'Famille']), 'Famille');
    expect(categoryAfter([]), 'Personnel');
  });
}
