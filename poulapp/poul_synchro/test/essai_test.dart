import 'package:poul_synchro/eurobase.dart';
import 'package:test/test.dart';

import '../bin/essai_eurobase.dart';
import 'fake_eurobase.dart';

void main() {
  late FakeEurobase server;
  late List<String> said;
  final accounts = <String, dynamic>{};
  setUp(() async {
    server = await FakeEurobase.start();
    said = [];
    accounts.clear();
  });
  tearDown(() => server.stop());

  Future<int> run() => trial(
    server.url,
    FakeEurobase.key,
    accounts,
    keep: () {},
    say: said.add,
    patience: const Duration(seconds: 3),
    settle: const Duration(milliseconds: 300),
  );

  test('all good, twice, and leaves nothing behind', () async {
    expect(await run(), 0, reason: said.join('\n'));
    server.signups = 0;
    expect(await run(), 0, reason: said.join('\n'));
    expect(server.tables.values.every((t) => t.isEmpty), isTrue);
    expect(server.users, hasLength(3));
    expect(said.join(), isNot(contains('eb_pk')));
  });

  // Each broken rule, and the check that must be the one to notice. Where two
  // rules protect the same thing, both are broken.
  const cases = {
    'read poul_espaces': 'l’inconnu ne voit rien',
    'read poul_membres': 'l’inconnu ne voit rien',
    'read poul_sonnettes': 'sans compte, on ne voit rien',
    'read poul_fichiers': 'Basile ne voit plus rien',
    'insert poul_membres': 'ne peut pas entrer sans invitation',
    'insert poul_invitations': 'ni écrire un fichier, ni inviter',
    'insert poul_fichiers': 'Basile ne peut pas écrire au nom d’Alice',
    'update poul_sonnettes, read poul_sonnettes': 'ni faire sonner',
    'update poul_fichiers': 'fichier déjà envoyé',
    'delete poul_membres, read poul_membres': 'ni mettre Alice dehors',
    'delete poul_fichiers': 'ni changer ou effacer ses fichiers',
    'live': 'l’inconnu n’a rien entendu',
  };
  for (final c in cases.entries) {
    test('notices a broken rule: ${c.key}', () async {
      server.broken.addAll(c.key.split(', '));
      try {
        await run();
      } on EurobaseError {
        // Going wrong later is fine, once it has been noticed.
      }
      expect(
        said.where((l) => l.contains('ÉCHEC')).join('\n'),
        contains(c.value),
        reason: said.join('\n'),
      );
    });
  }
}
