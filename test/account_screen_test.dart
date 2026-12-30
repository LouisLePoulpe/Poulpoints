import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:poul_commun/poul_commun.dart';
import 'package:poulpoints/main.dart';
import 'package:poulpoints/storage/database_handle.dart';
import 'package:poulpoints/storage/task_repository.dart';
import 'package:sembast/sembast_memory.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../poulapp/poul_synchro/test/fake_eurobase.dart';
import 'poul_cloud_test.dart' show accountOn;

/// The real screen, signed in, with another device beside it.
void main() {
  testWidgets('tasks come and go by themselves', (tester) async {
    HttpOverrides.global = null;
    tester.view.physicalSize = const Size(420, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    SharedPreferences.setMockInitialValues({});

    late FakeEurobase server;
    late PoulAccount here, there;
    late TaskRepository repository;
    await tester.runAsync(() async {
      server = await FakeEurobase.start();
      repository = TaskRepository(
        DatabaseHandle(await newDatabaseFactoryMemory().openDatabase('s')),
      );
      here = accountOn(server);
      there = accountOn(server);
      await here.create(
        email: 'lou@example.com',
        password: 'mot de passe',
        name: 'Lou',
      );
      await there.signIn('lou@example.com', 'mot de passe');
      // From now on it follows by itself.
      await there.exchangeOwn('points');
    });

    /// Lets the network and the clock of the screen go on until [done].
    Future<void> until(bool Function() done, String what) async {
      for (var i = 0; i < 60 && !done(); i++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 20)),
        );
        await tester.pump(const Duration(milliseconds: 300));
      }
      expect(done(), isTrue, reason: what);
    }

    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pumpWidget(
      PoulpointsApp(repository: repository, account: here),
    );
    await until(
      () => find.byTooltip('Nouvelle tâche').evaluate().isNotEmpty,
      'the list is shown',
    );
    expect(find.byType(PersonPoulpe), findsOneWidget);

    // From here to there.
    final title = find.widgetWithText(TextFormField, 'Que faut-il faire ?');
    await tester.tap(find.byTooltip('Nouvelle tâche'));
    await until(() => title.evaluate().isNotEmpty, 'the editor is open');
    await tester.enterText(title, 'Sortir le chien');
    await tester.tap(find.text('Enregistrer'));
    await until(() => title.evaluate().isEmpty, 'the editor is closed');
    await until(
      () => titles(there).contains('Sortir le chien'),
      'the task reached the other device',
    );

    // The other apps of the family see it too, and that it is done.
    Iterable<bool> seen() => [
      for (final link in there.links())
        if (link.title == 'Sortir le chien') link.done,
    ];
    await until(() => seen().length == 1, 'the other apps know the task');
    expect(seen(), [false]);
    await tester.tap(find.bySemanticsLabel('Terminer « Sortir le chien »'));
    await until(() => seen().single, 'the other apps see it done');

    // From there to here, without touching anything.
    await tester.runAsync(() async {
      there.editOwn(
        'points',
        (own) => own.put('task', 'x', {
          '_deleted': false,
          'title': 'Acheter du pain',
          'list': 'Maison',
          'when': {'done': false, 'hasDueTime': false},
        }),
      );
      await there.exchangeOwn('points');
    });
    await tester.tap(find.text('À venir'));
    await until(
      () => find.text('Acheter du pain').evaluate().isNotEmpty,
      'the other device’s task is shown',
    );

    await tester.pumpWidget(const SizedBox());
    await tester.runAsync(() async {
      await here.stop();
      await there.stop();
      await server.stop();
    });
    // The connections kept for later are closed after 15 seconds.
    await tester.pump(const Duration(seconds: 20));
  });
}

/// What a device has in its copy of the space.
Set<Object?> titles(PoulAccount account) {
  final own = account.own('points');
  return {
    for (final (type, id) in own.known)
      if (type == 'task') own.get(type, id)?['title'],
  };
}
