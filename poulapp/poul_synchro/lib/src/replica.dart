import 'dart:convert';

import 'blob_store.dart';
import 'crypto.dart';
import 'stamp.dart';

typedef Op = Map<String, dynamic>;

class _Record {
  final Map<String, (Object?, Stamp)> fields = {};

  /// Per counter, what each device added in total.
  final Map<String, Map<String, (num, Stamp)>> counters = {};
  Stamp? deleted;

  /// Set when the record is created again after a known deletion: fields up to
  /// [after] are forgotten, and counters start again from [base].
  ({Stamp after, Map<String, dynamic> base, Stamp stamp})? fresh;

  Iterable<Stamp> get _stamps => fields.values
      .map((f) => f.$2)
      .followedBy(counters.values.expand((c) => c.values.map((v) => v.$2)));

  /// A change made after the deletion brings the record back: never lose what
  /// somebody has just written.
  bool get visible {
    final d = deleted;
    return _stamps.isNotEmpty && (d == null || _stamps.any((s) => s > d));
  }

  num total(String counter) =>
      (counters[counter]?.values.fold<num>(0, (a, v) => a + v.$1) ?? 0) -
      ((fresh?.base[counter] as Map?)?.values.fold<num>(
            0,
            (a, v) => a + (v as num),
          ) ??
          0);

  bool forgotten(Stamp s) => fresh != null && !(s > fresh!.after);

  Map<String, Object?> get view => {
    for (final f in fields.entries)
      if (f.value.$1 != null && !forgotten(f.value.$2)) f.key: f.value.$1,
    for (final c in counters.keys) c: total(c),
  };
}

class SyncReport {
  int received = 0;
  int sent = 0;

  /// Files announced but not there yet: the cloud is still copying them.
  final Set<String> waiting = {};

  /// Files that fail authentication. Read again next time.
  final Set<String> damaged = {};

  /// Stores that could not be reached.
  int unreachable = 0;

  /// This device had been restored from an old backup and took a new identity.
  bool renewedIdentity = false;

  bool get complete => waiting.isEmpty && damaged.isEmpty && unreachable == 0;
}

/// One device's copy of a space. Works offline; [sync] exchanges sealed files.
///
/// Every device only ever writes its own numbered files and never changes them,
/// so two devices cannot overwrite each other, whatever the cloud is.
class Replica {
  Replica(
    this.space, {
    String? device,
    int Function()? now,
    this.save,
    this.compactAfter = 24,
    this.prefix = '',
    String Function()? newDevice,
  }) : newDevice = newDevice ?? _named(prefix),
       device = device ?? (newDevice ?? _named(prefix))(),
       _now = now ?? (() => DateTime.now().millisecondsSinceEpoch);

  final SpaceKey space;
  String device;
  final int Function() _now;

  /// Called with [toJson] before anything is sent, and after a sync.
  Future<void> Function(Map<String, dynamic> state)? save;

  /// Called instead of [save] when it is set: the app takes [encode] itself.
  Future<void> Function()? keep;
  Future<void> _save() async =>
      keep != null ? await keep!() : await save?.call(toJson());

  /// Number of own files above which they are merged into one.
  final int compactAfter;

  /// 16 hexadecimal characters. An app that keeps many replicas in one space
  /// gives each of them names of its own, see [EurobaseStore.prefix].
  final String Function() newDevice;

  /// What the names of its files begin with, when its space holds other things
  /// too: whoever syncs it passes this on to [EurobaseStore.prefix]. An even
  /// number of hexadecimal characters.
  final String prefix;
  static String Function() _named(String prefix) =>
      () => '$prefix${randomId(8 - prefix.length ~/ 2)}';

  /// The number of the last file read from each other device.
  Map<String, int> get heads => {
    for (final h in _heads.entries) h.key: h.value.$1,
  };

  /// The number of the last file this device sent.
  int get lastSent => _next - 1;

