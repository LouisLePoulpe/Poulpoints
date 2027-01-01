import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:poulpoints/wall_time.dart';
import 'package:poulpoints/recurrence.dart';
import 'package:poulpoints/main.dart';
import 'package:poulpoints/task_actions.dart';
import 'package:poulpoints/task_editor.dart' hide completeTask;

void main() {
  group('the days a repeated task was done', () {
    final daily = Task(
      id: 'm',
      title: 'Méditer',
      list: 'Personnel',
      recurrence: 'daily',
      dueDate: DateTime(2026, 12, 30, 7),
      hasDueTime: true,
    );

    test('kept each time, with their hour', () {
      final task = completeTask(completeTask(daily, true), true);
      expect(task.dueDate, DateTime.utc(2027, 1, 1, 7));
      expect(task.doneDates, ['2026-12-30T07:00', '2026-12-31T07:00']);
      expect(completeTask(daily.copyWith(hasDueTime: false), true).doneDates, [
        '2026-12-30',
      ]);
      // Changed, saved, read again: still there.
      final saved = jsonDecode(jsonEncode(task.copyWith(title: 'x').toJson()));
      expect(Task.fromJson(saved as Map<String, dynamic>).doneDates, [
        '2026-12-30T07:00',
        '2026-12-31T07:00',
      ]);
      expect(daily.toJson(), isNot(contains('doneDates')));
    });

    test('passed over: no trace', () {
      final task = skipOccurrence(completeTask(daily, true));
      expect(task.dueDate, DateTime.utc(2027, 1, 1, 7));
      expect(task.doneDates, ['2026-12-30T07:00']);
    });

    test('done on the day it was moved to', () {
      final moved = moveOccurrence(daily, DateTime(2027, 1, 2, 8));
      expect(completeTask(moved, true).doneDates, ['2027-01-02T08:00']);
    });

    test('ticked by mistake, its day given back: not done any more', () {
      final task = completeTask(
        daily,
        true,
      ).copyWith(dueDate: DateTime(2026, 12, 30, 18));
      expect(task.doneDates, isEmpty);
      expect(completeTask(task, true).doneDates, ['2026-12-30T18:00']);
    });

    test('a task done once has its own date', () {
      final once = daily.copyWith(recurrence: 'none');
      expect(completeTask(once, true).doneDates, isEmpty);
    });
  });
  test('Every two days across year boundary preserves time', () {
    expect(
      const RecurrenceRule(interval: 2).next(DateTime(2026, 12, 31, 17, 45)),
      DateTime(2027, 1, 2, 17, 45),
    );
  });
  test('Monday Tuesday and every two weeks', () {
    const rule = RecurrenceRule(unit: 'weekly', days: [2, 1], interval: 2);
    expect(rule.next(DateTime(2026, 10, 12, 9)), DateTime(2026, 10, 13, 9));
    expect(rule.next(DateTime(2026, 10, 13, 9)), DateTime(2026, 10, 26, 9));
    expect(
      rule.next(DateTime(2026, 10, 12), inclusive: true),
      DateTime(2026, 10, 12),
    );
  });
  test('First Saturday and last weekday, including initial alignment', () {
    const rule = RecurrenceRule(
      unit: 'monthly',
      monthMode: 'ordinal',
      ordinal: 1,
      weekday: 6,
    );
    expect(rule.next(DateTime(2026, 10, 13, 15)), DateTime(2026, 11, 7, 15));
    expect(rule.next(DateTime(2026, 11, 7, 15)), DateTime(2026, 12, 5, 15));
    expect(
      rule.next(DateTime(2026, 11, 7), inclusive: true),
      DateTime(2026, 11, 7),
    );
    expect(
      const RecurrenceRule(
        unit: 'monthly',
        monthMode: 'ordinal',
        ordinal: -1,
        weekday: 1,
      ).next(DateTime(2026, 10, 1)),
      DateTime(2026, 10, 26),
    );
  });
  test('Monthly interval and day 31 retain original rule after February', () {
    const rule = RecurrenceRule(unit: 'monthly', monthDay: 31);
    final february = rule.next(DateTime(2028, 1, 31));
    expect(february, DateTime(2028, 2, 29));
    expect(rule.next(february), DateTime(2028, 3, 31));
    expect(
      const RecurrenceRule(
        unit: 'monthly',
        interval: 3,
        monthDay: 15,
      ).next(DateTime(2026, 11, 15)),
      DateTime(2027, 2, 15),
    );
  });
  test('Task JSON and updates retain rule and advance occurrence', () {
    const rule = RecurrenceRule(unit: 'weekly', days: [1, 2]);
    final task = Task(
      id: 'a',
      title: 'Test',
      list: 'Personnel',
      recurrence: 'custom',
      recurrenceRule: rule,
      dueDate: DateTime(2026, 10, 12, 10),
      hasDueTime: true,
    );
    final restored = Task.fromJson(
      jsonDecode(jsonEncode(task.toJson())) as Map<String, dynamic>,
    ).copyWith(notes: 'Note');
    expect(restored.recurrenceRule!.toJson(), rule.toJson());
    expect(
      completeTask(restored, true).dueDate,
      asWall(DateTime(2026, 10, 13, 10)),
    );
    expect(
      () => RecurrenceRule.fromJson({...rule.toJson(), 'interval': 0}),
      throwsFormatException,
    );
  });
  testWidgets('Custom monthly rule saves and reopens on narrow screen', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(430, 850);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    Task? result;
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => Scaffold(
            body: TextButton(
              onPressed: () async {
                result = await showDialog<Task>(
                  context: context,
                  builder: (_) => TaskEditor(
                    existing:
                        result ??
                        Task(
                          id: 'a',
                          title: 'Samedi',
                          list: 'Personnel',
                          dueDate: DateTime(2026, 10, 13),
                        ),
                    lists: const ['Personnel'],
                    initialList: 'Personnel',
                  ),
                );
              },
              child: const Text('Ouvrir'),
            ),
          ),
        ),
      ),
    );
    Future<void> tapText(String text) async {
      await tester.ensureVisible(find.text(text).last);
      await tester.pumpAndSettle();
      await tester.tap(find.text(text).last);
      await tester.pumpAndSettle();
    }

    await tapText('Ouvrir');
    await tapText('Aucune');
    await tapText('Personnalisée…');
    await tapText('Jours');
    await tapText('Mois');
    final monthly = find.widgetWithText(
      DropdownButtonFormField<String>,
      'Règle mensuelle',
    );
    await tester.ensureVisible(monthly);
    await tester.pumpAndSettle();
    await tester.tap(monthly);
    await tester.pumpAndSettle();
    await tapText('Jour de la semaine');
    await tapText('Enregistrer');
    expect(result!.recurrenceRule!.label, 'Chaque mois, le premier samedi');
    expect(result!.dueDate, asWall(DateTime(2026, 11, 7)));
    await tapText('Ouvrir');
    await tester.ensureVisible(find.text('Chaque mois, le premier samedi'));
    expect(find.text('Chaque mois, le premier samedi'), findsOneWidget);
    await tapText('Annuler');
    expect(tester.takeException(), isNull);
  });
}
