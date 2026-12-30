import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:poulpoints/models.dart';
import 'package:poulpoints/task_sections.dart';

void main() {
  final now = DateTime(2026, 12, 29, 14);
  Task task(
    String title, {
    int? day,
    int month = 12,
    int? hour,
    bool done = false,
    bool priority = false,
    DateTime? changed,
    List<Subtask> subtasks = const [],
  }) => Task(
    id: title,
    title: title,
    list: 'Maison',
    done: done,
    priority: priority,
    hasDueTime: hour != null,
    dueDate: day == null ? null : DateTime(2026, month, day, hour ?? 0),
    updatedAt: (changed ?? now).toUtc().microsecondsSinceEpoch,
    subtasks: subtasks,
  );
  Map<String?, List<String>> names(List<TaskSection> sections) => {
    for (final s in sections) s.title: [for (final t in s.tasks) t.title],
  };

  setUpAll(() => initializeDateFormatting('fr'));

  test('today: late, today, tomorrow, and what was finished today', () {
    final sections = todaySections([
      task('demain', day: 30),
      task('ce soir', day: 29, hour: 20),
      task('ce matin', day: 29, hour: 9),
      task('importante', day: 29, hour: 22, priority: true),
      task('hier', day: 28),
      task('plus tard', day: 31),
      task('sans date'),
      task('finie', day: 29, done: true),
      task('finie hier', done: true, changed: DateTime(2026, 12, 28, 23, 59)),
    ], now);
    expect(names(sections), {
      'En retard': ['hier'],
      null: ['importante', 'ce matin', 'ce soir'],
      'Demain': ['demain'],
      'Terminées': ['finie'],
    });
  });

  test('coming: nothing left to do is missing', () {
    final tasks = [
      task('hier', day: 28),
      task('aujourd’hui', day: 29),
      task('demain', day: 30),
      Task(id: 's', title: 'semaine', list: 'x', dueDate: DateTime(2027, 1, 4)),
      Task(id: 'p', title: 'tard', list: 'x', dueDate: DateTime(2027, 1, 5)),
      task('sans date'),
      task('finie', done: true),
    ];
    final sections = comingSections(tasks, now);
    expect(names(sections), {
      'En retard': ['hier'],
      'Aujourd’hui': ['aujourd’hui'],
      'Demain': ['demain'],
      'Cette semaine': ['semaine'],
      'Plus tard': ['tard'],
      'Sans date': ['sans date'],
    });
  });

  test('the line under a task', () {
    String line(Task t, {bool showDay = true}) =>
        taskSubtitle(t, now, showDay: showDay);
    expect(line(task('a')), 'Maison');
    expect(line(task('a', day: 29)), 'Maison, aujourd’hui');
    expect(line(task('a', day: 29), showDay: false), 'Maison');
    expect(line(task('a', day: 30, hour: 9)), 'Maison, demain 09:00');
    expect(
      line(
        task(
          'a',
          day: 29,
          hour: 16,
          subtasks: [
            Subtask(id: '1', title: 'x', done: true),
            Subtask(id: '2', title: 'y'),
          ],
        ),
        showDay: false,
      ),
      'Maison, 16:00, 1 étape sur 2',
    );
    expect(line(task('a', day: 24)), 'Maison, jeu. 24 déc.');
  });

  test('counts in words', () {
    expect(countLabel(0), 'Rien à faire');
    expect(countLabel(1), '1 tâche à faire');
    expect(countLabel(3, 2), '3 tâches à faire, 2 terminées');
    expect(countLabel(0, 1), 'Rien à faire, 1 terminée');
  });
}
