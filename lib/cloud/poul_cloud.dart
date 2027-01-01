import 'dart:convert';

import 'package:poul_commun/poul_commun.dart';

import '../models.dart';
import '../project_colors.dart';
import '../storage/task_repository.dart' show TaskSnapshot;
import 'cloud_sync.dart';
import 'supabase_cloud.dart' show CloudException;
import 'task_cloud.dart';

/// [TaskCloud] over the person's own encrypted space on the PoulApp server.
///
/// The space is a copy on this device, exchanged by
/// [PoulAccount.exchangeOwn] before and after the merge: everything here is
/// immediate and works without network.
class PoulCloud implements TaskCloud {
  PoulCloud(this.account);

  static const app = 'points';
  static const _types = {
    'poulpoints_task_records': 'task',
    'poulpoints_project_records': 'project',
  };

  /// These only make sense together: a reminder needs a date, and finishing a
  /// repeated task moves its date. They travel as one field.
  static const _together = {
    'done',
    'dueDate',
    'hasDueTime',
    'reminderMinutes',
    'reminderOffsets',
    'recurrence',
    'recurrenceRule',
    'occurrenceAnchor',
    'snoozedUntil',
    'attachmentCycle',
  };

  final PoulAccount account;

  Replica get _space => account.own(app);

  @override
  bool get signedIn => account.signedIn;

  @override
  String get identity => 'poulapp|${_space.space.id}';

  @override
  Future<void> checkAccess() async {
    if (!signedIn) throw const CloudException('Compte PoulApp non connecté.');
  }

  /// What was last exchanged, out of what the storage remembers. Those of
  /// another PoulApp account are never mixed with this one's.
  CloudBaseline? baseline(Map<String, dynamic>? checkpoint) {
    if (checkpoint == null) return null;
    final saved = CloudBaseline.fromJson(checkpoint);
    if (saved.identity == identity) return saved;
    if (!saved.identity.startsWith('poulapp|')) return _moved(saved);
    throw const CloudException(
      'Les tâches de cet appareil viennent d’un autre compte PoulApp. '
      'Reconnecte ce compte-là, ou efface les données de PoulPoints.',
      statusCode: 403,
    );
  }

  /// Tasks that came from the previous server. What is not in this space yet
  /// is new to it; for the rest, two devices that shared a task there know
  /// which of them changed it since, and nobody is asked to choose for
  /// nothing.
  CloudBaseline _moved(CloudBaseline saved) => CloudBaseline(
    identity: identity,
    tasks: {
      for (final MapEntry(key: id, value: entry) in saved.tasks.entries)
        if (_row('poulpoints_task_records', id) case final row?)
          id: _isOlder(row, entry)
              // That device had missed the last exchanges: ours is newer.
              ? CloudBaselineEntry(
                  canonicalJson(row['payload']),
                  row['revision'] as int,
                )
              : entry,
    },
    projects: {
      for (final MapEntry(key: id, value: entry) in saved.projects.entries)
        if (_row('poulpoints_project_records', id) != null) id: entry,
    },
  );

  static bool _isOlder(Map<String, dynamic> row, CloudBaselineEntry entry) {
    if (row['deleted'] == true || !entry.signature.startsWith('{')) {
      return false;
    }
    int date(Object? task) =>
        ((task! as Map)['updatedAt'] as num?)?.toInt() ?? 0;
    return date(row['payload']) < date(jsonDecode(entry.signature));
  }

  /// One whole synchronization: what the other devices wrote, the merge, then
  /// what is new here.
  Future<CloudSyncResult> synchronize({
    required TaskSnapshot local,
    required Map<String, dynamic>? checkpoint,
    Future<CloudDecision> Function(CloudConflict)? resolve,
  }) => _exchange(() async {
    final last = baseline(checkpoint);
    return _withCategories(
      _withLooks(
        await CloudSync.synchronize(
          cloud: this,
          local: local,
          baseline: last,
          resolve: resolve,
          merge: merge,
        ),
        local,
        last,
      ),
      last?.categories ?? const {},
    );
  });

