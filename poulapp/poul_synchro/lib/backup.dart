/// Copies the sealed files of the whole common server into a folder, and
/// keeps its former states: what gets lost or broken online can be found
/// again as it was. Everything stays sealed; nothing here holds a key.
library;

import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:pointycastle/digests/sha256.dart';

import 'eurobase.dart';
import 'poul_synchro.dart';

class BackupError implements Exception {
  BackupError(this.message);
  final String message;
  @override
  String toString() => message;
}

abstract interface class BackupSource {
  /// Space, then file name, then its number of parts.
  Future<Map<String, Map<String, int>>> list();

  /// Null when it has been merged and removed meanwhile.
  Future<Uint8List?> read(String space, String name, int parts);
}

/// Through an account that can read all sealed files and do nothing else.
class EurobaseSource implements BackupSource {
  EurobaseSource(this.api, {this.only});
  final Eurobase api;

  /// For the trial: leaves the other spaces alone.
  final Set<String>? only;

  static const _table = 'poul_fichiers';

  Future<bool> allowed() async => (await api.rows('poul_sauveteurs', {
    'select': 'user_id',
    'user_id': 'eq.${api.userId}',
  })).isNotEmpty;

  @override
  Future<Map<String, Map<String, int>>> list() async {
    // Without the right to read, the server just looks empty.
    if (!await allowed()) {
      throw BackupError("Le compte de sauvegarde n'a plus accès aux fichiers.");
    }
    final parts = <String, Map<String, (int seen, int total)>>{};
    var after = '';
    while (true) {
      final page = await api.rows(_table, {
        'select': 'id,espace_id,nom,parties',
        'order': 'id.asc',
        'limit': '1000',
        if (after != '') 'id': 'gt.$after',
      });
      for (final r in page) {
        final space = r['espace_id'] as String, name = r['nom'] as String;
        if (!(only?.contains(space) ?? true)) continue;
        final l = parts[space] ??= {};
        l[name] = ((l[name]?.$1 ?? 0) + 1, int.parse(r['parties'] as String));
      }
      if (page.length < 1000) break;
      after = page.last['id'] as String;
    }
    // A file still being sent, or half removed, is not one yet.
    return {
      for (final s in parts.entries)
        s.key: {
          for (final f in s.value.entries)
            if (f.value.$1 == f.value.$2) f.key: f.value.$2,
        },
    }..removeWhere((_, files) => files.isEmpty);
  }

  @override
  Future<Uint8List?> read(String space, String name, int parts) async {
    final text = StringBuffer();
    for (var i = 1; i <= parts; i++) {
      final r = await api.rows(_table, {
        'select': 'contenu',
        'id': 'eq.${space}_${name}_${'$i'.padLeft(3, '0')}',
      });
      if (r.isEmpty) return null;
      text.write(r.single['contenu']);
    }
    return base64.decode(text.toString());
  }
}

class BackupReport {
  int spaces = 0, files = 0, bytes = 0, added = 0, repaired = 0, forgotten = 0;

  /// Spaces that were there last time and are not online any more.
  final List<String> vanished = [];

  /// Files whose content online is not what was copied before. Never
  /// legitimate: the copy keeps the first version.
  final List<String> altered = [];
}

typedef _State = Map<String, Map<String, String>>;

/// - `fichiers/<space>/<name>`: the sealed files, each stored once;
/// - `etats/<date>.json`: which files made up the server at that time.
class BackupFolder {
  BackupFolder(this.root);
  final Directory root;

  static final _space = RegExp(r'^[0-9a-f]{32}$');
  static final _name = RegExp(r'^[0-9a-f]{16}-[0-9]{8}\.poul$');
  static final _stamp = RegExp(
    r'^(\d{4}-\d\d-\d\d)T(\d\d)-(\d\d)-(\d\d)Z\.json$',
  );

  Directory get _files => Directory('${root.path}/fichiers');
  Directory get _states => Directory('${root.path}/etats');
  File _file(String space, String name) => File('${_files.path}/$space/$name');
  File _state(DateTime t) => File(
    '${_states.path}/'
    '${t.toUtc().toIso8601String().substring(0, 19).replaceAll(':', '-')}Z.json',
  );

