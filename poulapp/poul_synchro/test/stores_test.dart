import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:poul_synchro/folder_store.dart';
import 'package:poul_synchro/poul_synchro.dart';
import 'package:test/test.dart';

/// Just enough WebDAV to check our requests. Not a substitute for Koofr.
Future<(HttpServer, Map<String, Uint8List>)> miniDav() async {
  final files = <String, Uint8List>{};
  final folders = {'/'};
  final server = await HttpServer.bind('127.0.0.1', 0);
  server.listen((q) async {
    final path = q.uri.path;
    final body = Uint8List.fromList(await q.expand((b) => b).toList());
    final a = q.response;
    String parent(String p) =>
        p.substring(0, p.substring(0, p.length - 1).lastIndexOf('/') + 1);
    if (q.headers.value('authorization') !=
        'Basic ${base64.encode(utf8.encode('louis:secret'))}') {
      a.statusCode = 401;
    } else {
      switch (q.method) {
        case 'PROPFIND' when folders.contains(path):
          a.statusCode = 207;
          final l = [path, ...files.keys.where((f) => parent(f) == path)];
          a.write(
            '<?xml version="1.0"?><D:multistatus xmlns:D="DAV:">'
            '${l.map((h) => '<D:response><D:href>$h</D:href></D:response>').join()}'
            '</D:multistatus>',
          );
        case 'MKCOL':
          a.statusCode = folders.contains(path) ? 405 : 201;
          folders.add(path);
        case 'PUT' when !folders.contains(parent(path)):
          a.statusCode = 409;
        case 'PUT'
            when files.containsKey(path) &&
                q.headers.value('if-none-match') == '*':
          a.statusCode = 412;
        case 'PUT':
          files[path] = body;
          a.statusCode = 201;
        case 'GET' when files.containsKey(path):
          a.add(files[path]!);
        case 'DELETE' when files.containsKey(path):
          files.remove(path);
          a.statusCode = 204;
        default:
          a.statusCode = 404;
      }
    }
    await a.close();
  });
  return (server, files);
}

Future<void> contract(BlobStore s) async {
  const n = '0123456789abcdef-00000001.poul';
  expect(await s.list(), isEmpty);
  expect(await s.read(n), isNull);
  await s.create(n, Uint8List.fromList([1, 2, 255]));
  expect(await s.list(), [n]);
  expect(await s.read(n), [1, 2, 255]);
  await expectLater(s.create(n, Uint8List(1)), throwsA(isA<BlobExists>()));
  expect(await s.read(n), [1, 2, 255]);
  await s.delete(n);
  await s.delete(n);
  expect(await s.list(), isEmpty);
}

Future<void> exchange(BlobStore a, BlobStore b) async {
  final k = SpaceKey.create('Famille');
  final x = Replica(k), y = Replica(k);
  x.put('pitance/article', 'lait', {'nom': 'Lait'});
  expect((await x.sync(a)).complete, isTrue);
  expect((await y.sync(b)).received, 1);
  expect(y.get('pitance/article', 'lait'), {'nom': 'Lait'});
}

void main() {
  test('folder (like kDrive on the computer)', () async {
    final d = await Directory.systemTemp.createTemp('poul');
    addTearDown(() => d.delete(recursive: true));
    await contract(FolderStore(Directory('${d.path}/Poulp/famille')));
    await exchange(FolderStore(d), FolderStore(d));
  });

  test('WebDAV (like Koofr)', () async {
    final (server, _) = await miniDav();
    addTearDown(() => server.close(force: true));
    final u = Uri.parse('http://127.0.0.1:${server.port}/Poulp/famille');
    await contract(WebDavStore(u, 'louis', 'secret'));
    await exchange(
      WebDavStore(u, 'louis', 'secret'),
      WebDavStore(u, 'louis', 'secret'),
    );
    final wrong = await Replica(
      SpaceKey.create('x'),
    ).sync(WebDavStore(u, 'louis', 'non'));
    expect(wrong.unreachable, 1);
  });

  test('WebDAV refuses to send a password without https', () {
    expect(
      () => WebDavStore(Uri.parse('http://exemple.eu/x'), 'a', 'b'),
      throwsArgumentError,
    );
  });
}
