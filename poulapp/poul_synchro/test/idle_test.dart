import 'dart:convert';
import 'dart:io';
import 'dart:isolate';

import 'package:poul_synchro/eurobase.dart';
import 'package:test/test.dart';

/// Answers one request per connection, promises to keep it open, then closes
/// it shortly after, as a server does with a phone that went to sleep.
Future<void> _impatient(SendPort out) async {
  final s = await ServerSocket.bind('127.0.0.1', 0);
  out.send(s.port);
  s.listen((c) {
    var asked = false;
    c.listen((_) async {
      if (asked) return;
      asked = true;
      const body = '{"data":[],"count":0}';
      c.write(
        'HTTP/1.1 200 OK\r\ncontent-type: application/json\r\n'
        'connection: keep-alive\r\ncontent-length: ${body.length}\r\n\r\n$body',
      );
      await c.flush();
      await Future<void>.delayed(const Duration(milliseconds: 100));
      c.destroy();
    }, onError: (_) {});
  });
}

void main() {
  late Isolate server;
  late Uri url;
  setUp(() async {
    final port = ReceivePort();
    server = await Isolate.spawn(_impatient, port.sendPort);
    url = Uri.parse('http://127.0.0.1:${await port.first}');
  });
  tearDown(() => server.kill());

  String part(Object o) => base64Url.encode(utf8.encode(jsonEncode(o)));
  Eurobase open({Duration idle = const Duration(seconds: 10)}) => Eurobase(
    url,
    'eb_pk_test',
    idle: idle,
    session: Session(
      '${part({})}.${part({'project_id': 'p'})}.s',
      'r',
      'me',
      DateTime.now().add(const Duration(hours: 1)),
    ),
  );

  test('reading after a sleep works', () async {
    final e = open();
    await e.rows('poul_fichiers', {});
    // Nothing runs meanwhile, not even the news that the server hung up.
    sleep(const Duration(milliseconds: 400));
    expect(await e.rows('poul_fichiers', {}), isEmpty);
  });

  test('writing after a sleep takes a new connection', () async {
    final e = open(idle: const Duration(milliseconds: 300));
    await e.insert('poul_fichiers', {});
    sleep(const Duration(milliseconds: 400));
    await e.insert('poul_fichiers', {});
  });

  test('a write that was cut is not sent twice behind our back', () async {
    final e = open();
    await e.insert('poul_fichiers', {});
    sleep(const Duration(milliseconds: 400));
    await expectLater(e.insert('poul_fichiers', {}), throwsException);
  });
}