  /// The dates that can be gone back to, oldest first.
  Future<List<DateTime>> states() async {
    if (!await _states.exists()) return [];
    final l = <DateTime>[];
    await for (final e in _states.list()) {
      final m = _stamp.firstMatch(e.uri.pathSegments.last);
      if (e is File && m != null) {
        l.add(DateTime.parse('${m[1]}T${m[2]}:${m[3]}:${m[4]}Z'));
      }
    }
    return l..sort();
  }

  Future<_State> _load(DateTime t) async {
    final j = jsonDecode(await _state(t).readAsString()) as Map;
    if (j['v'] != 1) throw BackupError('État du $t : format inconnu.');
    return {
      for (final s in (j['espaces'] as Map).entries)
        s.key as String: (s.value as Map).cast<String, String>(),
    };
  }

  static String _hash(Uint8List b) => [
    for (final x in SHA256Digest().process(b))
      x.toRadixString(16).padLeft(2, '0'),
  ].join();

  Future<void> _write(File f, List<int> bytes) async {
    await f.parent.create(recursive: true);
    // Rename, so that kDrive never uploads a half-written file.
    final tmp = File('${f.parent.path}/.${f.uri.pathSegments.last}.tmp');
    await tmp.writeAsBytes(bytes, flush: true);
    await tmp.rename(f.path);
  }

  /// [verify] reads every copied file again, to find those that the disk or
  /// the mirror damaged, and repairs them while they are still online.
  Future<BackupReport> copy(
    BackupSource source, {
    DateTime? now,
    bool verify = false,
  }) async {
    final report = BackupReport();
    var time = (now ?? DateTime.now()).toUtc();
    time = time.subtract(
      Duration(milliseconds: time.millisecond, microseconds: time.microsecond),
    );
    final dates = await states();
    final last = dates.isEmpty
        ? <String, Map<String, String>>{}
        : await _load(dates.last);
    final checked = <String, String>{};
    late _State state;

    for (var round = 0; ; round++) {
      var moved = false;
      state = {};
      for (final s in (await source.list()).entries) {
        if (!_space.hasMatch(s.key)) throw BackupError('Espace inattendu.');
        for (final f in s.value.entries) {
          if (!_name.hasMatch(f.key)) throw BackupError('Nom inattendu.');
          final path = '${s.key}/${f.key}', file = _file(s.key, f.key);
          var hash = checked[path];
          if (hash == null) {
            final known = last[s.key]?[f.key];
            final here = await file.exists();
            // Copied by a run that was cut short: complete, just not noted.
            final found = here && (verify || known == null)
                ? _hash(await file.readAsBytes())
                : known;
            if (here && (known == null || found == known)) {
              hash = found!;
            } else {
              final bytes = await source.read(s.key, f.key, f.value);
              if (bytes == null) {
                moved = true;
                continue;
              }
              hash = _hash(bytes);
              if (known != null && hash != known) {
                report.altered.add(path);
                hash = known;
              } else {
                await _write(file, bytes);
                known == null ? report.added++ : report.repaired++;
              }
            }
            checked[path] = hash;
          }
          (state[s.key] ??= {})[f.key] = hash;
        }
      }
      if (!moved) break;
      // Merged while we were copying: the merged file is there by now.
      if (round == 4) throw BackupError('Le serveur change sans arrêt.');
    }

    report.vanished.addAll(last.keys.where((s) => !state.containsKey(s)));
    if (dates.isEmpty || !_same(last, state)) {
      // Even if the computer's clock went back, the new state is the last one.
      if (dates.isNotEmpty && !time.isAfter(dates.last)) {
        time = dates.last.add(const Duration(seconds: 1));
      }
      await _write(
        _state(time),
        utf8.encode(jsonEncode({'v': 1, 'espaces': state})),
      );
    }
    for (final s in state.entries) {
      for (final n in s.value.keys) {
        report
          ..files += 1
          ..bytes += await _file(s.key, n).exists()
              ? await _file(s.key, n).length()
              : 0;
      }
    }
    report.spaces = state.length;
    report.forgotten = await _forget(time);
    return report;
  }