  final Map<String, Map<String, _Record>> _records = {};
  final Map<String, Op> _outbox = {};
  Map<String, dynamic>? _pending;
  int _next = 1;
  Stamp _last = Stamp.zero;
  final Set<String> _read = {};
  final Map<String, (int, int)> _heads = {};
  final Map<String, int> _announced = {};

  final Set<(String, String)> _changed = {};

  /// Records received from others since the last call: what an app that keeps
  /// its own database must read again. Not kept when the app stops: read
  /// everything again at the next start.
  Set<(String, String)> takeChanges() {
    final changed = {..._changed};
    _changed.clear();
    return changed;
  }

  bool get hasChanges => _changed.isNotEmpty;

  /// Every record met so far, type and id, deleted ones included.
  Set<(String, String)> get known => {
    for (final t in _records.entries)
      for (final id in t.value.keys) (t.key, id),
  };

  bool get hasUnsent => _outbox.isNotEmpty || _pending != null;

  // ---- What the apps use

  Map<String, Object?>? get(String type, String id) {
    final r = _records[type]?[id];
    return r != null && r.visible ? r.view : null;
  }

  Map<String, Map<String, Object?>> all(String type) => {
    for (final e in (_records[type] ?? const <String, _Record>{}).entries)
      if (e.value.visible) e.key: e.value.view,
  };

  /// Only the fields that change are written, so two people can edit different
  /// fields of the same record at the same time.
  void put(String type, String id, Map<String, Object?> fields) {
    _startAfresh(type, id);
    final r = _records[type]?[id];
    for (final e in fields.entries) {
      final old = r?.fields[e.key];
      if (r != null &&
          r.visible &&
          old != null &&
          !r.forgotten(old.$2) &&
          _same(old.$1, e.value)) {
        continue;
      }
      _write({'k': 'f', 't': type, 'i': id, 'f': e.key, 'v': e.value});
    }
  }

  void _startAfresh(String type, String id) {
    final r = _records[type]?[id];
    if (r == null || r.visible || r.deleted == null) return;
    if (r.fresh?.after == r.deleted) return;
    _write({
      'k': 'n', 't': type, 'i': id, 'v': '${r.deleted}', //
      'b': {
        for (final c in r.counters.entries)
          c.key: {for (final d in c.value.entries) d.key: d.value.$1},
      },
    });
  }

  /// For stock: two people adding at the same time both count.
  void add(String type, String id, String counter, num by) {
    _startAfresh(type, id);
    final mine = _records[type]?[id]?.counters[counter]?[device]?.$1 ?? 0;
    final unsent = _outbox['c|$type|$id|$counter']?['u'] as num? ?? 0;
    _write({
      'k': 'c', 't': type, 'i': id, 'f': counter, //
      'd': device, 'v': mine + by, 'u': unsent + by,
    });
  }

  void remove(String type, String id) {
    if (get(type, id) != null) _write({'k': 'd', 't': type, 'i': id});
  }

  // ---- Changes

  static bool _same(Object? a, Object? b) =>
      a == b || jsonEncode(a) == jsonEncode(b);

  void _write(Op op) {
    final wall = _now();
    _last = wall > _last.ms
        ? Stamp(wall, 0, device)
        : Stamp(_last.ms, _last.n + 1, device);
    op['s'] = '$_last';
    _apply(op);
    _outbox['${op['k']}|${op['t']}|${op['i']}|${op['f'] ?? ''}'] = op;
  }

  /// Applying is order-independent and can be repeated: the latest stamp wins.
  void _apply(Op op) {
    final s = Stamp.parse(op['s'] as String);
    if (s.ms > _last.ms || (s.ms == _last.ms && s.n > _last.n)) _last = s;
    final r = _records
        .putIfAbsent(op['t'] as String, () => {})
        .putIfAbsent(op['i'] as String, _Record.new);
    switch (op['k']) {
      case 'f':
        final f = op['f'] as String;
        final old = r.fields[f];
        if (old == null || s > old.$2) r.fields[f] = (op['v'], s);
      case 'c':
        final c = r.counters.putIfAbsent(op['f'] as String, () => {});
        final d = op['d'] as String;
        final old = c[d];
        if (old == null || s > old.$2) c[d] = (op['v'] as num, s);
      case 'd':
        final old = r.deleted;
        if (old == null || s > old) r.deleted = s;
      case 'n':
        final after = Stamp.parse(op['v'] as String);
        final old = r.fresh;
        if (old == null ||
            after > old.after ||
            (after == old.after && s > old.stamp)) {
          r.fresh = (
            after: after,
            base: (op['b'] as Map).cast<String, dynamic>(),
            stamp: s,
          );
        }
    }
  }

