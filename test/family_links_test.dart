import 'package:flutter_test/flutter_test.dart';
import 'package:poulpoints/integration/family_links.dart';
import 'package:poulpoints/models.dart';

void main() {
  test('only the title, the date and « done » of dated tasks go out', () {
    final links = familyLinksOf([
      Task(
        id: 'a',
        title: 'Arroser',
        list: 'Maison',
        notes: 'Secret',
        location: 'Balcon',
        dueDate: DateTime(2026, 12, 30, 15),
        hasDueTime: true,
      ),
      Task(id: 'b', title: 'Lire', list: 'Personnel'),
      Task(
        id: 'c',
        title: 'Rendre',
        list: 'Personnel',
        done: true,
        dueDate: DateTime(2026, 12, 20),
      ),
      Task(
        id: 'd',
        title: 'Vieille',
        list: 'Personnel',
        done: true,
        dueDate: DateTime(2026, 11, 20),
      ),
      Task(
        id: 'e',
        title: 'En retard',
        list: 'Personnel',
        dueDate: DateTime(2026, 11, 20),
      ),
    ], DateTime(2026, 12, 30, 9));
    expect(links.map((l) => (l.id, l.title, l.at, l.hasTime, l.done)), [
      ('a', 'Arroser', DateTime.utc(2026, 12, 30, 15), true, false),
      ('c', 'Rendre', DateTime.utc(2026, 12, 20), false, true),
      ('e', 'En retard', DateTime.utc(2026, 11, 20), false, false),
    ]);
  });
}
