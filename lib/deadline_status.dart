import 'models.dart';
import 'wall_time.dart';

/// A task for a day, without a time, is only late once that day is over.
/// Completed tasks are never displayed as overdue. Deadlines are wall-clock
/// times: 09:00 stays 09:00 whatever the device's time zone.
bool isTaskOverdue(Task task, DateTime now) {
  final due = task.dueDate;
  if (task.done || due == null) return false;
  final wall = asWall(now);
  return due.isBefore(
    task.hasDueTime ? wall : DateTime.utc(wall.year, wall.month, wall.day),
  );
}

/// Calendar-day difference (not elapsed 24-hour periods, which vary with DST).
/// On the due date itself, a passed deadline simply reads "En retard".
String? overdueLabel(Task task, DateTime now) {
  if (!isTaskOverdue(task, now)) return null;
  final deadline = asWall(task.dueDate!);
  final localNow = asWall(now);
  final dueDay = DateTime.utc(deadline.year, deadline.month, deadline.day);
  final today = DateTime.utc(localNow.year, localNow.month, localNow.day);
  final days = today.difference(dueDay).inDays;
  return days <= 0 ? 'En retard' : 'J+$days';
}