  /// Everything known, or only what this device wrote and still counts.
  List<Op> _ops({bool mineOnly = false}) {
    bool keep(Stamp s) => !mineOnly || s.device == device;
    return [
      for (final t in _records.entries)
        for (final e in t.value.entries) ...[
          for (final f in e.value.fields.entries)
            if (keep(f.value.$2))
              {
                'k': 'f', 't': t.key, 'i': e.key, 'f': f.key, //
                'v': f.value.$1, 's': '${f.value.$2}',
              },
          for (final c in e.value.counters.entries)
            for (final v in c.value.entries)
              if (!mineOnly || v.key == device)
                {
                  'k': 'c', 't': t.key, 'i': e.key, 'f': c.key, //
                  'd': v.key, 'v': v.value.$1, 's': '${v.value.$2}',
                },
          if (e.value.deleted case final d? when keep(d))
            {'k': 'd', 't': t.key, 'i': e.key, 's': '$d'},
          if (e.value.fresh case final n? when keep(n.stamp))
            {
              'k': 'n', 't': t.key, 'i': e.key, //
              'v': '${n.after}', 'b': n.base, 's': '${n.stamp}',
            },
        ],
    ];
  }

  // ---- Exchange

  static final _name = RegExp(r'^([0-9a-f]{16})-(\d{8})\.poul$');
  static (String, int)? _parse(String name) {
    final m = _name.firstMatch(name);
    return m == null ? null : (m[1]!, int.parse(m[2]!));
  }

  static String _fileName(String d, int seq) =>
      '$d-${seq.toString().padLeft(8, '0')}.poul';

  Map<String, dynamic> _open(String name, dynamic bytes) =>
      jsonDecode(utf8.decode(open(space.key, '${space.id}|$name', bytes)))
          as Map<String, dynamic>;

  /// [own] is where this device writes. [others] are places it only reads,
  /// when each member of the family keeps their files in their own cloud.
  Future<SyncReport> sync(BlobStore own, {List<BlobStore> others = const []}) {
    // One at a time: two syncs together would use the same file number.
    final run = _running.then((_) => _sync(own, others));
    _running = run.then((_) {}, onError: (_) {});
    return run;
  }

  Future<void> _running = Future.value();

