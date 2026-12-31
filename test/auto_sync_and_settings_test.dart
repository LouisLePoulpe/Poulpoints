import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:poulpoints/main.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sembast/sembast_memory.dart' hide Finder;
import 'package:poulpoints/storage/database_handle.dart';
import 'package:poulpoints/storage/task_repository.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late SettingsRepository repository;
  setUp(() async {
    repository = SettingsRepository(
      DatabaseHandle(
        await newDatabaseFactoryMemory().openDatabase('settings-ui'),
      ),
    );
  });
  tearDown(() => repository.close());

  test('Automatic retry intervals are bounded to avoid excess cloud usage', () {
    expect(cloudRetryDelay(0), const Duration(seconds: 15));
    expect(cloudRetryDelay(1), const Duration(seconds: 15));
    expect(cloudRetryDelay(2), const Duration(seconds: 30));
    expect(cloudRetryDelay(3), const Duration(seconds: 60));
    expect(cloudRetryDelay(4), const Duration(seconds: 120));
    expect(cloudRetryDelay(10), const Duration(seconds: 240));
  });

  testWidgets(
    'Desktop navigation is aligned and settings are a separate page',
    (tester) async {
      tester.view.physicalSize = const Size(1200, 900);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      SharedPreferences.setMockInitialValues({});
      await tester.pumpWidget(PoulpointsApp(repository: repository));
      await tester.pumpAndSettle();

      expect(find.byTooltip('Paramètres'), findsOneWidget);
      expect(find.text('Ancien serveur expérimental'), findsNothing);
      // The tabs of the phone, on the left, as in the other apps.
      final rail = find.byType(NavigationRail);
      Finder tab(String label) =>
          find.descendant(of: rail, matching: find.text(label));
      for (final label in ['À venir', 'Catégories', 'Bilan']) {
        expect(
          tester.getCenter(tab(label)).dx,
          moreOrLessEquals(tester.getCenter(tab('Aujourd’hui')).dx, epsilon: 1),
        );
      }
      // Every list stays within reach.
      await tester.tap(tab('Catégories'));
      await tester.pumpAndSettle();
      for (final list in ['Importantes', 'Terminées', 'Personnel', 'Travail']) {
        expect(find.text(list), findsOneWidget);
      }
      expect(find.text('Nouvelle catégorie'), findsOneWidget);
      await tester.tap(find.text('Travail'));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Retour'));
      await tester.pumpAndSettle();
      expect(find.text('Personnel'), findsOneWidget);

      await tester.tap(find.byTooltip('Paramètres'));
      await tester.pumpAndSettle();
      expect(find.text('Se connecter'), findsWidgets);
      expect(find.text('À propos'), findsOneWidget);
      expect(find.text('Version 0.12.1 (build 35)'), findsOneWidget);
      await tester.scrollUntilVisible(
        find.text('Sauvegardes'),
        110,
        scrollable: find.byType(Scrollable).last,
      );
      expect(find.text('Sauvegardes'), findsOneWidget);
      await tester.scrollUntilVisible(
        find.text('Ancien serveur expérimental'),
        110,
        scrollable: find.byType(Scrollable).last,
      );
      expect(find.text('Ancien serveur expérimental'), findsOneWidget);
      expect(find.text('Synchroniser avec l’ancien serveur'), findsOneWidget);
      await tester.scrollUntilVisible(
        find.text('Catégorie par défaut'),
        110,
        scrollable: find.byType(Scrollable).last,
      );
      expect(find.text('Catégorie par défaut'), findsOneWidget);
      await tester.scrollUntilVisible(
        find.text('Apparence'),
        110,
        scrollable: find.byType(Scrollable).last,
      );
      expect(find.text('Apparence'), findsOneWidget);
      expect(find.text('À venir'), findsWidgets);

      await tester.tap(find.text('À venir'));
      await tester.pumpAndSettle();
      expect(find.text('Ancien serveur expérimental'), findsNothing);
      expect(find.text('Sauvegardes'), findsNothing);
      await tester.pumpWidget(const SizedBox());
      await tester.pumpAndSettle();
    },
  );

  testWidgets('Chosen default project persists and new tasks use it', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1200, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    SharedPreferences.setMockInitialValues({});
    await tester.pumpWidget(PoulpointsApp(repository: repository));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Paramètres'));
    await tester.pumpAndSettle();
    // The settings ListView builds children lazily. First scroll until the
    // target text is BUILT; calling ensureVisible() before that throws
    // StateError: Bad state: No element.
    await tester.scrollUntilVisible(
      find.text('Catégorie par défaut'),
      150,
      scrollable: find.byType(Scrollable).last,
    );
    // The newly built tile may still be partially outside the viewport.
    final defaultProjectTile = find.widgetWithText(
      ListTile,
      'Catégorie par défaut',
    );
    await tester.ensureVisible(defaultProjectTile);
    await tester.pumpAndSettle();
    await tester.tap(defaultProjectTile);
    await tester.pumpAndSettle();
    expect(find.text('Choisir la catégorie par défaut'), findsOneWidget);
    await tester.tap(find.widgetWithText(SimpleDialogOption, 'Travail'));
    await tester.pumpAndSettle();
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getString('poulpoints_default_project_v1'), 'Travail');
    await tester.tap(find.text('À venir'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Nouvelle tâche'));
    await tester.pumpAndSettle();
    final listField = find.widgetWithText(
      DropdownButtonFormField<String>,
      'Catégorie',
    );
    expect(
      tester.widget<DropdownButtonFormField<String>>(listField).initialValue,
      'Travail',
    );
    await tester.pumpWidget(const SizedBox());
    await tester.pumpAndSettle();
  });
}

class SettingsRepository extends TaskRepository {
  SettingsRepository(super.handle);
  @override
  Future<TaskSnapshot> load(SharedPreferences prefs) async =>
      TaskSnapshot(tasks: [], projects: ['Personnel', 'Travail'], deleted: {});
}
