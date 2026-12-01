import 'package:flutter_test/flutter_test.dart';
import 'package:poulpoints/deadline_status.dart';
import 'package:poulpoints/integration/projection.dart';
import 'package:poulpoints/models.dart';
import 'package:poulpoints/recurrence.dart';
import 'package:poulpoints/task_actions.dart';
import 'package:poulpoints/wall_time.dart';

// Voyage : une échéance à 09:00 doit rester à 09:00 quel que soit le fuseau
// de l'appareil, et ne jamais être réenregistrée décalée (sinon la synchro la
// propage partout). La suite complète est aussi lancée sous TZ=America/New_York
// et TZ=Pacific/Kiritimati (voir VALIDATION_0.8.8.md).
void main() {
  Task task(String due, {String recurrence = 'none'}) => Task.fromJson({
    'id': 't1',
    'title': 'Dentiste',
    'list': 'Personnel',
    'dueDate': due,
    'hasDueTime': true,
    'reminderOffsets': [0, 60],
    'recurrence': recurrence,
  });

  test('une date enregistrée garde son heure murale et son texte exact', () {
    final t = task('2026-11-25T09:00:00.000');
    expect(t.dueDate!.isUtc, isTrue, reason: 'heure murale, jamais convertie');
    expect((t.dueDate!.day, t.dueDate!.hour, t.dueDate!.minute), (25, 9, 0));
    // Même texte qu'avant : la signature de synchro ne change pas.
    expect(t.toJson()['dueDate'], '2026-11-25T09:00:00.000');
    expect(Task.fromJson(t.toJson()).toJson(), t.toJson());
  });

  test('une date locale (sélecteur, maintenant) devient l\'heure affichée', () {
    final t = Task(
      id: 'a',
      title: 'Appel',
      list: 'Personnel',
      dueDate: DateTime(2026, 12, 3, 18, 30),
      snoozedUntil: DateTime(2026, 12, 3, 18, 40),
    );
    expect(t.toJson()['dueDate'], '2026-12-03T18:30:00.000');
    expect(t.toJson()['snoozedUntil'], '2026-12-03T18:40:00.000');
    expect(t.copyWith(title: 'Rappel').dueDate, t.dueDate);
  });

  test('une ancienne date avec fuseau est ramenée à l\'heure locale', () {
    final instant = DateTime.utc(2026, 11, 25, 8);
    final local = instant.toLocal();
    final t = task(instant.toIso8601String());
    expect((t.dueDate!.day, t.dueDate!.hour), (local.day, local.hour));
    expect(t.toJson()['dueDate'], isNot(endsWith('Z')));
  });

  test('retard : comparé à l\'heure murale de l\'appareil', () {
    final t = task('2026-11-25T09:00:00.000');
    expect(isTaskOverdue(t, DateTime(2026, 11, 25, 8, 59)), isFalse);
    expect(isTaskOverdue(t, DateTime(2026, 11, 25, 9, 1)), isTrue);
    expect(overdueLabel(t, DateTime(2026, 11, 27, 7)), 'J+2');
    // « Maintenant » déjà mural : même résultat.
    expect(isTaskOverdue(t, DateTime.utc(2026, 11, 25, 9, 1)), isTrue);
  });

  test(
    'répétitions : l\'heure murale est conservée, même au changement d\'heure',
    () {
      // Passage à l'heure d'hiver en France le 25 octobre 2026.
      final daily = completeTask(
        task('2026-10-24T09:00:00.000', recurrence: 'daily'),
        true,
      );
      expect(daily.toJson()['dueDate'], '2026-10-25T09:00:00.000');
      final monthly = completeTask(
        task('2027-01-31T09:00:00.000', recurrence: 'monthly'),
        true,
      );
      expect(monthly.toJson()['dueDate'], '2027-02-28T09:00:00.000');
      const rule = RecurrenceRule(unit: 'weekly', days: [1, 3]);
      final next = rule.next(DateTime.utc(2026, 10, 24, 9));
      expect(next, DateTime.utc(2026, 10, 26, 9));
    },
  );

  test('Android reçoit les heures murales pour recalculer les rappels', () {
    final row =
        (projectTasks([task('2026-11-25T09:00:00.000')])['tasks'] as List)
                .single
            as Map;
    expect(row['dueLocal'], '2026-11-25T09:00:00.000');
    expect(row['remindLocals'], [
      '2026-11-25T08:00:00.000',
      '2026-11-25T09:00:00.000',
    ]);
    // Anciennes valeurs (compagnon KDE) : instants dans le fuseau actuel.
    expect(row['due'], DateTime(2026, 11, 25, 9).millisecondsSinceEpoch);
    expect(row['remindAts'], [
      DateTime(2026, 11, 25, 8).millisecondsSinceEpoch,
      DateTime(2026, 11, 25, 9).millisecondsSinceEpoch,
    ]);
  });

  test('wallToIso ne garde jamais de « Z »', () {
    expect(
      wallToIso(DateTime.utc(2026, 1, 2, 3, 4)),
      '2026-01-02T03:04:00.000',
    );
    expect(wallToIso(DateTime(2026, 1, 2, 3, 4)), '2026-01-02T03:04:00.000');
  });
}
