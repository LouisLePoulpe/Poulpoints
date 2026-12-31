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
      await tester.tap(find.text('Projets'));
      await tester.pumpAndSettle();
      final row = find.widgetWithText(PoulRow, 'Projet test');
      await tester.tap(
        find.descendant(
          of: row,
          matching: find.byTooltip('Supprimer ce projet'),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Annuler'));
      await tester.pumpAndSettle();
      expect(repo.data.projects, contains('Projet test'));
      await tester.tap(
        find.descendant(
          of: row,
          matching: find.byTooltip('Supprimer ce projet'),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Déplacer et supprimer le projet'));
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

  testWidgets('A colour is chosen for a project, kept, then automatic again', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    final db = await newDatabaseFactoryMemory().openDatabase('project-colour');
    final repo = ProjectRepository(DatabaseHandle(db));
    usePhone(tester);
    await tester.pumpWidget(PoulpointsApp(repository: repo));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Projets'));
    await tester.pumpAndSettle();
    final row = find.widgetWithText(PoulRow, 'Projet test');
    Color? shown() => tester.widget<PoulRow>(row).subject;
    Future<void> choose(Finder choice) async {
      await tester.tap(
        find.descendant(
          of: row,
          matching: find.byTooltip('Changer la couleur'),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(choice);
      await tester.pumpAndSettle();
    }

    final automatic = PoulSubjects.of('Projet test');
    expect(shown(), automatic);
    await choose(find.byTooltip('Bleu'));
    final blue = projectPalette.singleWhere((c) => c.$1 == 'Bleu').$2;
    expect(shown(), blue);
    expect(repo.data.projectColors, {'Projet test': blue.toARGB32()});
    // Its tasks too, for the widgets.
    expect(
      projectTasks([
        Task(id: 'b', title: 'Titre', list: 'Projet test'),
      ], repo.data.projectColors)['tasks'][0]['color'],
      PoulColors.light.tint(blue).toARGB32(),
    );
    await choose(find.text('Annuler'));
    expect(shown(), blue);
    await choose(find.text('Automatique'));
    expect(shown(), automatic);
    expect(repo.data.projectColors, isEmpty);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('A new project may have its colour at once', (tester) async {
    SharedPreferences.setMockInitialValues({});
    final db = await newDatabaseFactoryMemory().openDatabase('project-new');
    final repo = ProjectRepository(DatabaseHandle(db));
    usePhone(tester);
    await tester.pumpWidget(PoulpointsApp(repository: repo));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Projets'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Nouveau projet'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'Jardin');
    await tester.tap(find.byTooltip('Jaune'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Créer'));
    await tester.pumpAndSettle();
    expect(repo.data.projects, contains('Jardin'));
    expect(repo.data.projectColors.keys, ['Jardin']);
    await tester.pumpWidget(const SizedBox());
  });
}
