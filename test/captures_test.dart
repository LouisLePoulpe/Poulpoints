import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:poul_commun/testing.dart';
import 'package:poulpoints/main.dart';
import 'package:poulpoints/storage/database_handle.dart';
import 'package:poulpoints/storage/task_repository.dart';
import 'package:sembast/sembast_memory.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Pictures of the screens, to look at them:
/// `CAPTURES=build/captures flutter test test/captures_test.dart`.
void main() {
  final asked = Platform.environment['CAPTURES'] != null;
  setUpAll(() async {
    await loadPoulFonts();
    final file = File(
      '${Platform.environment['HOME']}/flutter/bin/cache/artifacts/'
      'material_fonts/Roboto-Regular.ttf',
    );
    if (file.existsSync()) {
      await (FontLoader('Roboto')..addFont(
            Future.value(ByteData.sublistView(file.readAsBytesSync())),
          ))
          .load();
    }
  });

  for (final dark in [false, true]) {
    testWidgets('captures ${dark ? 'dark' : 'light'}', skip: !asked, (
      tester,
    ) async {
      usePhone(tester);
      tester.platformDispatcher.platformBrightnessTestValue = dark
          ? Brightness.dark
          : Brightness.light;
      addTearDown(tester.platformDispatcher.clearAllTestValues);
      SharedPreferences.setMockInitialValues({});
      final today = DateTime.now();
      DateTime at(int days, [int hour = 0, int minute = 0]) =>
          DateTime(today.year, today.month, today.day + days, hour, minute);
      final now = today.toUtc().microsecondsSinceEpoch;
      final repository = _Demo(
        (await tester.runAsync(
          () async => DatabaseHandle(
            await newDatabaseFactoryMemory().openDatabase('captures-$dark'),
          ),
        ))!,
        TaskSnapshot(
          projects: ['Personnel', 'Travail', 'Maison', 'Santé'],
          deleted: {},
          projectColors: const {'Maison': 0xFFE0A800},
          tasks: [
            Task(
              id: '1',
              title: 'Arroser les plantes',
              list: 'Maison',
              dueDate: at(0, 23, 15),
              hasDueTime: true,
            ),
            Task(
              id: '2',
              title: 'Finir la présentation',
              list: 'Travail',
              priority: true,
              dueDate: at(0, 23, 30),
              hasDueTime: true,
              subtasks: [
                Subtask(id: 'a', title: 'Plan', done: true),
                Subtask(id: 'b', title: 'Images', done: true),
                Subtask(id: 'c', title: 'Relire'),
              ],
            ),
            Task(
              id: '4',
              title: 'Appeler le garage',
              list: 'Maison',
              dueDate: at(1, 10),
              hasDueTime: true,
            ),
            Task(
              id: '5',
              title: 'Préparer le week-end',
              list: 'Personnel',
              dueDate: at(1),
            ),
            Task(id: '6', title: 'Trier les photos', list: 'Personnel'),
            Task(
              id: '7',
              title: 'Confirmer le dentiste',
              list: 'Santé',
              done: true,
              updatedAt: now,
            ),
            Task(
              id: '8',
              title: 'Rendre les livres',
              list: 'Personnel',
              dueDate: at(-2),
            ),
          ],
        ),
      );
      await tester.pumpWidget(PoulpointsApp(repository: repository));
      await tester.pumpAndSettle();
      final folder = dark ? 'dark' : 'light';
      await capture(tester, '$folder/Aujourdhui');
      for (final tab in ['À venir', 'Catégories', 'Bilan']) {
        await tester.tap(find.text(tab).last);
        await tester.pumpAndSettle();
        await capture(tester, '$folder/${tab.replaceAll(' ', '-')}');
        if (tab != 'Catégories') continue;
        await tester.tap(find.byTooltip('Changer la couleur').first);
        await tester.pumpAndSettle();
        await capture(tester, '$folder/Couleur');
        await tester.tap(find.text('Annuler'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Nouvelle catégorie'));
        await tester.pumpAndSettle();
        await capture(tester, '$folder/Nouvelle-categorie');
        await tester.tap(find.text('Annuler'));
        await tester.pumpAndSettle();
      }
      await tester.tap(find.text('Aujourd’hui').last);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Finir la présentation'));
      await tester.pumpAndSettle();
      await capture(tester, '$folder/Detail');
      await tester.tapAt(const Offset(200, 40));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Nouvelle tâche'));
      await tester.pumpAndSettle();
      await capture(tester, '$folder/Nouvelle');
      await tester.tap(find.text('Annuler'));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Paramètres'));
      await tester.pumpAndSettle();
      await capture(tester, '$folder/Reglages');
      await tester.pumpWidget(const SizedBox());
      await tester.pumpAndSettle();
    });
  }
}

/// In memory, with always the same tasks.
class _Demo extends TaskRepository {
  _Demo(super.handle, this.demo);
  final TaskSnapshot demo;

  @override
  Future<TaskSnapshot> load(SharedPreferences prefs) async => demo;
  @override
  Future<void> save(TaskSnapshot snapshot) async {}
}