  /// Then the same list as in PoulPlan: what changed there since [last] comes
  /// in, what changed here goes out.
  Future<CloudSyncResult> _withCategories(
    CloudSyncResult result,
    Map<String, String> last,
  ) async {
    try {
      await account.exchangePersonal();
    } on AccountException {
      // Something is still on its way: next time.
      return _named(result, last);
    }
    // A task put here in a category that another device had renamed: it goes
    // with the others, and the old name does not come back.
    final agreed = account.agreedCategories(PoulApp.points);
    final late = {
      for (final MapEntry(key: id, value: old) in last.entries)
        if (result.snapshot.projects.contains(old) &&
            !agreed.containsValue(old))
          if (agreed[id] case final name?
              when result.snapshot.projects.contains(name))
            old: name,
    };
    final here = result.snapshot.renameProjects(late);
    final step = account.compareCategories(
      PoulApp.points,
      [
        for (final p in here.projects)
          OwnCategory(
            p,
            name: p,
            color: projectColor(p, here.projectColors).toARGB32(),
            chosen: here.projectColors.containsKey(p),
            parent: here.projectParents[p],
          ),
      ],
      byName: true,
      renamed: {
        for (final MapEntry(key: id, value: name) in last.entries)
          if (!here.projects.contains(name)) id: ?here.formerNames[name],
      },
    );
    if (step.changes.isNotEmpty || late.isNotEmpty) {
      // Written like any other change made here.
      final changed = _changed(here, step.changes);
      result = _withLooks(
        await CloudSync.synchronize(
          cloud: this,
          local: changed,
          baseline: result.baseline,
          merge: merge,
        ),
        changed,
        result.baseline,
      );
    }
    step.commit();
    // First, so that the other devices never see one without the other.
    if (account.personal.hasUnsent) await account.exchangePersonal();
    // Renamed by another device of the person: its tasks came with the new
    // name, but a widget of this one may still know the former.
    final names = {
      for (final MapEntry(key: id, value: old) in last.entries)
        if (step.names[id] case final name? when name != old)
          if (!result.snapshot.projects.contains(old)) old: name,
    };
    return _named(
      CloudSyncResult(result.snapshot.renameProjects(names), result.baseline),
      step.names,
    );
  }

  static TaskSnapshot _changed(
    TaskSnapshot here,
    List<CategoryChange> changes,
  ) {
    final next = here.renameProjects({
      for (final c in changes)
        if (here.projects.contains(c.ref))
          if (c.removed) c.ref: null else if (c.name != c.ref) c.ref: c.name,
    });
    return next.copyWith(
      projects: {
        ...next.projects,
        for (final c in changes)
          if (!c.removed) c.name,
      }.toList(),
      projectColors: {
        ...next.projectColors,
        for (final c in changes)
          if (!c.removed) c.name: c.color,
      },
      projectParents: {
        for (final MapEntry(key: name, value: parent)
            in next.projectParents.entries)
          if (!changes.any((c) => !c.removed && c.name == name)) name: parent,
        for (final c in changes)
          if (!c.removed) c.name: ?c.parent,
      },
    );
  }

  static CloudSyncResult _named(
    CloudSyncResult result,
    Map<String, String> categories,
  ) => CloudSyncResult(
    result.snapshot,
    CloudBaseline(
      identity: result.baseline.identity,
      tasks: result.baseline.tasks,
      projects: result.baseline.projects,
      projectColors: result.baseline.projectColors,
      projectParents: result.baseline.projectParents,
      categories: categories,
    ),
  );

  /// The colours of the projects and what each one is in, once the projects
  /// are the same on both sides: what was chosen in [here] since [last] goes
  /// out, the rest comes in. Nobody is asked anything for them. A device that
  /// joins, without [last], keeps those of the account.
  CloudSyncResult _withLooks(
    CloudSyncResult result,
    TaskSnapshot here,
    CloudBaseline? last,
  ) {
    final projects = result.snapshot.projects;
    final agreed = account.agreedCategories(PoulApp.points);
    // Another device may have given it another name meanwhile.
    String? current(String name) => projects.contains(name)
        ? name
        : [
            for (final MapEntry(key: id, value: old)
                in (last?.categories ?? const <String, String>{}).entries)
              if (old == name) ?agreed[id],
          ].firstOrNull;
    Map<String, T> settle<T extends Object>(
      String field,
      Map<String, T> own,
      Map<String, T>? last,
      Map<String, T> Function(Map<String, T>) valid,
    ) {
      final there = <String, T>{
        for (final project in projects)
          if (_space.get('project', project)?[field] case final T value)
            project: value,
      };
      final settled = valid({
        for (final project in projects)
          project:
              ?(last == null
                  ? there[project] == null
                  : own[project] != last[project])
              ? own[project]
              : there[project],
      });
      for (final project in projects) {
        if (settled[project] == there[project]) continue;
        account.editOwn(
          app,
          (own) => own.put('project', project, {field: settled[project]}),
        );
      }
      return settled;
    }

    final colors = settle(
      'color',
      here.projectColors,
      last?.projectColors,
      (all) => all,
    );
    final parents = settle(
      'parent',
      here.projectParents,
      last?.projectParents,
      (all) => TaskSnapshot.settledParents(projects, {
        for (final MapEntry(key: name, value: parent) in all.entries)
          name: ?current(parent),
      }),
    );
    return CloudSyncResult(
      result.snapshot.copyWith(projectColors: colors, projectParents: parents),
      CloudBaseline(
        identity: result.baseline.identity,
        tasks: result.baseline.tasks,
        projects: result.baseline.projects,
        projectColors: colors,
        projectParents: parents,
      ),
    );
  }

