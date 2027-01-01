import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:poul_commun/poul_commun.dart';
import 'package:poulpoints/cloud/cloud_sync.dart';
import 'package:poulpoints/cloud/poul_cloud.dart';
import 'package:poulpoints/cloud/supabase_cloud.dart';
import 'package:poulpoints/models.dart';
import 'package:poulpoints/storage/database_handle.dart';
import 'package:poulpoints/storage/task_repository.dart';
import 'package:poulpoints/task_actions.dart';
import 'package:sembast/sembast_memory.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../poulapp/poul_synchro/test/fake_eurobase.dart';

PoulAccount accountOn(FakeEurobase server) => PoulAccount(
  Eurobase(server.url, FakeEurobase.key),
  MemoryAccountStore(),
  derive: (email, password) async =>
      AccountKey.fromPassword(email, password, iterations: 2),
)..open();

/// The tasks of one device and its account.
class Device {
  Device._(this.account, this.repository, this.now);

  static Future<Device> start(FakeEurobase server) async {
    final repository = TaskRepository(
      DatabaseHandle(await newDatabaseFactoryMemory().openDatabase('t')),
    );
    final now = await repository.load(await SharedPreferences.getInstance());
    return Device._(accountOn(server), repository, now);
  }

  final PoulAccount account;
  final TaskRepository repository;
  TaskSnapshot now;

  Task task(String id) => now.tasks.singleWhere((t) => t.id == id);
  List<String> get titles => [for (final t in now.tasks) t.title]..sort();

  Future<void> put(Task task) => _save(
    [
      for (final t in now.tasks)
        if (t.id != task.id) t,
      task,
    ],
    now.projects,
    {...now.deleted}..remove(task.id),
  );

  Future<void> delete(String id) => _save(
    [
      for (final t in now.tasks)
        if (t.id != id) t,
    ],
    now.projects,
    {...now.deleted, id: 1},
  );

  Future<void> projects(List<String> projects) =>
      _save(now.tasks, projects, now.deleted);

  /// As in the app: null for « Automatique ».
  Future<void> color(String project, int? color) => _save(
    now.tasks,
    now.projects,
    now.deleted,
    colors: {...now.projectColors, project: ?color}
      ..removeWhere((name, _) => name == project && color == null),
  );

  /// As in the app: null for a main one.
  Future<void> putIn(String project, String? parent) => repository.save(
    now = now.copyWith(
      projectParents: {
        for (final MapEntry(:key, :value) in now.projectParents.entries)
          if (key != project) key: value,
        project: ?parent,
      },
    ),
  );

  /// As in the app: null removes it.
  Future<void> rename(String project, String? name) =>
      repository.save(now = now.renameProjects({project: name}));

  Future<void> _save(
    List<Task> tasks,
    List<String> projects,
    Map<String, int> deleted, {
    Map<String, int>? colors,
  }) {
    now = TaskSnapshot(
      tasks: tasks,
      projects: projects,
      deleted: deleted,
      formerNames: now.formerNames,
      projectColors: {
        for (final MapEntry(:key, :value)
            in (colors ?? now.projectColors).entries)
          if (projects.contains(key)) key: value,
      },
      projectParents: now.projectParents,
    );
    return repository.save(now);
  }

  Future<void> sync([
    Future<CloudDecision> Function(CloudConflict)? resolve,
  ]) async {
    final result = await PoulCloud(account).synchronize(
      local: now,
      checkpoint: await repository.readCloudCheckpoint(),
      resolve: resolve,
    );
    await repository.saveCloud(now = result.snapshot, result.baseline.toJson());
  }

