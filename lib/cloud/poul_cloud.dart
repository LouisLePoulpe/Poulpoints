import 'dart:convert';

import 'package:poul_synchro/account.dart';

import '../models.dart';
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
    return _withColors(
      await CloudSync.synchronize(
        cloud: this,
        local: local,
        baseline: last,
        resolve: resolve,
        merge: merge,
      ),
      last?.projectColors,
    );
  });

  /// The colours of the projects, once these are the same on both sides: what
  /// was chosen here since [last] goes out, the rest comes in. Nobody is asked
  /// anything for a colour. A device that joins, without [last], keeps those
  /// of the account.
  CloudSyncResult _withColors(CloudSyncResult result, Map<String, int>? last) {
    final colors = <String, int>{};
    for (final project in result.snapshot.projects) {
      final here = result.snapshot.projectColors[project];
      final stored = _space.get('project', project)?['color'];
      final there = stored is int ? stored : null;
      final chosenHere = last == null
          ? here != null && there == null
          : here != last[project];
      final color = chosenHere ? here : there;
      if (color != null) colors[project] = color;
      if (color != there) {
        account.editOwn(
          app,
          (own) => own.put('project', project, {'color': color}),
        );
      }
    }
    return CloudSyncResult(
      TaskSnapshot(
        tasks: result.snapshot.tasks,
        projects: result.snapshot.projects,
        deleted: result.snapshot.deleted,
        projectColors: colors,
      ),
      CloudBaseline(
        identity: result.baseline.identity,
        tasks: result.baseline.tasks,
        projects: result.baseline.projects,
        projectColors: colors,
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
      for (final key in const ['tags', 'notes', 'location', 'subtasks'])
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
