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

  test('the history: older ones, and each time of a repeated one', () {
    final tasks = [
      Task(
        id: 'd',
        title: 'Vieille',
        list: 'Personnel',
        done: true,
        dueDate: DateTime(2024, 11, 20),
      ),
      Task(
        id: 'r',
        title: 'Méditer',
        list: 'Personnel',
        recurrence: 'daily',
        dueDate: DateTime(2026, 12, 31, 7),
        hasDueTime: true,
        doneDates: const ['2026-12-30T07:00', '2025-12-29'],
      ),
      Task(id: 'x', title: 'Sans date', list: 'Personnel', done: true),
    ];
    final now = DateTime(2026, 12, 30, 9);
    expect(
      pastLinksOf(
        tasks,
        now,
      ).map((l) => (l.id, l.title, l.at, l.hasTime, l.done)),
      [
        ('d', 'Vieille', DateTime.utc(2024, 11, 20), false, true),
        ('r', 'Méditer', DateTime.utc(2025, 12, 29), false, true),
        ('r', 'Méditer', DateTime.utc(2026, 12, 30, 7), true, true),
      ],
    );
    expect(familyLinksOf(tasks, now).single.at, DateTime.utc(2026, 12, 31, 7));
  });

  test('finished: always in one list, never in both', () {
    for (var day = 1; day <= 31; day++) {
      final task = Task(
        id: 'a',
        title: 'a',
        list: 'Maison',
        done: true,
        dueDate: DateTime(2026, 12, day),
      );
      final now = DateTime(2026, 12, 30, 9);
      expect(
        [
          ...familyLinksOf([task], now),
          ...pastLinksOf([task], now),
        ],
        hasLength(1),
        reason: '$day',
      );
    }
  });
}
