import 'package:poul_commun/poul_commun.dart';

import '../models.dart';
import '../wall_time.dart';

/// The tasks the other apps may show, PoulPlan first: those with a date.
/// Only the title, the date and « done » go out; finished ones stay two weeks.
List<FamilyLink> familyLinksOf(List<Task> tasks, DateTime now) {
  final recent = asWall(now).subtract(const Duration(days: 14));
  return [
    for (final task in tasks)
      if (task.dueDate case final due?)
        if (!task.done || due.isAfter(recent))
          FamilyLink(
            app: PoulApp.points,
            id: task.id,
            title: task.title,
            at: due,
            hasTime: task.hasDueTime,
            done: task.done,
          ),
  ];
}

/// All the devices of the person have the same tasks once synchronized: call
/// it only then.
void publishTasks(PoulAccount account, List<Task> tasks) =>
    account.publishLinks(
      PoulApp.points,
      familyLinksOf(tasks, DateTime.now()),
      scope: 'compte',
    );
