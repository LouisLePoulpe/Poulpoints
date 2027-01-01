import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:poul_commun/poul_commun.dart';

import '../../poul_synchro/test/fake_eurobase.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late FakeEurobase server;
  late PoulAccount points, plan;

  PoulAccount app() => PoulAccount(
    Eurobase(server.url, FakeEurobase.key),
    MemoryAccountStore(),
    derive: (email, password) async =>
        AccountKey.fromPassword(email, password, iterations: 2),
  )..open();

  FamilyLink task(String id, {bool done = false, bool hasTime = true}) =>
      FamilyLink(
        app: PoulApp.points,
        id: id,
        title: 'Tâche $id',
        at: DateTime(2026, 12, 30, 15, 30),
        hasTime: hasTime,
        done: done,
      );

  /// What was published reaches the other app.
  Future<List<FamilyLink>> seen() async {
    final heard = plan.changes.first;
    await points.personal.sync(
      EurobaseStore(points.api, points.personal.space.id),
    );
    await plan.personal.sync(EurobaseStore(plan.api, plan.personal.space.id));
    heard.ignore();
    return plan.links()..sort((a, b) => a.id.compareTo(b.id));
  }

  setUp(() async {
    HttpOverrides.global = null;
    server = await FakeEurobase.start();
    points = app();
    plan = app();
    await points.create(
      email: 'lou@example.com',
      password: 'mot de passe',
      name: 'Lou',
    );
    await plan.signIn('lou@example.com', 'mot de passe');
  });
  tearDown(() async {
    await points.stop();
    await plan.stop();
    await server.stop();
  });

  test('published, ticked, deleted: the other app follows', () async {
    points.publishLinks(PoulApp.points, [
      task('a'),
      task('b|c', hasTime: false),
    ], scope: 'compte');
    var there = await seen();
    expect(there.map((l) => (l.app, l.id, l.title, l.hasTime, l.done)), [
      (PoulApp.points, 'a', 'Tâche a', true, false),
      (PoulApp.points, 'b|c', 'Tâche b|c', false, false),
    ]);
    expect(there.first.at, DateTime.utc(2026, 12, 30, 15, 30));
    expect(there.last.at, DateTime.utc(2026, 12, 30));

    points.publishLinks(PoulApp.points, [
      task('a', done: true),
    ], scope: 'compte');
    there = await seen();
    expect(there.single.done, isTrue);

    points.publishLinks(PoulApp.points, const [], scope: 'compte');
    expect(await seen(), isEmpty);
  });

  test('nothing to say: nothing is sent', () async {
    points.publishLinks(PoulApp.points, [task('a')], scope: 'compte');
    await seen();
    points.publishLinks(PoulApp.points, [task('a')], scope: 'compte');
    expect(points.personal.hasUnsent, isFalse);
  });

  test('a device alone only takes away what is its own', () async {
    points.publishLinks(PoulApp.pitance, [
      FamilyLink(
        app: PoulApp.pitance,
        id: '2026-12-30/lunch',
        title: 'Curry',
        at: DateTime(2026, 12, 30, 12, 30),
        hasTime: true,
        minutes: 60,
      ),
    ]);
    await seen();
    plan.publishLinks(PoulApp.pitance, const []);
    expect(plan.links().single.title, 'Curry');
    expect(plan.links().single.minutes, 60);
    expect(plan.links(except: PoulApp.pitance), isEmpty);

    // Then it joins a kitchen: what it had alone goes.
    points.publishLinks(PoulApp.pitance, const [], scope: 'cuisine');
    expect(await seen(), isEmpty);
  });

  FamilyLink dinner({
    bool cancelled = false,
    String title = 'Curry',
    String id = '2026-12-30/dinner',
  }) => FamilyLink(
    app: PoulApp.pitance,
    id: id,
    title: title,
    at: DateTime(2026, 12, 30, 19),
    hasTime: true,
    minutes: 60,
    cancelled: cancelled,
  );

  test('cancelled here: gone, even if another device announces it', () async {
    points.publishLinks(PoulApp.pitance, [dinner()]);
    await seen();
    plan.publishLinks(PoulApp.pitance, [dinner(title: 'Soupe')]);
    expect(plan.links().single.title, 'Soupe');

    plan.publishLinks(PoulApp.pitance, [dinner(cancelled: true)]);
    expect(plan.links(), isEmpty);
    // Nothing that an older version could show either.
    final mine = plan.personal
        .all('link')
        .entries
        .singleWhere((l) => l.key.contains(plan.personal.device));
    expect(mine.value['title'], isNull);

    // The other device, with the same meals as before, does not bring it back.
    await plan.personal.sync(EurobaseStore(plan.api, plan.personal.space.id));
    points.publishLinks(PoulApp.pitance, [dinner()]);
    expect(await seen(), isEmpty);

    plan.publishLinks(PoulApp.pitance, [dinner(title: 'Soupe')]);
    expect(plan.links().single.title, 'Soupe');
  });

  test('what a removed installation left goes, once', () async {
    // As the versions before this one wrote it, from an app since removed.
    points.edit(
      (p) => p.put('link', 'pitance|disparue|2027-01-02/lunch', {
        'title': 'Essai',
        'at': '2027-01-02T12:30',
        'min': 60,
        'done': false,
      }),
    );
    expect((await seen()).single.title, 'Essai');
    // An app that has nothing to say takes nothing away.
    plan.publishLinks(PoulApp.pitance, const []);
    expect(plan.links().single.title, 'Essai');
    plan.publishLinks(PoulApp.pitance, [dinner()]);
    expect(plan.links().single.title, 'Curry');

    // Another one still in use puts its own back, and it stays.
    points.publishLinks(PoulApp.pitance, [dinner(id: '2026-12-31/dinner')]);
    await seen();
    plan.publishLinks(PoulApp.pitance, [dinner()]);
    expect(plan.links(), hasLength(2));
  });

  test('without an account, nothing', () async {
    await plan.signOut();
    expect(plan.links(), isEmpty);
  });

  group('history', () {
    FamilyLink done(String id, DateTime at, {bool hasTime = false}) =>
        FamilyLink(
          app: PoulApp.points,
          id: id,
          title: 'Tâche $id',
          at: at,
          hasTime: hasTime,
          done: true,
        );
    void publish(List<FamilyLink> past) => points.publishLinks(
      PoulApp.points,
      [task('a')],
      scope: 'compte',
      past: past,
    );

    test('the same thing on several days, over several months', () async {
      final past = [
        done('b', DateTime(2026, 12, 2), hasTime: false),
        done('b', DateTime(2026, 12, 1, 9), hasTime: true),
        done('b', DateTime(2026, 11, 30)),
        done('c', DateTime(2024, 2, 29)),
      ];
      publish(past);
      expect((await seen()).toSet(), {task('a'), ...past});
      // The same again: nothing to send, whatever the order.
      publish(past.reversed.toList());
      expect(points.personal.hasUnsent, isFalse);
      // One more, one less.
      publish([...past.take(3), done('d', DateTime(2026, 12, 3))]);
      expect((await seen()).map((l) => (l.id, l.at.day)).toSet(), {
        ('a', 30),
        ('b', 2),
        ('b', 1),
        ('b', 30),
        ('d', 3),
      });
      publish([done('c', DateTime(2024, 2, 29))]);
      expect((await seen()).map((l) => l.id), ['a', 'c']);
    });

    test('a version that knows nothing of it leaves it alone', () async {
      publish([done('b', DateTime(2026, 11, 30))]);
      await seen();
      // Another scope, as that of a kitchen; and no history to tell.
      plan.publishLinks(PoulApp.pitance, const [], scope: 'cuisine');
      expect((await seen()).map((l) => l.id), ['a', 'b']);
      expect(points.links(except: PoulApp.points), isEmpty);
    });

    test('years of it stay light', () async {
      // Ten things every day for three years.
      publish([
        for (var day = 0; day < 3 * 365; day++)
          for (var n = 0; n < 10; n++) done('$n', DateTime(2024, 1, 1 + day)),
      ]);
      // On each device, once sent: about twenty bytes for each thing done.
      await seen();
      expect(points.personal.encode().length, lessThan(250000));
      final watch = Stopwatch()..start();
      expect(points.links(), hasLength(3 * 365 * 10 + 1));
      expect(watch.elapsedMilliseconds, lessThan(500));
    });
  });
}
