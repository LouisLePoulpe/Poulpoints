import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:poul_commun/poul_commun.dart';
import 'package:poul_commun/testing.dart';

Widget points(BuildContext context) => PoulScaffold(
  appBar: PoulHeader(
    app: PoulApp.points,
    title: 'Aujourd’hui',
    subtitle: '3 tâches à faire, 2 terminées',
    textScale: MediaQuery.textScalerOf(context).scale(1),
    onFamily: () {},
    onAccount: () {},
    look: const PoulpeLook({
      'color': 'coral',
      'hair': 'curly',
      'glasses': 'round',
    }),
    actions: [
      IconButton(onPressed: () {}, icon: const Icon(Icons.search_rounded)),
      IconButton(onPressed: () {}, icon: const Icon(Icons.tune_rounded)),
    ],
  ),
  floatingActionButton: FloatingActionButton(
    onPressed: () {},
    child: const Icon(Icons.add_rounded),
  ),
  bottomNavigationBar: PoulNavBar(
    selectedIndex: 0,
    onSelected: (_) {},
    destinations: const [
      NavigationDestination(
        icon: Icon(Icons.check_circle_outline_rounded),
        label: 'Aujourd’hui',
      ),
      NavigationDestination(
        icon: Icon(Icons.arrow_forward_rounded),
        label: 'À venir',
      ),
      NavigationDestination(
        icon: Icon(Icons.folder_outlined),
        label: 'Projets',
      ),
      NavigationDestination(
        icon: Icon(Icons.bar_chart_rounded),
        label: 'Bilan',
      ),
    ],
  ),
  body: PoulList(
    padding: const EdgeInsets.fromLTRB(16, 10, 16, 90),
    children: [
      PoulRow(
        title: 'Arroser les plantes',
        subtitle: 'Maison, 15:00',
        subject: PoulSubjects.home,
        done: false,
        onChecked: (_) {},
        from: PoulApp.plan,
        trailing: const Icon(Icons.star_border_rounded),
      ),
      PoulRow(
        title: 'Finir la présentation',
        subtitle: 'Travail, 16:30, 2 étapes sur 3',
        subject: PoulSubjects.work,
        done: false,
        onChecked: (_) {},
      ),
      const PoulSection('Terminées', detail: '2 tâches'),
      PoulRow(
        title: 'Confirmer le dentiste',
        subject: PoulSubjects.health,
        done: true,
        dense: true,
        onChecked: (_) {},
      ),
      const PoulCard(
        title: 'Charges',
        child: PoulBar(.6, label: 'Charges'),
      ),
      Wrap(
        spacing: 8,
        runSpacing: 8,
        children: [
          FilledButton(onPressed: () {}, child: const Text('Enregistrer')),
          const FilledButton(onPressed: null, child: Text('Indisponible')),
          OutlinedButton(onPressed: () {}, child: const Text('Annuler')),
          TextButton(onPressed: () {}, child: const Text('Plus tard')),
          FilterChip(
            label: const Text('Maison'),
            selected: true,
            onSelected: (_) {},
          ),
          FilterChip(
            label: const Text('Travail'),
            selected: false,
            onSelected: (_) {},
          ),
          Switch(value: true, onChanged: (_) {}),
          Switch(value: false, onChanged: (_) {}),
          Checkbox(value: true, onChanged: (_) {}),
          Checkbox(value: false, onChanged: (_) {}),
          SegmentedButton(
            segments: const [
              ButtonSegment(value: 1, label: Text('Clair')),
              ButtonSegment(value: 2, label: Text('Sombre')),
            ],
            selected: const {1},
            onSelectionChanged: (_) {},
          ),
        ],
      ),
      const SizedBox(height: 10),
      const TextField(
        decoration: InputDecoration(labelText: 'Nom', hintText: 'Ex. courses'),
      ),
    ],
  ),
);

void main() {
  setUpAll(loadPoulFonts);

  for (final brightness in Brightness.values) {
    for (final scale in [1.0, 2.0]) {
      testWidgets('main screen, ${brightness.name}, text x$scale', (
        tester,
      ) async {
        usePhone(tester);
        await tester.pumpWidget(
          MaterialApp(
            debugShowCheckedModeBanner: false,
            theme: poulTheme(brightness),
            home: MediaQuery(
              data: MediaQueryData(
                size: const Size(390, 844),
                padding: const EdgeInsets.only(top: 24),
                textScaler: TextScaler.linear(scale),
              ),
              child: const Builder(builder: points),
            ),
          ),
        );
        await tester.pumpAndSettle();
        await capture(tester, 'commun-${brightness.name}-x${scale.round()}');
        expect(tester.takeException(), isNull);
      });
    }

    testWidgets('family, ${brightness.name}', (tester) async {
      usePhone(tester);
      await tester.pumpWidget(
        MaterialApp(
          debugShowCheckedModeBanner: false,
          theme: poulTheme(brightness),
          home: const FamilyPage(current: PoulApp.plan),
        ),
      );
      await tester.pumpAndSettle();
      await capture(tester, 'famille-${brightness.name}');
      expect(find.text('Tu es ici'), findsOneWidget);
    });
  }

  testWidgets('a secondary screen has the line under its bar', (tester) async {
    usePhone(tester);
    await tester.pumpWidget(
      MaterialApp(
        debugShowCheckedModeBanner: false,
        theme: poulTheme(Brightness.light),
        home: Builder(
          builder: (context) => PoulScaffold(
            appBar: AppBar(title: const Text('Réglages')),
            body: PoulList(
              children: [
                ListTile(
                  leading: const Icon(Icons.group_outlined),
                  title: const Text('Foyer'),
                  subtitle: const Text('2 personnes'),
                  trailing: const Icon(Icons.chevron_right_rounded),
                  onTap: () {},
                ),
                SwitchListTile(
                  value: true,
                  onChanged: (_) {},
                  title: const Text('Rappels'),
                ),
                TextButton(
                  onPressed: () => showDialog<void>(
                    context: context,
                    builder: (_) => AlertDialog(
                      title: const Text('Supprimer ?'),
                      content: const Text('La tâche sera effacée.'),
                      actions: [
                        TextButton(
                          onPressed: () {},
                          child: const Text('Annuler'),
                        ),
                        FilledButton(
                          onPressed: () {},
                          child: const Text('Supprimer'),
                        ),
                      ],
                    ),
                  ),
                  child: const Text('Ouvrir'),
                ),
              ],
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Ouvrir'));
    await tester.pumpAndSettle();
    await capture(tester, 'commun-secondaire');
  });
}
