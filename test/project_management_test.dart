import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sembast/sembast_memory.dart' hide Finder;
import 'package:poul_commun/poul_commun.dart';
import 'package:poul_commun/testing.dart';
import 'package:poulpoints/integration/projection.dart';
import 'package:poulpoints/main.dart';
import 'package:poulpoints/project_colors.dart';
import 'package:poulpoints/storage/task_repository.dart';
import 'package:poulpoints/storage/database_handle.dart';

class ProjectRepository extends TaskRepository {
  ProjectRepository(super.handle);
  TaskSnapshot data = TaskSnapshot(
    tasks: [
      Task(
        id: 'a',
        title: 'À conserver',
        list: 'Projet test',
        done: true,
        notes: 'Notes',
        tags: ['maison'],
      ),
    ],
    projects: ['Personnel', 'Projet test'],
    deleted: {},
  );
  @override
  Future<TaskSnapshot> load(SharedPreferences prefs) async => data;
  @override
  Future<void> save(TaskSnapshot snapshot) async {
    data = snapshot;
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  testWidgets(
    'Project removal confirms relocation and preserves completed task fields',
    (tester) async {
      SharedPreferences.setMockInitialValues({});
      final db = await newDatabaseFactoryMemory().openDatabase('project-ui');
      final repo = ProjectRepository(DatabaseHandle(db));
      tester.view.physicalSize = const Size(1400, 1000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      await tester.pumpWidget(PoulpointsApp(repository: repo));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Catégories'));
      await tester.pumpAndSettle();
      final row = find.widgetWithText(PoulRow, 'Projet test');
      await tester.tap(
        find.descendant(
          of: row,
          matching: find.byTooltip('Supprimer cette catégorie'),
        ),
      );
      await tester.pumpAndSettle();
      // Without an account, nothing is said about PoulPlan.
      expect(find.textContaining('PoulPlan'), findsNothing);
      await tester.tap(find.text('Annuler'));
      await tester.pumpAndSettle();
      expect(repo.data.projects, contains('Projet test'));
      await tester.tap(
        find.descendant(
          of: row,
          matching: find.byTooltip('Supprimer cette catégorie'),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Déplacer et supprimer'));
      await tester.pumpAndSettle();
      expect(repo.data.projects, ['Personnel']);
      expect(repo.data.tasks.single.list, 'Personnel');
      expect(repo.data.tasks.single.done, true);
      expect(repo.data.tasks.single.notes, 'Notes');
      expect(repo.data.tasks.single.tags, ['maison']);
      await tester.pumpWidget(const SizedBox());
      await tester.pumpAndSettle();
      await repo.close();
    },
  );

  testWidgets('A category changes its colour, then its name', (tester) async {
    SharedPreferences.setMockInitialValues({
      'poulpoints_default_project_v1': 'Projet test',
    });
    final db = await newDatabaseFactoryMemory().openDatabase('category-edit');
    final repo = ProjectRepository(DatabaseHandle(db));
    usePhone(tester);
    await tester.pumpWidget(PoulpointsApp(repository: repo));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Catégories'));
    await tester.pumpAndSettle();
    Color? shown(String name) =>
        tester.widget<PoulRow>(find.widgetWithText(PoulRow, name)).subject;
    Future<void> edit(
      String name, {
      String? to,
      String? color,
      String then = 'Enregistrer',
    }) async {
      await tester.tap(
        find.descendant(
          of: find.widgetWithText(PoulRow, name),
          matching: find.byTooltip('Modifier cette catégorie'),
        ),
      );
      await tester.pumpAndSettle();
      if (to != null) await tester.enterText(find.byType(TextField), to);
      if (color != null) await tester.tap(find.byTooltip(color));
      await tester.pumpAndSettle();
      await tester.tap(find.text(then));
      await tester.pumpAndSettle();
    }

    expect(shown('Projet test'), PoulSubjects.of('Projet test'));
    await edit('Projet test');
    expect(repo.data.projectColors, isEmpty, reason: 'nothing was chosen');
    await edit('Projet test', color: 'Bleu');
    final blue = projectPalette.singleWhere((c) => c.$1 == 'Bleu').$2;
    expect(shown('Projet test'), blue);
    expect(repo.data.projectColors, {'Projet test': blue.toARGB32()});
    // Its tasks too, for the widgets.
    expect(
      projectTasks([
        Task(id: 'b', title: 'Titre', list: 'Projet test'),
      ], repo.data.projectColors)['tasks'][0]['color'],
      PoulColors.light.tint(blue).toARGB32(),
    );
    await edit('Projet test', color: 'Rouge', then: 'Annuler');
    expect(shown('Projet test'), blue);

    await edit('Projet test', to: ' personnel ');
    expect(find.text('Cette catégorie existe déjà'), findsOneWidget);
    await tester.tap(find.text('Annuler'));
    await tester.pumpAndSettle();
    await edit('Projet test', to: 'Jardin');
    expect(shown('Jardin'), blue);
    expect(repo.data.projects.toSet(), {'Personnel', 'Jardin'});
    final task = repo.data.tasks.single;
    expect((task.list, task.notes), ('Jardin', 'Notes'));
    expect(task.tags, ['maison']);
    expect(projectSnapshot(repo.data)['renamed'], {'Projet test': 'Jardin'});

    // Still the default one, by its new name.
    await tester.tap(find.byIcon(Icons.add).last);
    await tester.pumpAndSettle();
    expect(find.text('Jardin'), findsWidgets);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('A sub-category, from its creation to its removal', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    final db = await newDatabaseFactoryMemory().openDatabase('inside');
    final repo = ProjectRepository(DatabaseHandle(db));
    usePhone(tester, size: const Size(390, 900));
    await tester.pumpWidget(PoulpointsApp(repository: repo));
    await tester.pumpAndSettle();
    Future<void> hub() async {
      await tester.tap(find.text('Catégories').last);
      await tester.pumpAndSettle();
    }

    Finder on(String name, String tooltip) => find.descendant(
      of: find.widgetWithText(PoulRow, name),
      matching: find.byTooltip(tooltip),
    );
    await hub();
    await tester.tap(on('Projet test', 'Ajouter une sous-catégorie'));
    await tester.pumpAndSettle();
    expect(find.text('Nouvelle sous-catégorie'), findsOneWidget);
    await tester.enterText(find.byType(TextField).last, 'Jardin');
    await tester.tap(find.text('Créer'));
    await tester.pumpAndSettle();
    expect(repo.data.projectParents, {'Jardin': 'Projet test'});
    // Of the colour of the one it is in.
    expect(
      repo.data.projectColors['Jardin'],
      PoulSubjects.of('Projet test').toARGB32(),
    );

    // A task put in it is also seen from the category it is in.
    repo.data = repo.data.copyWith(
      tasks: [
        ...repo.data.tasks,
        Task(id: 'g', title: 'Tondre', list: 'Jardin'),
      ],
    );
    await tester.pumpWidget(const SizedBox());
    await tester.pumpWidget(PoulpointsApp(repository: repo));
    await tester.pumpAndSettle();
    await hub();
    expect(on('Jardin', 'Ajouter une sous-catégorie'), findsNothing);
    final main = tester.getRect(find.widgetWithText(PoulRow, 'Projet test'));
    final inside = tester.getRect(find.widgetWithText(PoulRow, 'Jardin'));
    expect(inside.left, main.left + 24);
    expect(inside.top, greaterThan(main.top));
    await capture(tester, 'sous-categories');
    await tester.tap(find.text('Projet test'));
    await tester.pumpAndSettle();
    expect(find.text('Tondre'), findsOneWidget);

    // With some inside, it stays a main one.
    await hub();
    await tester.tap(on('Projet test', 'Modifier cette catégorie'));
    await tester.pumpAndSettle();
    expect(find.textContaining('reste une catégorie principale'), findsOne);
    await tester.tap(find.text('Annuler'));
    await tester.pumpAndSettle();

    // Removed: its tasks go around it.
    await tester.tap(on('Jardin', 'Supprimer cette catégorie'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Déplacer et supprimer'));
    await tester.pumpAndSettle();
    expect(repo.data.projectParents, isEmpty);
    expect(repo.data.tasks.singleWhere((t) => t.id == 'g').list, 'Projet test');
    await tester.pumpWidget(const SizedBox());
    await db.close();
  });

  testWidgets('A new category may have its colour at once', (tester) async {
    SharedPreferences.setMockInitialValues({});
    final db = await newDatabaseFactoryMemory().openDatabase('project-new');
    final repo = ProjectRepository(DatabaseHandle(db));
    usePhone(tester);
    await tester.pumpWidget(PoulpointsApp(repository: repo));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Catégories'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Nouvelle catégorie'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Créer'));
    await tester.pumpAndSettle();
    expect(find.text('Le nom est obligatoire'), findsOneWidget);
    // Also the name of a view: not mixed up with it.
    await tester.enterText(find.byType(TextField), 'Importantes');
    await tester.tap(find.byTooltip('Jaune'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Créer'));
    await tester.pumpAndSettle();
    expect(repo.data.projects, contains('Importantes'));
    expect(repo.data.projectColors.keys, ['Importantes']);
    expect(find.text('Rien à afficher ici'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });
}