  static bool _same(_State a, _State b) =>
      a.length == b.length &&
      a.entries.every((s) {
        final o = b[s.key];
        return o != null &&
            o.length == s.value.length &&
            s.value.entries.every((f) => o[f.key] == f.value);
      });

  /// One can go back to the end of any day of the last month, and of any
  /// month of the last year. A state holds until the next one.
  static Set<DateTime> worthKeeping(List<DateTime> sorted, DateTime now) {
    final u = now.toUtc();
    return {
      if (sorted.isNotEmpty) sorted.last,
      // Whole days and months, so that what is kept today still suits tomorrow.
      for (final end in [
        for (var d = 0; d <= 31; d++)
          DateTime.utc(u.year, u.month, u.day - d + 1),
        for (var m = 1; m <= 12; m++) DateTime.utc(u.year, u.month - m + 1),
      ])
        ?sorted.where((t) => t.isBefore(end)).lastOrNull,
      // The very latest days in full detail.
      ...sorted.where((t) => u.difference(t).inDays < 3),
    };
  }

  Future<int> _forget(DateTime now) async {
    final all = await states();
    final keep = worthKeeping(all, now);
    final used = <String>{};
    try {
      for (final t in keep) {
        (await _load(
          t,
        )).forEach((s, files) => used.addAll(files.keys.map((n) => '$s/$n')));
      }
    } catch (_) {
      // Not knowing what a state needs, nothing is thrown away.
      return 0;
    }
    for (final t in all) {
      if (!keep.contains(t)) await _state(t).delete();
    }
    var n = 0;
    if (!await _files.exists()) return 0;
    await for (final d in _files.list()) {
      final space = d.uri.pathSegments.where((s) => s != '').last;
      if (d is! Directory || !_space.hasMatch(space)) continue;
      await for (final f in d.list()) {
        final name = f.uri.pathSegments.last;
        if (f is! File) continue;
        if (_name.hasMatch(name) && !used.contains('$space/$name')) {
          await f.delete();
          n++;
        } else if (name.startsWith('.') && name.endsWith('.poul.tmp')) {
          await f.delete();
        }
      }
      if (await d.list().isEmpty) await d.delete();
    }
    return n;
  }

  /// The files of a state that are missing or damaged in the folder.
  Future<List<String>> damaged({DateTime? at}) async {
    final dates = await states();
    if (dates.isEmpty) return [];
    final bad = <String>[];
    for (final s in (await _load(at ?? dates.last)).entries) {
      for (final f in s.value.entries) {
        final file = _file(s.key, f.key);
        if (!await file.exists() ||
            _hash(await file.readAsBytes()) != f.value) {
          bad.add('${s.key}/${f.key}');
        }
      }
    }
    return bad;
  }

  /// What a space held at a date, or the last time it was seen. It comes back
  /// under a new key, ready to be put online with [EurobaseSpaces.create].
  /// Not complete: some changes had not reached the server, or are damaged.
  Future<({Replica content, bool complete})> recover(
    SpaceKey key, {
    DateTime? at,
  }) async {
    for (final t in (await states()).reversed) {
      if (at != null && t.isAfter(at)) continue;
      final files = (await _load(t))[key.id];
      if (files == null) {
        if (at != null) break;
        continue;
      }
      final old = Replica(key);
      final report = await old.sync(
        MemoryStore(),
        others: [_Past(this, key.id, files)],
      );
      return (content: old.renewed(), complete: report.complete);
    }
    throw BackupError("Cet espace n'est pas dans la copie à cette date.");
  }
}

/// One space as it was; read only.
class _Past implements BlobStore {
  _Past(this.folder, this.space, this.files);
  final BackupFolder folder;
  final String space;
  final Map<String, String> files;

  @override
  Future<List<String>> list() async => files.keys.toList();

  @override
  Future<Uint8List?> read(String name) async {
    try {
      final b = await folder._file(space, name).readAsBytes();
      return BackupFolder._hash(b) == files[name] ? b : Uint8List(0);
    } on PathNotFoundException {
      return null;
    }
  }

  @override
  Future<void> create(String name, Uint8List bytes) =>
      throw UnsupportedError('A copy is not written to');

  @override
  Future<void> delete(String name) =>
      throw UnsupportedError('A copy is not written to');
}
