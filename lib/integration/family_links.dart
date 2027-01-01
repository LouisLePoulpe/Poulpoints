import 'package:poul_commun/poul_commun.dart';

import '../models.dart';
import '../wall_time.dart';

// The tasks the other apps may show, PoulPlan first: those with a date. Only
// the title, the date and « done » go out.

DateTime _recent(DateTime now) =>
    asWall(now).subtract(const Duration(days: 14));

/// What is left to do, and what was finished in the last two weeks.
List<FamilyLink> familyLinksOf(List<Task> tasks, DateTime now) {
  final recent = _recent(now);
  return [
    for (final task in tasks)
      if (task.dueDate case final due?)
        if (!task.done || due.isAfter(recent))
          _link(task, due, hasTime: task.hasDueTime, done: task.done),
  ];
}

/// What was done: the finished tasks that are older, and each time a repeated
/// task was done. They stay as long as the task is not deleted.
List<FamilyLink> pastLinksOf(List<Task> tasks, DateTime now) {
  final recent = _recent(now);
  return [
    for (final task in tasks) ...[
      if (task.dueDate case final due? when task.done && !due.isAfter(recent))
        _link(task, due, hasTime: task.hasDueTime, done: true),
      for (final day in task.doneDates)
        if (parseWall(day) case final at?)
          _link(task, at, hasTime: day.length > 10, done: true),
    ],
  ];
}

FamilyLink _link(
  Task task,
  DateTime at, {
  required bool hasTime,
  required bool done,
}) => FamilyLink(
  app: PoulApp.points,
  id: task.id,
  title: task.title,
  at: at,
  hasTime: hasTime,
  done: done,
);

/// All the devices of the person have the same tasks once synchronized: call
/// it only then.
void publishTasks(PoulAccount account, List<Task> tasks) {
  final now = DateTime.now();
  account.publishLinks(
    PoulApp.points,
    familyLinksOf(tasks, now),
    scope: 'compte',
    past: pastLinksOf(tasks, now),
  );
}