  Future<T> _exchange<T>(Future<T> Function() merge) async {
    await account.exchangeOwn(app);
    _space.takeChanges();
    final result = await merge();
    if (_space.hasUnsent) await account.exchangeOwn(app);
    return result;
  }

  static Map<String, Object?> _fields(Map<String, dynamic> task) {
    final together = {
      for (final key in _together)
        if (task[key] != null) key: task[key],
    };
    return {
      // What is no longer in the task must go from the space too.
      for (final key in const [
        'tags',
        'notes',
        'location',
        'subtasks',
        'doneDates',
      ])
        key: null,
      for (final MapEntry(:key, :value) in task.entries)
        if (key != 'id' && !_together.contains(key)) key: value,
      'when': together,
    };
  }

  static Map<String, dynamic> _payload(String id, Map<String, Object?> fields) {
    final flat = {
      for (final MapEntry(:key, :value) in fields.entries)
        if (key != 'when' && key != '_deleted' && value != null) key: value,
      ...?(fields['when'] as Map?)?.cast<String, Object?>(),
      'id': id,
    };
    // As this version of the app writes it, to compare like with like.
    return Task.fromJson(
      Map<String, dynamic>.from(jsonDecode(jsonEncode(flat)) as Map),
    ).toJson();
  }

  Map<String, dynamic>? _row(String table, String id) {
    final type = _types[table]!;
    final stored = _space.get(type, id);
    if (stored == null) return null;
    final deleted = stored['_deleted'] == true;
    final payload = type == 'project' || deleted
        ? <String, dynamic>{}
        : _payload(id, stored);
    return {
      type == 'project' ? 'project_name' : 'task_id': id,
      'deleted': deleted,
      'payload': payload,
      'revision': _revision(deleted, payload),
    };
  }

  /// The content is its own revision number.
  static int _revision(bool deleted, Map<String, dynamic> payload) => int.parse(
    fingerprint(deleted ? '#deleted' : canonicalJson(payload)).substring(0, 12),
    radix: 16,
  );

  @override
  Future<List<Map<String, dynamic>>> readRows(String table) async => [
    for (final (type, id) in _space.known)
      if (type == _types[table]) ?_row(table, id),
  ];

  @override
  Future<List<Map<String, dynamic>>> readVersions(String table) =>
      readRows(table);

  @override
  Future<void> writeRecord({
    required String table,
    required String idColumn,
    required String id,
    required Map<String, dynamic> values,
    int? expectedRevision,
  }) async {
    if (_row(table, id)?['revision'] != expectedRevision) {
      // Something just arrived: the next try will see it.
      throw const CloudException('Changement reçu au même moment.');
    }
    final type = _types[table]!;
    final deleted = values['deleted'] == true;
    final before = _space.get(type, id)?.keys ?? const <String>[];
    account.editOwn(
      app,
      (own) => own.put(type, id, {
        // Nothing of a deleted task stays online.
        if (deleted)
          for (final key in before) key: null
        else if (type == 'task')
          ..._fields(Map<String, dynamic>.from(values['payload'] as Map)),
        '_deleted': deleted,
      }),
    );
  }

  @override
  void dispose() {}

  /// Two devices changed the same task, each something else: both changes
  /// count. Null when they changed the same thing, for the person to choose.
  static Task? merge(
    Map<String, dynamic> base,
    Map<String, dynamic> here,
    Map<String, dynamic> there,
  ) {
    final from = _fields(base), a = _fields(here), b = _fields(there);
    bool same(Object? x, Object? y) => canonicalJson(x) == canonicalJson(y);
    final merged = <String, Object?>{};
    for (final key in {...a.keys, ...b.keys}) {
      if (key == 'updatedAt') {
        final x = here[key] as int? ?? 0, y = there[key] as int? ?? 0;
        merged[key] = x > y ? x : y;
      } else if (key == 'doneDates') {
        // Each may have done another one: nothing of it is lost.
        Set<Object?> days(Object? of) => {...?(of as List?)};
        final was = days(from[key]), x = days(a[key]), y = days(b[key]);
        merged[key] = [
          for (final day in x.union(y))
            if (!was.contains(day) || (x.contains(day) && y.contains(day))) day,
        ];
      } else if (same(a[key], b[key]) || same(b[key], from[key])) {
        merged[key] = a[key];
      } else if (same(a[key], from[key])) {
        merged[key] = b[key];
      } else {
        return null;
      }
    }
    return Task.fromJson(_payload(here['id'] as String, merged));
  }
}