  Future<void> stop() async {
    await account.stop();
    await repository.close();
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late FakeEurobase server;
  final devices = <Device>[];
  Future<Device> device() async {
    final d = await Device.start(server);
    devices.add(d);
    return d;
  }

  setUp(() async {
    // The real network, for the imitation server on this computer.
    HttpOverrides.global = null;
    SharedPreferences.setMockInitialValues({});
    server = await FakeEurobase.start();
  });
  tearDown(() async {
    for (final d in devices) {
      await d.stop();
    }
    devices.clear();
    await server.stop();
  });

  /// Two devices of the same person.
  Future<(Device, Device)> pair() async {
    final a = await device(), b = await device();
    await a.account.create(
      email: 'lou@example.com',
      password: 'mot de passe',
      name: 'Lou',
    );
    await b.account.signIn('lou@example.com', 'mot de passe');
    return (a, b);
  }

  Task full(String id, String title) => Task(
    id: id,
    title: title,
    list: 'Maison',
    priority: true,
    dueDate: DateTime(2026, 11, 3, 9, 30),
    hasDueTime: true,
    reminderOffsets: const [0, 30],
    notes: 'La clé est chez le voisin',
    location: 'Garage',
    tags: const ['voiture'],
    recurrence: 'weekly',
    subtasks: const [
      Subtask(id: 's1', title: 'Appeler', done: true),
      Subtask(id: 's2', title: 'Payer'),
    ],
    updatedAt: 5,
  );

  test(
    'a task goes to the other device whole, and changes come back',
    () async {
      final (a, b) = await pair();
      await a.put(full('t', 'Garage'));
      await a.projects(['Personnel', 'Maison']);
      await a.sync();
      await b.sync();
      expect(b.titles, ['Garage']);
      expect(
        canonicalJson(b.task('t').toJson()),
        canonicalJson(a.task('t').toJson()),
      );
      expect(b.now.projects, contains('Maison'));

      // What is emptied is emptied there too.
      await b.put(
        Task(
          id: 't',
          title: 'Garage',
          list: 'Maison',
          done: true,
          updatedAt: 9,
        ),
      );
      await b.sync();
      await a.sync();
      expect(
        canonicalJson(a.task('t').toJson()),
        canonicalJson(b.task('t').toJson()),
      );
      expect(a.task('t').done, isTrue);
      expect(a.task('t').tags, isEmpty);

      await a.delete('t');
      await a.sync();
      await b.sync();
      expect(b.titles, isEmpty);
      expect(b.now.deleted, contains('t'));
    },
  );

  test('nothing readable reaches the server', () async {
    final (a, _) = await pair();
    await a.put(full('t', 'Rendez-vous secret'));
    await a.sync();
    expect(server.tables.toString(), isNot(contains('secret')));
    expect(server.tables.toString(), isNot(contains('voisin')));
  });

  test('two different changes to the same task both count', () async {
    final (a, b) = await pair();
    await a.put(full('t', 'Garage'));
    await a.sync();
    await b.sync();
    await a.put(a.task('t').copyWith(notes: 'Apporter le carnet'));
    await b.put(completeTask(b.task('t'), true));
    await a.sync();
    await b.sync();
    await a.sync();
    for (final d in [a, b]) {
      expect(d.task('t').notes, 'Apporter le carnet');
      expect(d.task('t').dueDate, DateTime.utc(2026, 11, 10, 9, 30));
    }
  });

  test('done on one device, noted on the other: the days done stay', () async {
    final (a, b) = await pair();
    await a.put(full('t', 'Garage'));
    await a.sync();
    await a.put(completeTask(a.task('t'), true));
    await a.sync();
    await b.sync();
    expect(b.task('t').doneDates, ['2026-11-03T09:30']);

    // Ticked on both before they met: done once, and nobody is asked.
    await a.put(completeTask(a.task('t'), true));
    await b.put(completeTask(b.task('t'), true));
    await a.sync();
    await b.sync();
    await a.sync();
    for (final d in [a, b]) {
      expect(d.task('t').doneDates, ['2026-11-03T09:30', '2026-11-10T09:30']);
      expect(d.task('t').dueDate, DateTime.utc(2026, 11, 17, 9, 30));
    }

    // The version before this one changes the task without knowing of them.
    await a.account.exchangeOwn(PoulCloud.app);
    final known = Map<String, dynamic>.from(a.task('t').toJson())
      ..remove('doneDates')
      ..['notes'] = 'Carnet';
    a.account.editOwn(
      PoulCloud.app,
      (own) => own.put('task', 't', {'notes': known['notes']}),
    );
    await a.account.exchangeOwn(PoulCloud.app);
    await b.sync();
    expect(b.task('t').notes, 'Carnet');
    expect(b.task('t').doneDates, hasLength(2));

    // The day given back is no longer done, anywhere.
    await b.put(b.task('t').copyWith(dueDate: DateTime(2026, 11, 3, 9)));
    await b.sync();
    await b.put(b.task('t').copyWith(dueDate: DateTime(2026, 11, 10, 9)));
    await b.sync();
    await a.sync();
    expect(a.task('t').doneDates, isEmpty);
    await b.sync();
    expect(b.task('t').doneDates, isEmpty);
  });

  test('the days done are joined, not chosen between', () {
    final base = {...full('t', 'Garage').toJson()};
    Task joined(List<String> was, List<String> here, List<String> there) =>
        PoulCloud.merge(
          {...base, 'doneDates': was},
          {...base, 'doneDates': here},
          {...base, 'doneDates': there},
        )!;
    expect(
      joined(['2026-10-01', '2026-10-08'], ['2026-10-08', '2026-10-15'], [
        '2026-10-01',
        '2026-10-08',
        '2026-10-22',
      ]).doneDates,
      ['2026-10-08', '2026-10-15', '2026-10-22'],
    );
  });

  test('the same thing changed twice: the person chooses', () async {
    final (a, b) = await pair();
    await a.put(full('t', 'Garage'));
    await a.sync();
    await b.sync();
    await a.put(a.task('t').copyWith(title: 'Garage du centre'));
    await b.put(b.task('t').copyWith(title: 'Garage du port'));
    await a.sync();
    await expectLater(b.sync(), throwsA(isA<CloudException>()));
    expect(b.titles, ['Garage du port'], reason: 'nothing lost meanwhile');

    final asked = <CloudConflict>[];
    await b.sync((conflict) async {
      asked.add(conflict);
      return CloudDecision.push;
    });
    expect(asked.single.remote!['title'], 'Garage du centre');
    await a.sync();
    expect(a.titles, ['Garage du port']);
  });

  test('changed here, deleted there: the change is kept', () async {
    final (a, b) = await pair();
    await a.put(full('t', 'Garage'));
    await a.put(full('u', 'Banque'));
    await a.sync();
    await b.sync();
    await a.delete('t');
    await a.put(a.task('u').copyWith(title: 'Banque, 14 h'));
    await b.put(b.task('t').copyWith(notes: 'Important'));
    await b.delete('u');
    await a.sync();
    await b.sync();
    await a.sync();
    for (final d in [a, b]) {
      expect(d.titles, ['Banque, 14 h', 'Garage']);
      expect(d.task('t').notes, 'Important');
    }
  });

  test('a project deleted there comes back with the task put in it', () async {
    final (a, b) = await pair();
    await a.projects(['Personnel', 'Jardin']);
    await a.sync();
    await b.sync();
    await a.projects(['Personnel']);
    await b.put(Task(id: 'g', title: 'Tondre', list: 'Jardin'));
    await a.sync();
    await b.sync();
    await a.sync();
    expect(a.now.projects, containsAll(['Personnel', 'Jardin']));
    expect(a.titles, ['Tondre']);
  });

  group('the colour of a project', () {
    const blue = 0xFF2F6BEA, green = 0xFF5B9A2B;

    test('chosen here, seen there, changed there, automatic again', () async {
      final (a, b) = await pair();
      await a.color('Travail', blue);
      await a.sync();
      await b.sync();
      expect(b.now.projectColors, {'Travail': blue});
      await b.color('Travail', green);
      await b.sync();
      await a.sync();
      expect(a.now.projectColors, {'Travail': green});
      await a.color('Travail', null);
      await a.sync();
      await b.sync();
      expect(b.now.projectColors, isEmpty);
      final sent = server.tables['poul_fichiers']!.length;
      await a.sync();
      await b.sync();
      expect(a.now.projectColors, isEmpty);
      expect(server.tables['poul_fichiers']!.length, sent);
    });

    test('two projects coloured on two devices: both count', () async {
      final (a, b) = await pair();
      await a.sync();
      await b.sync();
      await a.color('Travail', blue);
      await b.color('Personnel', green);
      await a.sync();
      await b.sync();
      await a.sync();
      expect(a.now.projectColors, {'Travail': blue, 'Personnel': green});
      expect(b.now.projectColors, a.now.projectColors);
    });

    test('the same project on two devices: the last to arrive, '
        'without asking', () async {
      final (a, b) = await pair();
      await a.sync();
      await b.sync();
      await a.color('Travail', blue);
      await b.color('Travail', green);
      await a.sync();
      await b.sync((_) => fail('nobody is asked for a colour'));
      await a.sync((_) => fail('nobody is asked for a colour'));
      expect(a.now.projectColors, {'Travail': green});
      expect(b.now.projectColors, a.now.projectColors);
    });

    test('a device that joins keeps the colours of the account', () async {
      final (a, b) = await pair();
      await a.color('Travail', blue);
      await a.sync();
      await b.color('Travail', green);
      await b.color('Personnel', green);
      await b.sync();
      expect(b.now.projectColors, {'Travail': blue, 'Personnel': green});
    });

    test('goes away with the project, and does not come back', () async {
      final (a, b) = await pair();
      await a.color('Travail', blue);
      await a.sync();
      await b.sync();
      await a.projects(['Personnel']);
      await a.sync();
      await b.sync();
      expect(b.now.projects, ['Personnel']);
      expect(b.now.projectColors, isEmpty);
      await b.projects(['Personnel', 'Travail']);
      await b.sync();
      await a.sync();
      expect(a.now.projects, contains('Travail'));
      expect(a.now.projectColors, isEmpty);
    });

    test('version 0.10 on another device neither sees nor loses it', () async {
      final (a, b) = await pair();
      await a.color('Travail', blue);
      await a.sync();
      // What 0.10 does: the same exchange, without anything about colours.
      Future<void> old() async {
        await b.account.exchangeOwn(PoulCloud.app);
        final result = await CloudSync.synchronize(
          cloud: PoulCloud(b.account),
          local: TaskSnapshot(
            tasks: b.now.tasks,
            projects: b.now.projects,
            deleted: b.now.deleted,
          ),
          baseline: switch (await b.repository.readCloudCheckpoint()) {
            final json? => CloudBaseline.fromJson(
              {...json}..remove('projectColors'),
            ),
            null => null,
          },
          merge: PoulCloud.merge,
        );
        await b.account.exchangeOwn(PoulCloud.app);
        await b.repository.saveCloud(
          b.now = result.snapshot,
          result.baseline.toJson()..remove('projectColors'),
        );
      }

      await old();
      await b.put(full('1', 'Changer le pneu'));
      await old();
      await a.sync();
      expect(a.titles, ['Changer le pneu']);
      expect(a.now.projectColors, {'Travail': blue});
      // Then that device is updated, and the first one chooses again.
      await a.color('Maison', green);
      await a.sync();
      await b.sync();
      expect(b.now.projectColors, {'Travail': blue, 'Maison': green});
    });

    test('changed during an exchange: the change stays', () {
      TaskSnapshot with_(Map<String, int> colors) => TaskSnapshot(
        tasks: [],
        projects: ['Personnel', 'Travail'],
        deleted: {},
        projectColors: colors,
      );
      final next = rebaseLocalEdits(
        with_({'Travail': blue}),
        with_({'Personnel': green}),
        with_({'Travail': blue}),
      );
      expect(next.projectColors, {'Personnel': green});
      expect(
        rebaseLocalEdits(
          with_({}),
          with_({}),
          with_({'Travail': blue}),
        ).projectColors,
        {'Travail': blue},
      );
    });
  });

  group('the categories of PoulPlan', () {
    const blue = 0xFF2F6BEA, green = 0xFF5B9A2B;
    late Device a, b;
    late PoulAccount plan;
    var rows = <String, OwnCategory>{};
    Map<String, int> colors() => {for (final c in rows.values) c.name: c.color};

    /// PoulPlan opens: it takes and gives.
    Future<void> planSync() async {
      await plan.exchangeOwn('plan');
      await plan.exchangePersonal();
      final step = plan.compareCategories(PoulApp.plan, rows.values);
      for (final c in step.changes) {
        rows.remove(c.ref);
        if (!c.removed) {
          rows[c.ref] = OwnCategory(
            c.ref,
            name: c.name,
            color: c.color,
            parent: c.parent,
          );
        }
      }
      step.commit();
      await plan.exchangePersonal();
      await plan.exchangeOwn('plan');
    }

    void planSets(String ref, String name, int color, {String? into}) =>
        rows[ref] = OwnCategory(ref, name: name, color: color, parent: into);

    setUp(() async {
      (a, b) = await pair();
      plan = accountOn(server);
      await plan.signIn('lou@example.com', 'mot de passe');
      rows = {};
      planSets('default-work', 'Travail', blue);
      planSets('default-family', 'Famille', green);
      await planSync();
      await a.put(Task(id: 't', title: 'Dossier', list: 'Travail'));
      await a.sync();
      await b.sync();
      await planSync();
    });
    tearDown(() => plan.stop());

    test('one list for both', () async {
      expect(a.now.projects.toSet(), {'Personnel', 'Travail', 'Famille'});
      expect(b.now.projects.toSet(), a.now.projects.toSet());
      expect(a.now.projectColors, {'Travail': blue, 'Famille': green});
      expect(colors(), {
        'Travail': blue,
        'Famille': green,
        'Personnel': PoulSubjects.of('Personnel').toARGB32(),
      });
      final sent = server.tables['poul_fichiers']!.length;
      for (final d in [a, b, a]) {
        await d.sync((_) => fail('nobody is asked'));
      }
      await planSync();
      expect(server.tables['poul_fichiers']!.length, sent);
    });

    test('renamed and painted here: the same one over there', () async {
      await a.rename('Travail', 'Boulot');
      await a.color('Famille', blue);
      await a.sync();
      await planSync();
      expect(rows['default-work']!.name, 'Boulot');
      expect(rows['default-family']!.color, blue);
      expect(rows, hasLength(3));
      await b.sync((_) => fail('nobody is asked'));
      expect(b.task('t').list, 'Boulot');
      // For the widgets of that device.
      expect(b.now.formerNames, {'Travail': 'Boulot'});
      expect(b.now.projects, isNot(contains('Travail')));
    });

    test('renamed there: the tasks follow, on both devices at once', () async {
      final before = a.task('t').updatedAt;
      planSets('default-work', 'Boulot', green);
      await planSync();
      await Future.wait([
        a.sync((_) => fail('nobody is asked')),
        b.sync((_) => fail('nobody is asked')),
      ]);
      await a.sync((_) => fail('nobody is asked'));
      await b.sync((_) => fail('nobody is asked'));
      for (final d in [a, b]) {
        expect(d.task('t').list, 'Boulot');
        expect(d.task('t').updatedAt, before);
        expect(d.now.projects.toSet(), {'Personnel', 'Boulot', 'Famille'});
        expect(d.now.projectColors['Boulot'], green);
        expect(d.now.formerNames, {'Travail': 'Boulot'});
      }
      await planSync();
      expect(rows, hasLength(3));
    });

    test('two names exchanged there: no task changes hands', () async {
      await a.put(Task(id: 'f', title: 'Vacances', list: 'Famille'));
      await a.sync();
      planSets('default-work', 'Famille', blue);
      planSets('default-family', 'Travail', green);
      await planSync();
      await a.sync();
      await b.sync();
      for (final d in [a, b]) {
        expect(d.task('t').list, 'Famille');
        expect(d.task('f').list, 'Travail');
        expect(d.now.projectColors['Famille'], blue);
      }
    });

    test('sub-categories, in both directions', () async {
      planSets('garden', 'Jardin', green, into: 'default-family');
      await planSync();
      await a.sync();
      await b.sync((_) => fail('nobody is asked'));
      for (final d in [a, b]) {
        expect(d.now.projectParents, {'Jardin': 'Famille'});
      }
      // The category it is in takes another name there, then here.
      planSets('default-family', 'Maison', green);
      await planSync();
      await a.sync();
      await b.sync();
      for (final d in [a, b]) {
        expect(d.now.projectParents, {'Jardin': 'Maison'});
      }
      await b.rename('Maison', 'Chez nous');
      await b.sync();
      await planSync();
      await a.sync();
      expect(a.now.projectParents, {'Jardin': 'Chez nous'});
      expect(rows['garden']!.parent, 'default-family');
      // Somewhere else, then nowhere.
      await b.putIn('Jardin', 'Travail');
      await b.sync();
      await planSync();
      expect(rows['garden']!.parent, 'default-work');
      await a.sync();
      expect(a.now.projectParents, {'Jardin': 'Travail'});
      await a.putIn('Jardin', null);
      await a.sync();
      await planSync();
      await b.sync();
      expect(rows['garden']!.parent, isNull);
      expect(b.now.projectParents, isEmpty);
      expect(b.now.projects, contains('Jardin'));
      // Nothing left to say.
      final sent = server.tables['poul_fichiers']!.length;
      for (final d in [a, b, a]) {
        await d.sync((_) => fail('nobody is asked'));
      }
      await planSync();
      expect(server.tables['poul_fichiers']!.length, sent);
    });

    test('put in one that takes another name at the same time', () async {
      await a.projects([...a.now.projects, 'Jardin']);
      await a.sync();
      await b.sync();
      await a.rename('Famille', 'Maison');
      await a.sync();
      await b.putIn('Jardin', 'Famille');
      await b.sync((_) => fail('nobody is asked'));
      await a.sync();
      await planSync();
      for (final d in [a, b]) {
        expect(d.now.projectParents, {'Jardin': 'Maison'});
      }
      expect(
        rows.values.singleWhere((c) => c.name == 'Jardin').parent,
        'default-family',
      );
    });

    test('a sub-category removed there: its tasks stay around it', () async {
      planSets('garden', 'Jardin', green, into: 'default-family');
      await planSync();
      await a.sync();
      await a.put(Task(id: 'g', title: 'Tondre', list: 'Jardin'));
      await a.sync();
      await b.sync();
      rows.remove('garden');
      await planSync();
      await a.sync();
      await b.sync();
      await a.sync((_) => fail('nobody is asked'));
      for (final d in [a, b]) {
        expect(d.task('g').list, 'Famille');
        expect(d.now.projects, isNot(contains('Jardin')));
      }
    });

    test('a device still in 0.12 does not undo them', () async {
      planSets('garden', 'Jardin', green, into: 'default-family');
      await planSync();
      await a.sync();
      // B, before its update, took the category and nothing of where it is.
      await b.sync();
      await b.repository.saveCloud(
        b.now = b.now.copyWith(projectParents: {}),
        {...(await b.repository.readCloudCheckpoint())!}
          ..remove('projectParents'),
      );
      await b.sync();
      await planSync();
      await a.sync();
      expect(b.now.projectParents, {'Jardin': 'Famille'});
      expect(a.now.projectParents, b.now.projectParents);
      expect(rows['garden']!.parent, 'default-family');
    });

    test('removed there: the tasks stay, elsewhere', () async {
      rows.remove('default-work');
      await planSync();
      await a.sync();
      await b.sync();
      await a.sync();
      for (final d in [a, b]) {
        expect(d.task('t').list, 'Personnel');
        expect(d.now.projects.toSet(), {'Personnel', 'Famille'});
      }
    });

    test('removed here: gone over there', () async {
      await a.rename('Travail', null);
      await a.sync();
      await planSync();
      expect(rows.keys, isNot(contains('default-work')));
      await b.sync();
      expect(b.now.projects, isNot(contains('Travail')));
    });

    test(
      'a task put meanwhile in a renamed one goes with the others',
      () async {
        await a.rename('Travail', 'Boulot');
        await a.sync();
        await b.put(Task(id: 'n', title: 'Facture', list: 'Travail'));
        await b.sync((_) => fail('nobody is asked'));
        expect(b.task('n').list, 'Boulot');
        expect(b.now.projects, isNot(contains('Travail')));
        await a.sync();
        expect(a.task('n').list, 'Boulot');
        await planSync();
        expect(rows, hasLength(3));
      },
    );

    test('a device that joins does not bring back a removed one', () async {
      await a.rename('Travail', null);
      await a.sync();
      final c = await device();
      await c.account.signIn('lou@example.com', 'mot de passe');
      expect(c.now.projects, contains('Travail'), reason: 'as installed');
      await c.sync((_) => fail('nobody is asked'));
      expect(c.now.projects.toSet(), {'Personnel', 'Famille'});
      await planSync();
      expect(colors().keys, isNot(contains('Travail')));
    });

    test('a colour chosen by a device still in 0.11 arrives there', () async {
      b.account.editOwn(
        'points',
        (own) => own.put('project', 'Travail', {'color': green}),
      );
      await b.account.exchangeOwn('points');
      await a.sync();
      await planSync();
      expect(colors()['Travail'], green);
    });

    test('without the common list, the tasks still go out', () async {
      // A file of the personal space is announced but not there yet.
      final space = a.account.personal.space.id;
      plan.edit((p) => p.put('profile', 'me', {'name': 'Louise'}));
      await plan.exchangePersonal();
      plan.edit((p) => p.put('profile', 'me', {'name': 'Lou'}));
      await plan.exchangePersonal();
      final files = server.tables['poul_fichiers']!;
      final hidden = files.entries.where(
        (f) =>
            f.value['espace_id'] == space &&
            '${f.value['nom']}'.startsWith(plan.personal.device),
      );
      expect(hidden.length, greaterThan(1));
      final kept = Map.of(files);
      final gone =
          (hidden.toList()..sort(
                (x, y) => '${x.value['nom']}'.compareTo('${y.value['nom']}'),
              ))
              .reversed
              .skip(1)
              .first
              .key;
      files.remove(gone);
      await a.put(Task(id: 'u', title: 'Urgent', list: 'Travail'));
      await a.sync();
      await b.sync();
      expect(b.titles, contains('Urgent'));
      files
        ..clear()
        ..addAll(kept);
      await a.sync();
      expect(a.now.projects, contains('Travail'));
    });
  });

  test('changed during an exchange that renames or removes', () {
    TaskSnapshot with_(
      List<String> projects, [
      List<Task> tasks = const [],
      Map<String, String> former = const {},
    ]) => TaskSnapshot(
      tasks: tasks,
      projects: projects,
      deleted: {},
      formerNames: former,
    );
    final started = with_(['Personnel', 'Travail', 'Jardin']);
    final next = rebaseLocalEdits(
      started,
      with_(started.projects, [
        Task(id: '1', title: 'Facture', list: 'Travail'),
        Task(id: '2', title: 'Semis', list: 'Jardin'),
      ]),
      with_(['Personnel', 'Boulot'], [], {'Travail': 'Boulot'}),
    );
    expect(next.projects.toSet(), {'Personnel', 'Boulot'});
    expect([for (final t in next.tasks) t.list], ['Boulot', 'Personnel']);
  });

  test('server away, then nothing is sent twice', () async {
    final (a, b) = await pair();
    await a.sync();
    server.down = true;
    await a.put(full('t', 'Garage'));
    await expectLater(a.sync(), throwsA(anything));
    expect(a.titles, ['Garage']);
    server.down = false;
    await a.sync();
    await b.sync();
    expect(b.titles, ['Garage']);
    final before = server.tables['poul_fichiers']!.length;
    await a.sync();
    await b.sync();
    expect(server.tables['poul_fichiers']!.length, before);
  });

  test('never mixed with the tasks of another account', () async {
    final a = await device();
    await a.account.create(
      email: 'lou@example.com',
      password: 'mot de passe',
      name: 'Lou',
    );
    await a.put(full('t', 'Garage'));
    await a.sync();
    await a.account.signOut();
    await a.account.create(
      email: 'max@example.com',
      password: 'mot de passe',
      name: 'Max',
    );
    await expectLater(
      a.sync(),
      throwsA(isA<CloudException>().having((e) => e.statusCode, 'status', 403)),
    );
    // After an erasure, the tasks are free again.
    await a.repository.forgetCloud();
    await a.sync();
    expect(a.titles, ['Garage']);
  });

  test('two devices alike through the previous server: nothing twice, '
      'nothing lost', () async {
    final (a, b) = await pair();
    for (final d in [a, b]) {
      for (final (id, title) in [
        ('1', 'Garage'),
        ('2', 'Pain'),
        ('5', 'Annulée'),
      ]) {
        await d.put(full(id, title));
      }
      await d.repository.saveCloud(
        d.now,
        CloudBaseline(
          identity: 'https://example.supabase.co|42',
          tasks: {
            for (final t in d.now.tasks)
              t.id: CloudBaselineEntry(canonicalJson(t.toJson()), 3),
          },
          projects: {'Personnel': CloudBaselineEntry('#active', 1)},
        ).toJson(),
      );
    }
    // Then each of them adds something before joining the account.
    await a.put(full('3', 'Piscine'));
    await b.put(full('4', 'Dentiste'));
    await b.put(b.task('2').copyWith(title: 'Pain complet'));
    await a.delete('5');
    for (var i = 0; i < 2; i++) {
      await a.sync();
      await b.sync();
    }
    for (final d in [a, b]) {
      expect(d.titles, ['Dentiste', 'Garage', 'Pain complet', 'Piscine']);
      expect(d.now.projects, containsAll(['Personnel']));
    }
  });

  test('a device that missed the last exchanges with the previous server '
      'does not bring old tasks back', () async {
    final (late, ahead) = await pair();
    Future<void> shared(Device d) => d.repository.saveCloud(
      d.now,
      CloudBaseline(
        identity: 'https://example.supabase.co|42',
        tasks: {
          for (final t in d.now.tasks)
            t.id: CloudBaselineEntry(canonicalJson(t.toJson()), 3),
        },
        projects: {'Personnel': CloudBaselineEntry('#active', 1)},
      ).toJson(),
    );
    final before = full('1', 'Garage');
    await late.put(before);
    await ahead.put(before);
    await shared(late);
    await ahead.put(before.copyWith(title: 'Garage mardi'));
    await shared(ahead);
    for (final d in [late, ahead, late]) {
      await d.sync();
    }
    expect(ahead.titles, ['Garage mardi']);
    expect(late.titles, ['Garage mardi']);
  });

  test('tasks that were on the previous server are sent to this one', () async {
    final (a, b) = await pair();
    await a.put(full('t', 'Garage'));
    await a.repository.saveCloud(
      a.now,
      CloudBaseline(
        identity: 'https://example.supabase.co|42',
        tasks: {
          't': CloudBaselineEntry(canonicalJson(a.task('t').toJson()), 3),
        },
        projects: {'Personnel': CloudBaselineEntry('#active', 1)},
      ).toJson(),
    );
    await a.sync();
    await b.sync();
    expect(b.titles, ['Garage']);
  });
}
