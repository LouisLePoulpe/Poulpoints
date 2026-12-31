import 'package:poul_commun/poul_commun.dart';

import '../models.dart';
import '../project_colors.dart';
import '../storage/task_repository.dart';
import '../wall_time.dart';

/// All that the widgets and the native reminders receive.
Map<String, dynamic> projectSnapshot(TaskSnapshot snapshot) => {
  ...projectTasks(snapshot.tasks, snapshot.projectColors),
  // For a widget that shows one category: which ones exist, and what those
  // that changed their name are called now.
  'lists': [...snapshot.projects]..sort(),
  'renamed': snapshot.formerNames,
};

/// Tasks handed to the widgets and the native reminders.
///
/// Deadlines are wall-clock times (09:00 stays 09:00 abroad). The epoch values
/// (`due`, `remindAt(s)`) are computed in the device's current zone for older
/// readers (KDE companion); Android recomputes them from the `*Local` fields
/// whenever the zone changes, so reminders and widgets follow the traveller.
Map<String, dynamic> projectTasks(
  List<Task> tasks, [
  Map<String, int> projectColors = const {},
]) {
  final active = tasks.where((t) => !t.done).toList()
    ..sort((a, b) {
      final priority = (b.priority ? 1 : 0).compareTo(a.priority ? 1 : 0);
      if (priority != 0) return priority;
      final aDue = a.dueDate, bDue = b.dueDate;
      final due = aDue == null || bDue == null
          ? (aDue == null ? 1 : 0).compareTo(bDue == null ? 1 : 0)
          : aDue.compareTo(bDue);
      return due != 0 ? due : a.id.compareTo(b.id);
    });
  Map<String, dynamic> project(Task t) {
    final color = projectColor(t.list, projectColors);
    final due = t.dueDate;
    final reminders = <DateTime>{
      if (due != null)
        for (final minutes in t.reminders)
          due.subtract(Duration(minutes: minutes)),
      ?t.snoozedUntil,
    }.toList()..sort();
    final first = due != null && t.reminders.isNotEmpty
        ? due.subtract(Duration(minutes: t.reminders.first))
        : t.snoozedUntil;
    return {
      'id': t.id,
      'title': t.title,
      'list': t.list,
      'color': PoulColors.light.tint(color).toARGB32(),
      'colorNight': PoulColors.dark.tint(color).toARGB32(),
      'revision': t.updatedAt.toString(),
      'due': due == null ? null : wallToEpochMs(due),
      'dueLocal': due == null ? null : wallToIso(due),
      'hasDueTime': t.hasDueTime,
      'remindAts': [for (final at in reminders) wallToEpochMs(at)],
      'remindLocals': [for (final at in reminders) wallToIso(at)],
      'remindAt': first == null ? null : wallToEpochMs(first),
    };
  }

  return {
    // Fields are only added: the KDE companion requires version 1.
    'version': 1,
    'publishedAt': DateTime.now().millisecondsSinceEpoch,
    'tasks': [for (final t in active) project(t)],
  };
}
