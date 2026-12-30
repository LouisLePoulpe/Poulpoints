import 'package:intl/intl.dart';

import 'models.dart';
import 'wall_time.dart';

/// Tasks under one heading. The first one of a screen needs no heading: the
/// title of the screen says it.
class TaskSection {
  const TaskSection(this.title, this.tasks);
  final String? title;
  final List<Task> tasks;
}

/// Important first, then by deadline; without a date, last.
int compareTasks(Task a, Task b) {
  if (a.priority != b.priority) return a.priority ? -1 : 1;
  final from = a.dueDate, to = b.dueDate;
  if (from == null && to == null) return 0;
  if (from == null) return 1;
  if (to == null) return -1;
  return from.compareTo(to);
}

DateTime _day(DateTime wall) => DateTime.utc(wall.year, wall.month, wall.day);

/// Days from today to the deadline; null without a date.
int? daysUntil(Task task, DateTime now) => task.dueDate == null
    ? null
    : _day(asWall(task.dueDate!)).difference(_day(asWall(now))).inDays;

bool isTaskToday(Task task, DateTime now) => daysUntil(task, now) == 0;

/// « Aujourd’hui »: what is late, today, tomorrow, then what was finished
/// today.
List<TaskSection> todaySections(List<Task> tasks, DateTime now) {
  final open = [
    for (final t in tasks)
      if (!t.done) t,
  ]..sort(compareTasks);
  List<Task> on(bool Function(int days) test) => [
    for (final t in open)
      if (daysUntil(t, now) case final days? when test(days)) t,
  ];
  return [
    TaskSection('En retard', on((d) => d < 0)),
    TaskSection(null, on((d) => d == 0)),
    TaskSection('Demain', on((d) => d == 1)),
    TaskSection('Terminées', [
      for (final t in tasks)
        if (t.done && finishedToday(t, now)) t,
    ]),
  ].where((s) => s.tasks.isNotEmpty).toList();
}

/// The date of the last change stands for the date it was ticked.
bool finishedToday(Task task, DateTime now) {
  if (!task.done || task.updatedAt == 0) return false;
  final at = DateTime.fromMicrosecondsSinceEpoch(task.updatedAt).toLocal();
  final here = now.toLocal();
  return at.year == here.year && at.month == here.month && at.day == here.day;
}

/// Everything left to do, by date.
List<TaskSection> comingSections(List<Task> tasks, DateTime now) {
  final open = [
    for (final t in tasks)
      if (!t.done) t,
  ]..sort(compareTasks);
  final groups = <String, List<Task>>{
    'En retard': [],
    'Aujourd’hui': [],
    'Demain': [],
    'Cette semaine': [],
    'Plus tard': [],
    'Sans date': [],
  };
  for (final task in open) {
    final days = daysUntil(task, now);
    final name = switch (days) {
      null => 'Sans date',
      < 0 => 'En retard',
      0 => 'Aujourd’hui',
      1 => 'Demain',
      < 7 => 'Cette semaine',
      _ => 'Plus tard',
    };
    groups[name]!.add(task);
  }
  return [
    for (final MapEntry(:key, :value) in groups.entries)
      if (value.isNotEmpty) TaskSection(key, value),
  ];
}

/// « 3 tâches à faire, 2 terminées ».
String countLabel(int open, [int done = 0]) {
  final left = switch (open) {
    0 => 'Rien à faire',
    1 => '1 tâche à faire',
    _ => '$open tâches à faire',
  };
  return done == 0 ? left : '$left, $done terminée${done > 1 ? 's' : ''}';
}

/// « Travail, 16:30, 2 étapes sur 3 ». [showDay] is off where the heading
/// already gives the day.
String taskSubtitle(Task task, DateTime now, {bool showDay = true}) {
  final due = task.dueDate;
  final steps = task.subtasks.length;
  final done = task.subtasks.where((s) => s.done).length;
  return [
    task.list,
    if (due != null) ?_when(due, task.hasDueTime, now, showDay),
    if (steps > 0) '$done étape${done > 1 ? 's' : ''} sur $steps',
  ].join(', ');
}

String? _when(DateTime due, bool hasTime, DateTime now, bool showDay) {
  final time = hasTime ? DateFormat('HH:mm').format(due) : null;
  if (!showDay) return time;
  final today = asWall(now);
  final day = switch (_day(due).difference(_day(today)).inDays) {
    -1 => 'hier',
    0 => 'aujourd’hui',
    1 => 'demain',
    _ => DateFormat(
      due.year == today.year ? 'EEE d MMM' : 'd MMM y',
      'fr',
    ).format(due),
  };
  return [day, ?time].join(' ');
}
