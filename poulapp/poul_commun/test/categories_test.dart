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
  Map<String, String> names = {};
  bool get byName => app == PoulApp.points;

  /// Name to colour.
  Map<String, int> get list => {for (final c in own.values) c.name: c.color};
  String ref(String name) => own.values.firstWhere((c) => c.name == name).ref;

  void add(String name, int color, {bool chosen = true, String? ref}) {
    final key = byName ? name : ref ?? 'local-$name';
    own[key] = OwnCategory(key, name: name, color: color, chosen: chosen);
  }

  void paint(String name, int color) {
    final key = ref(name);
    own[key] = OwnCategory(key, name: name, color: color);
  }

  void rename(String from, String to) {
    final old = own[ref(from)]!;
    if (!byName) {
      own[old.ref] = OwnCategory(old.ref, name: to, color: old.color);
      return;
    }
    own.remove(old.ref);
    add(to, old.color);
    for (final MapEntry(key: id, value: name) in names.entries) {
      if ((renamed[id] ?? name) == from) renamed[id] = to;
    }
  }

  void remove(String name) => own.remove(ref(name));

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
  );

  void apply(CategoryStep step) {
    // All at once: names may be exchanged.
    for (final c in step.changes) {
      if (c.removed || byName) own.remove(c.ref);
    }
    for (final c in step.changes) {
      if (c.removed) continue;
      final key = byName ? c.name : c.ref;
      own[key] = OwnCategory(key, name: c.name, color: c.color);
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
    for (var i = 0; i < 6; i++) {
      final a = await plan.sync(), b = await points.sync();
      if (a.isEmpty && b.isEmpty && i > 0) break;
      expect(i, lessThan(5), reason: 'They never agree: $a $b');
    }
    await plan.account.exchangePersonal();
    expect(plan.account.categoriesWaiting(PoulApp.plan), isFalse);
    expect(points.account.categoriesWaiting(PoulApp.points), isFalse);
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
            switch (random.nextInt(4)) {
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
            }
          }
          if (random.nextBool()) await side.sync();
        }
        await settle();
        expect(points.list, plan.list, reason: 'seed $seed, round $round');
      }
    }
  });

  test('where things go when their category goes away', () {
    expect(categoryAfter(['Travail', 'Personnel']), 'Personnel');
    expect(categoryAfter(['Travail', 'Famille']), 'Famille');
    expect(categoryAfter([]), 'Personnel');
  });
}