  Future<SyncReport> _sync(BlobStore own, List<BlobStore> others) async {
    final report = SyncReport();
    final present = <String, BlobStore>{};
    for (final store in [own, ...others]) {
      try {
        for (final name in await store.list()) {
          if (_parse(name) != null) present.putIfAbsent(name, () => store);
        }
      } catch (_) {
        report.unreachable++;
        // Without its own place, a device could reuse a number.
        if (identical(store, own)) return report;
      }
    }

    int ownHighest() => present.keys
        .map((n) => _parse(n)!)
        .where((p) => p.$1 == device)
        .fold(0, (a, p) => p.$2 > a ? p.$2 : a);
    if (ownHighest() >= _next && ownHighest() != _pending?['seq']) {
      _renewIdentity(report);
    }

    for (final e in present.entries) {
      final (from, seq) = _parse(e.key)!;
      if (from == device || _read.contains(e.key)) continue;
      try {
        final bytes = await e.value.read(e.key);
        if (bytes == null) {
          report.waiting.add(e.key);
          continue;
        }
        final m = _open(e.key, bytes);
        for (final op in m['ops'] as List) {
          final o = (op as Map).cast<String, dynamic>();
          _apply(o);
          _changed.add((o['t'] as String, o['i'] as String));
        }
        if (seq > (_heads[from]?.$1 ?? 0))
          _heads[from] = (seq, m['base'] as int);
        (m['seen'] as Map).forEach((d, n) {
          if ((n as int) > (_announced[d] ?? 0)) _announced[d as String] = n;
        });
        _read.add(e.key);
        report.received++;
      } on Unreadable {
        report.damaged.add(e.key);
      } catch (_) {
        report.unreachable++;
      }
    }

    if (report.unreachable == 0) {
      _read.removeWhere((n) => !present.containsKey(n));
    }
    for (final h in _heads.entries) {
      for (var s = h.value.$2; s < h.value.$1; s++) {
        final n = _fileName(h.key, s);
        if (!present.containsKey(n)) report.waiting.add(n);
      }
    }
    for (final a in _announced.entries) {
      if (a.key != device && a.value > (_heads[a.key]?.$1 ?? 0)) {
        report.waiting.add(_fileName(a.key, a.value));
      }
    }

    try {
      await _send(own, present, report);
    } catch (_) {
      report.unreachable++;
    }
    await _save();
    return report;
  }

  Future<void> _send(
    BlobStore own,
    Map<String, BlobStore> present,
    SyncReport report,
  ) async {
    for (var attempt = 0; attempt < 3; attempt++) {
      if (_pending == null) {
        if (_outbox.isEmpty) return;
        final mine = present.keys
            .map((n) => _parse(n)!)
            .where((p) => p.$1 == device && p.$2 >= _base)
            .length;
        final merge = mine >= compactAfter;
        _pending = {
          'seq': _next,
          'base': merge || _next == 1 ? _next : _base,
          'seen': {for (final h in _heads.entries) h.key: h.value.$1},
          'ops': merge
              ? _ops(mineOnly: true)
              : [
                  for (final o in _outbox.values) {...o}..remove('u'),
                ],
          'unsent': [
            for (final o in _outbox.values) {...o},
          ],
        };
        _outbox.clear();
      }
      final p = _pending!;
      final seq = p['seq'] as int;
      final name = _fileName(device, seq);
      // Saved first: after a crash the same number carries the same content.
      await _save();
      final body = {
        for (final k in ['base', 'seen', 'ops']) k: p[k],
      };
      try {
        await own.create(
          name,
          seal(space.key, '${space.id}|$name', utf8.encode(jsonEncode(body))),
        );
      } on BlobExists {
        // Either our own earlier try, whose answer was lost, or a file from
        // before this device was restored from a backup.
        final there = await own.read(name);
        if (there == null || !_same(_open(name, there), body)) {
          _renewIdentity(report);
          continue;
        }
      }
      _pending = null;
      _base = p['base'] as int;
      _next = seq + 1;
      report.sent++;
      for (final n in present.keys) {
        final (d, s) = _parse(n)!;
        if (d != device || s >= _base) continue;
        try {
          await own.delete(n);
        } catch (_) {
          // Only tidying up: tried again at the next sending.
        }
      }
      return;
    }
  }

  int _base = 1;

