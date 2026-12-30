import 'dart:convert';
import 'dart:io';

import 'package:poul_synchro/eurobase.dart';
import 'package:test/test.dart';

import '../bin/essai_sauvegarde.dart';
import '../bin/installer_sauvegarde.dart';
import '../bin/poul_sauvegarde.dart';
import 'fake_eurobase.dart';

void main() {
  late Directory tmp;
  late FakeEurobase server;
  late List<String> said, notes;
  late Map<String, dynamic> accounts;
  late File account, memory;
  var clipboard = '';
  final day = DateTime.utc(2027, 1, 10, 13);
  var when = day;

  setUp(() async {
    tmp = await Directory.systemTemp.createTemp('poul-test-');
    server = await FakeEurobase.start();
    said = [];
    notes = [];
    accounts = {};
    when = day;
    Directory('${tmp.path}/kDrive').createSync();
    account = File('${tmp.path}/.config/poul-sauvegarde/compte.json');
    memory = File('${tmp.path}/.local/state/poul-sauvegarde/etat.json');
  });
  tearDown(() async {
    await server.stop();
    await tmp.delete(recursive: true);
  });

  Future<int> daily({bool verify = false}) => backup(
    account,
    memory,
    verify: verify,
    say: said.add,
    notify: (a, b) async => notes.add('$a / $b'),
    now: () => when,
  );

  Future<int> setUpBackup({bool appoint = true, bool trial = true}) => install(
    home: tmp.path,
    project: Directory.current,
    url: server.url,
    key: FakeEurobase.key,
    accounts: accounts,
    keep: () {},
    trial: trial,
    say: said.add,
    pause: (text) async {
      said.add(text);
      if (text.contains('SQL') && appoint) {
        server.appoint(server.users['sauvegarde@example.com']!.$1);
      } else if (text.contains('Fais-le')) {
        final shown = said.lastWhere((l) => l.contains('Mot de passe'));
        server.users['sauvegarde@example.com'] = (
          '00000000-0000-4000-8000-0000000000aa',
          shown.split(' : ').last,
        );
      }
    },
    run: (program, args, {input}) async {
      if (program == 'wl-copy') clipboard = input!;
      if (program == 'wl-paste') return (0, clipboard.trim());
      if (args.contains('compile')) File(args.last).writeAsStringSync('exe');
      if (args.contains('start')) return (await daily(), '');
      return (0, '');
    },
  );

  test('installs, proves a full loss can be undone, cleans up', () async {
    expect(await setUpBackup(), 0, reason: said.join('\n'));
    expect(server.tables['poul_espaces'], isEmpty);
    expect(said.join(), isNot(contains('ÉCHEC')));
    expect(
      File('${tmp.path}/kDrive/Backups/PoulApp/LISEZ-MOI.txt').existsSync(),
      isTrue,
    );
    expect(account.statSync().modeString(), 'rw-------');
    final sql = File('eurobase/3-sauvegarde.sql').readAsStringSync();
    expect(sql, contains("values ('00000000-0000-4000-8000-"));
    File('eurobase/3-sauvegarde.sql').deleteSync();
    // Again: nothing more to paste.
    server.signups = 0;
    said.clear();
    expect(await setUpBackup(), 0, reason: said.join('\n'));
    expect(said.join(), isNot(contains('SQL')));
  });

  test('works with sign-ups closed', () async {
    server.signupsOff = true;
    expect(await setUpBackup(trial: false), 0, reason: said.join('\n'));
    File('eurobase/3-sauvegarde.sql').deleteSync();
  });

  test('without the access, installs nothing', () async {
    expect(await setUpBackup(appoint: false), 1);
    expect(Directory('${tmp.path}/.config/systemd').existsSync(), isFalse);
    File('eurobase/3-sauvegarde.sql').deleteSync();
  });

  const cases = {
    'update poul_fichiers': 'ne peut rien changer',
    'delete poul_fichiers': 'ne peut rien changer',
    'insert poul_sauveteurs': 'personne ne peut se donner',
    'read poul_fichiers': 'ne voit toujours rien',
  };
  for (final c in cases.entries) {
    test('the trial notices a broken rule: ${c.key}', () async {
      server.broken.add(c.key);
      final saver = Eurobase(server.url, FakeEurobase.key);
      await saver.signUp('s@example.com', 'x');
      server.appoint(saver.userId);
      try {
        await backupTrial(
          server.url,
          FakeEurobase.key,
          accounts,
          saver,
          keep: () {},
          say: said.add,
        );
      } catch (_) {
        // Going wrong later is fine, once it has been noticed.
      }
      expect(
        said.where((l) => l.contains('ÉCHEC')).join('\n'),
        contains(c.value),
        reason: said.join('\n'),
      );
    });
  }

  test('access withdrawn: an error, not an empty copy', () async {
    expect(await setUpBackup(trial: false), 0);
    File('eurobase/3-sauvegarde.sql').deleteSync();
    server.tables['poul_sauveteurs']!.clear();
    server.signups = 0;
    expect(await daily(), 1);
    expect(said.last, contains("n'a plus accès"));
  });

  test('offline: warns after three days, once a day', () async {
    expect(await setUpBackup(trial: false), 0);
    File('eurobase/3-sauvegarde.sql').deleteSync();
    server.down = true;
    for (final (days, warned) in [(1, 0), (2, 0), (3, 1), (3, 1), (4, 2)]) {
      when = day.add(Duration(days: days, minutes: 5));
      expect(await daily(), 1);
      expect(notes, hasLength(warned), reason: 'day $days');
    }
    server
      ..down = false
      ..signups = 0;
    expect(await daily(), 0);
    expect(jsonDecode(memory.readAsStringSync()), isNot(contains('averti')));
  });

  test('kDrive gone: an error, and no folder made in its place', () async {
    expect(await setUpBackup(trial: false), 0);
    File('eurobase/3-sauvegarde.sql').deleteSync();
    Directory('${tmp.path}/kDrive').deleteSync(recursive: true);
    server.signups = 0;
    expect(await daily(), 1);
    expect(Directory('${tmp.path}/kDrive').existsSync(), isFalse);
  });
}