  /// The files of the former identity are then read like another device's.
  void _renewIdentity(SyncReport report) {
    report.renewedIdentity = true;
    final former = device;
    device = newDevice();
    final unsent = <String, Op>{};
    final waiting = [
      ...?(_pending?['unsent'] as List?)?.map(
        (o) => (o as Map).cast<String, dynamic>(),
      ),
      ..._outbox.values,
    ];
    final added = <String, num>{};
    for (final op in waiting) {
      final key = '${op['k']}|${op['t']}|${op['i']}|${op['f'] ?? ''}';
      final s = Stamp.parse(op['s'] as String);
      final r = _records[op['t']]![op['i']]!;
      final mine = {...op, 's': '${s.by(device)}'};
      switch (op['k']) {
        case 'f':
          if (r.fields[op['f']]!.$2 == s) {
            r.fields[op['f'] as String] = (op['v'], s.by(device));
          }
        case 'd':
          if (r.deleted == s) r.deleted = s.by(device);
        case 'n':
          if (r.fresh case final n? when n.stamp == s) {
            r.fresh = (after: n.after, base: n.base, stamp: s.by(device));
          }
        case 'c':
          final c = r.counters[op['f']]!;
          final by = op['u'] as num;
          added[key] = (added[key] ?? 0) + by;
          c[former] = (c[former]!.$1 - by, Stamp.zero);
          c[device] = (added[key]!, s.by(device));
          mine.addAll({'d': device, 'v': added[key], 'u': added[key]});
      }
      unsent[key] = mine;
    }
    _pending = null;
    _outbox
      ..clear()
      ..addAll(unsent);
    _next = 1;
    _base = 1;
  }

  /// After a member leaves: same content, new key. They keep what they already
  /// had, but can read nothing written from now on.
  Replica renewed({String? name}) {
    final r = Replica(
      SpaceKey.create(name ?? space.name),
      now: _now,
      compactAfter: compactAfter,
    );
    for (final t in _records.keys) {
      all(t).forEach((id, view) {
        final counters = _records[t]![id]!.counters.keys.toSet();
        r.put(t, id, {
          for (final e in view.entries)
            if (!counters.contains(e.key)) e.key: e.value,
        });
        for (final c in counters) {
          r.add(t, id, c, view[c]! as num);
        }
      });
    }
    return r;
  }

  // ---- On the device

  /// A snapshot: later changes do not alter it.
  Map<String, dynamic> toJson() => jsonDecode(encode()) as Map<String, dynamic>;

  /// The same as text, for an app that stores it itself: twice as fast.
  String encode() => jsonEncode({
    'device': device,
    'next': _next,
    'base': _base,
    'last': '$_last',
    'ops': _ops(),
    'outbox': _outbox,
    'pending': _pending,
    'read': _read.toList(),
    'heads': {
      for (final h in _heads.entries) h.key: [h.value.$1, h.value.$2],
    },
    'announced': _announced,
  });

  factory Replica.fromJson(
    SpaceKey space,
    Map<String, dynamic> state, {
    int Function()? now,
    Future<void> Function(Map<String, dynamic>)? save,
    int compactAfter = 24,
    String prefix = '',
    String Function()? newDevice,
  }) {
    // A deep copy: the caller may keep the saved state.
    return Replica.decode(
      space,
      jsonEncode(state),
      now: now,
      save: save,
      compactAfter: compactAfter,
      prefix: prefix,
      newDevice: newDevice,
    );
  }

  /// From what [encode] gave, read only once: a third of the time of
  /// [Replica.fromJson].
  factory Replica.decode(
    SpaceKey space,
    String text, {
    int Function()? now,
    Future<void> Function(Map<String, dynamic>)? save,
    int compactAfter = 24,
    String prefix = '',
    String Function()? newDevice,
  }) {
    final j = jsonDecode(text) as Map<String, dynamic>;
    final r = Replica(
      space,
      device: j['device'] as String,
      now: now,
      save: save,
      compactAfter: compactAfter,
      prefix: prefix,
      newDevice: newDevice,
    );
    for (final op in j['ops'] as List) {
      r._apply((op as Map).cast<String, dynamic>());
    }
    (j['outbox'] as Map).forEach(
      (k, v) => r._outbox[k as String] = (v as Map).cast<String, dynamic>(),
    );
    r._pending = (j['pending'] as Map?)?.cast<String, dynamic>();
    r._next = j['next'] as int;
    r._base = j['base'] as int;
    r._last = Stamp.parse(j['last'] as String);
    r._read.addAll((j['read'] as List).cast<String>());
    (j['heads'] as Map).forEach(
      (k, v) => r._heads[k as String] = ((v as List)[0] as int, v[1] as int),
    );
    r._announced.addAll((j['announced'] as Map).cast<String, int>());
    return r;
  }
}
