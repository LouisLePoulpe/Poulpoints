import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:pointycastle/digests/sha256.dart';

typedef Row = Map<String, dynamic>;

/// Answers like Eurobase, as read in its public source code: same routes,
/// codes, limits and live events, plus the rules of eurobase/*.sql rewritten
/// by hand. It checks our requests; the SQL itself is checked by
/// outils/essai-sql.mjs and by the real project.
class FakeEurobase {
  FakeEurobase._(this._server);
  final HttpServer _server;
  final users = <String, (String id, String password)>{};
  final tables = <String, Map<String, Row>>{
    for (final t in [
      'poul_espaces',
      'poul_invitations',
      'poul_membres',
      'poul_sonnettes',
      'poul_fichiers',
      'poul_sauveteurs',
      'poul_gardiens',
      'poul_codes',
    ])
      t: {},
  };
  final _access = <String, (String user, DateTime expires)>{};
  final _refresh = <String, String>{};
  final _sockets = <(WebSocket, String user)>[];
  final requests = <String>[];

  /// Rules switched off on purpose, to see that the trial notices.
  final broken = <String>{};
  int tokenSeconds = 3600, tooMany = 0, signups = 0;
  bool down = false, signupsOff = false, answerLost = false;

  /// The address of the one person who may invite, and a code that always
  /// works, for trials.
  String? host, trialCode;

  /// The storage: whose each file is, and its content.
  final files = <String, (String user, List<int> bytes)>{};

  /// As when the project has no room left.
  int storage = 512 << 20;
  int _count = 0;

  Uri get url => Uri.parse('http://127.0.0.1:${_server.port}');
  static const key = 'eb_pk_test';

  /// [port] fixed: for an emulator, that sees this computer as 10.0.2.2.
  static Future<FakeEurobase> start({int port = 0}) async {
    final f = FakeEurobase._(await HttpServer.bind('127.0.0.1', port));
    f._server.listen((q) async {
      // For PoulPécule in a browser.
      q.response.headers
        ..set('access-control-allow-origin', '*')
        ..set('access-control-allow-headers', '*, authorization')
        ..set('access-control-allow-methods', '*');
      if (q.method == 'OPTIONS') return q.response.close();
      try {
        await f._handle(q);
      } catch (e, s) {
        stderr.writeln('fake: $e\n$s');
        q.response.statusCode = 500;
        await q.response.close();
      }
    });
    return f;
  }

  Future<void> stop() => _server.close(force: true);

  void cutSockets() {
    for (final (s, _) in [..._sockets]) {
      s.close();
    }
    _sockets.clear();
  }

  /// What eurobase/3-sauvegarde.modele.sql does, from the console.
  void appoint(String user) =>
      tables['poul_sauveteurs']![user] = {'id': user, 'user_id': user};

  void expireTokens() => _access.clear();

  /// Refresh tokens too: everybody has to sign in again.
  void endSessions() {
    _access.clear();
    _refresh.clear();
  }

  Row _session(String user) {
    final n = _count++;
    String b(Object o) =>
        base64Url.encode(utf8.encode(jsonEncode(o))).replaceAll('=', '');
    final t =
        '${b({'alg': 'x'})}.${b({'sub': user, 'project_id': 'p1', 'n': n})}.s';
    _access[t] = (user, DateTime.now().add(Duration(seconds: tokenSeconds)));
    _refresh['r$n'] = user;
    return {
      'access_token': t,
      'refresh_token': 'r$n',
      'expires_in': tokenSeconds,
      'token_type': 'bearer',
      'user': {'id': user},
    };
  }

  String _signUp(Row body) {
    final id =
        '00000000-0000-4000-8000-${(users.length + 1).toString().padLeft(12, '0')}';
    users[body['email'] as String] = (id, body['password'] as String);
    if (body['email'] == host) {
      tables['poul_gardiens']?[id] = {'id': id, 'user_id': id};
    }
    return id;
  }

  /// eurobase/inscription.js, with poul_inscrire.
  (int, Row) _signUpWith(Row body) {
    final codes = tables['poul_codes'];
    if (codes == null) return (404, {'error': 'function not found'});
    final print = _hash(body['code'] as String);
    final row = codes.values
        .where((r) => r['empreinte'] == print && _opens(r))
        .firstOrNull;
    if (row == null && body['code'] != trialCode) {
      return (403, {'error': 'invalid code'});
    }
    if (users.containsKey(body['email'])) return (409, {'error': 'x'});
    row?['utilise_le'] = DateTime.now().toUtc().toIso8601String();
    _signUp(body);
    return (201, {'ok': true});
  }

  static bool _opens(Row r) =>
      r['utilise_le'] == null &&
      DateTime.parse(r['expire_le'] as String).isAfter(DateTime.now());

  String? _user(String? token) {
    final a = _access[token];
    return a == null || a.$2.isBefore(DateTime.now()) ? null : a.$1;
  }

  Future<void> _handle(HttpRequest q) async {
    final path = q.uri.pathSegments;
    requests.add('${q.method} ${q.uri.path}');
    Future<void> say(int code, [Object? body]) async {
      q.response.statusCode = code;
      if (body != null) {
        q.response.headers.contentType = ContentType.json;
        q.response.write(jsonEncode(body));
      }
      await q.response.close();
    }

    if (down) return say(503, {'error': 'down'});
    if (q.uri.path == '/v1/realtime') {
      final user = _user(q.uri.queryParameters['token']);
      if (user == null || q.uri.queryParameters['project_id'] != 'p1') {
        return say(401, {'error': 'unauthorized'});
      }
      final s = await WebSocketTransformer.upgrade(q);
      s.listen((m) {
        final j = jsonDecode(m as String) as Map;
        if (j['action'] == 'subscribe') {
          _sockets.add((s, user));
          s.add(jsonEncode({'action': 'subscribed', 'channel': j['channel']}));
        }
      }, onDone: () => _sockets.removeWhere((e) => e.$1 == s));
      return;
    }
    if (q.headers.value('apikey') != key) return say(401, {'error': 'apikey'});
    final raw = await q.expand((b) => b).toList();
    if (path[1] == 'storage') return _storage(q, raw, say);
    if (raw.length > 1 << 20) return say(413, {'error': 'too large'});
    final body = raw.isEmpty
        ? <String, dynamic>{}
        : jsonDecode(utf8.decode(raw)) as Row;

    if (path[1] == 'auth') {
      switch (path[2]) {
        case 'signup':
          if (++signups > 8) return say(429, {'error': 'rate limit'});
          if (signupsOff) return say(403, {'error': 'signups disabled'});
          if (users.containsKey(body['email'])) return say(409, {'error': 'x'});
          return say(201, _session(_signUp(body)));
        case 'signin':
          if (++signups > 8) return say(429, {'error': 'rate limit'});
          final u = users[body['email']];
          if (u == null || u.$2 != body['password']) {
            return say(401, {'error': 'invalid email or password'});
          }
          return say(200, _session(u.$1));
        case 'refresh':
          final u = _refresh.remove(body['refresh_token']);
          return u == null
              ? say(401, {'error': 'invalid or expired refresh token'})
              : say(200, _session(u));
        case 'signout':
          _refresh.remove(body['refresh_token']);
          return say(204);
      }
    }
    if (tooMany > 0) {
      tooMany--;
      return say(429, {'error': 'rate limit'});
    }
    if (q.uri.path == '/v1/functions/inscription') {
      final (code, answer) = _signUpWith(body);
      if (answerLost)
        return q.response
            .detachSocket(writeHeaders: false)
            .then((s) => s.destroy());
      return say(code, answer);
    }
    final auth = q.headers.value('authorization');
    final me = _user(auth?.replaceFirst('Bearer ', ''));
    if (auth != null && me == null) return say(401, {'error': 'token expired'});
    final t = path[2], table = tables[path[2]];
    if (table == null) return say(404, {'error': 'table not found: $t'});
    final denied = {'error': 'row-level security policy denied this operation'};

    switch (q.method) {
      case 'GET':
        final p = q.uri.queryParametersAll;
        var l = table.values.where((r) => _reads(t, r, me)).toList();
        for (final e in p.entries) {
          if (const {'select', 'order', 'limit', 'offset'}.contains(e.key)) {
            continue;
          }
          for (final f in e.value) {
            final op = f.substring(0, f.indexOf('.'));
            final v = f.substring(op.length + 1);
            l = l.where((r) {
              final c = '${r[e.key]}'.compareTo(v);
              return switch (op) {
                'eq' => c == 0,
                'gt' => c > 0,
                'gte' => c >= 0,
                _ => throw UnsupportedError(op),
              };
            }).toList();
          }
        }
        if (p['order'] case [final o]) {
          final [c, ...way] = o.split('.');
          l.sort((a, b) => '${a[c]}'.compareTo('${b[c]}'));
          if (way.contains('desc')) l = l.reversed.toList();
        } else {
          l.shuffle(); // No order asked: none promised.
        }
        final limit = int.parse(p['limit']?.single ?? '20').clamp(1, 1000);
        final cols = p['select']?.single.split(',');
        return say(200, {
          'data': [
            for (final r in l.take(limit))
              cols == null ? r : {for (final c in cols) c: r[c]},
          ],
          'count': l.length,
        });
      case 'POST':
        final now = DateTime.now().toUtc().toIso8601String();
        final r = <String, dynamic>{
          if (const {'poul_invitations', 'poul_codes'}.contains(t)) ...{
            'id': 'inv${_count++}',
            'expire_le': DateTime.now()
                .add(Duration(days: t == 'poul_codes' ? 7 : 1))
                .toUtc()
                .toIso8601String(),
          },
          'cree_le': now,
          ...body,
        };
        if (!_inserts(t, r, me) || !_reads(t, r, me, asNew: true)) {
          return say(403, denied);
        }
        if (!_valid(t, r)) return say(400, {'error': 'check constraint'});
        if (table.containsKey(r['id'])) {
          return say(409, {'error': 'a record with this id already exists'});
        }
        table[r['id'] as String] = r;
        await say(201, r);
        return _tell(t, 'INSERT', r);
      case 'PATCH':
        final r = table[path[3]];
        if (r == null || !_reads(t, r, me) || !_updates(t, r, me)) {
          return say(404, {'error': 'row not found'});
        }
        final n = {...r, ...body};
        if (!_updates(t, n, me)) return say(403, denied);
        if (!_valid(t, n)) return say(400, {'error': 'check constraint'});
        table[path[3]] = n;
        await say(200, n);
        return _tell(t, 'UPDATE', n);
      case 'DELETE':
        final r = table[path[3]];
        if (r == null || !_reads(t, r, me) || !_deletes(t, r, me)) {
          return say(404, {'error': 'row not found'});
        }
        table.remove(path[3]);
        if (t == 'poul_espaces') {
          for (final o in tables.values) {
            o.removeWhere((_, x) => x['espace_id'] == r['id']);
          }
        }
        return say(204);
    }
    return say(405);
  }

  /// As in the public client: a form with « file » and « key »; everybody only
  /// sees their own files.
  Future<void> _storage(
    HttpRequest q,
    List<int> raw,
    Future<void> Function(int, [Object?]) say,
  ) async {
    if (tooMany > 0) {
      tooMany--;
      return say(429, {'error': 'rate limit'});
    }
    final me = _user(
      q.headers.value('authorization')?.replaceFirst('Bearer ', ''),
    );
    if (me == null) return say(401, {'error': 'token expired'});
    final path = q.uri.pathSegments;
    if (q.method == 'POST' && path.last == 'upload') {
      final parts = _form(q.headers.contentType!.parameters['boundary']!, raw);
      final key = utf8.decode(parts['key']!), bytes = parts['file']!;
      if (bytes.length > 10 * 1000 * 1000) return say(413, {'error': 'large'});
      final used = files.values.fold<int>(0, (a, f) => a + f.$2.length);
      if (used + bytes.length > storage) return say(507, {'error': 'full'});
      if (files[key] case (final owner, _) when owner != me) {
        return say(403, {'error': 'not yours'});
      }
      files[key] = (me, bytes);
      return say(201, {'key': key, 'size': bytes.length});
    }
    if (q.method == 'GET' && path.length == 2) {
      final p = q.uri.queryParameters;
      final mine = [
        for (final e in files.entries)
          if (e.value.$1 == me && e.key.startsWith(p['prefix'] ?? '')) e.key,
      ]..sort();
      final from = int.parse(p['cursor'] ?? '0');
      final limit = int.parse(p['limit'] ?? '100').clamp(1, listed);
      final page = mine.skip(from).take(limit).toList();
      final more = from + page.length < mine.length;
      return say(200, {
        'objects': [
          for (final k in page) {'key': k, 'size': files[k]!.$2.length},
        ],
        'has_more': more,
        'next_cursor': more ? '${from + page.length}' : null,
      });
    }
    final key = path[2], file = files[key];
    if (file == null || file.$1 != me) return say(404, {'error': 'not found'});
    if (q.method == 'DELETE') {
      files.remove(key);
      return say(200, {});
    }
    q.response.add(file.$2);
    await q.response.close();
  }

  /// How many files a page of the list holds at most.
  int listed = 1000;

  static Map<String, List<int>> _form(String boundary, List<int> raw) {
    // Latin-1 keeps one character per byte.
    final text = latin1.decode(raw), out = <String, List<int>>{};
    for (final part in text.split('--$boundary')) {
      final cut = part.indexOf('\r\n\r\n');
      final name = RegExp('name="([^"]*)"').firstMatch(part)?[1];
      if (cut < 0 || name == null) continue;
      out[name] = latin1.encode(part.substring(cut + 4, part.length - 2));
    }
    return out;
  }

  // Only the owner of the row hears about it.
  void _tell(String t, String type, Row r) {
    for (final (s, user) in _sockets) {
      if (user == r['user_id'] || broken.contains('live')) {
        s.add(jsonEncode({'channel': 'db:$t', 'type': type, 'record': r}));
      }
    }
  }

  bool _owns(Object? space, String? me) =>
      me != null && tables['poul_espaces']![space]?['user_id'] == me;
  bool _member(Object? space, String? me) =>
      me != null && tables['poul_membres']!.containsKey('${space}_$me');

  bool _reads(String t, Row r, String? me, {bool asNew = false}) {
    if (broken.contains('read $t')) return true;
    final mine = me != null && r['user_id'] == me;
    return switch (t) {
      'poul_espaces' => mine,
      'poul_invitations' =>
        mine ||
            (me != null &&
                DateTime.parse(
                  r['expire_le'] as String,
                ).isAfter(DateTime.now())),
      'poul_membres' => mine || _owns(r['espace_id'], me),
      'poul_sauveteurs' || 'poul_gardiens' || 'poul_codes' => mine,
      'poul_fichiers' =>
        _member(r['espace_id'], me) ||
            tables['poul_sauveteurs']!.containsKey(me),
      _ => _member(r['espace_id'], me),
    };
  }

  bool _inserts(String t, Row r, String? me) {
    if (broken.contains('insert $t')) return true;
    if (me == null || r['user_id'] != me) return false;
    final s = r['espace_id'];
    return switch (t) {
      'poul_espaces' => true,
      'poul_sauveteurs' || 'poul_gardiens' => false,
      'poul_codes' =>
        r['utilise_le'] == null && tables['poul_gardiens']!.containsKey(me),
      'poul_invitations' => _owns(s, me),
      'poul_membres' =>
        _owns(s, me) ||
            r['preuve'] != null &&
                tables['poul_invitations']!.values.any(
                  (i) =>
                      i['espace_id'] == s &&
                      _reads('poul_invitations', i, me) &&
                      i['empreinte'] == _hash(r['preuve'] as String),
                ),
      _ => _member(s, me),
    };
  }

  bool _updates(String t, Row r, String? me) =>
      broken.contains('update $t') ||
      t == 'poul_sonnettes' && _member(r['espace_id'], me);

  bool _deletes(String t, Row r, String? me) =>
      broken.contains('delete $t') ||
      me != null &&
          (r['user_id'] == me ||
              const {'poul_membres', 'poul_sonnettes'}.contains(t) &&
                  _owns(r['espace_id'], me));

  bool _valid(String t, Row r) => switch (t) {
    'poul_espaces' => RegExp(r'^[0-9a-f]{32}$').hasMatch('${r['id']}'),
    'poul_membres' ||
    'poul_sonnettes' => r['id'] == '${r['espace_id']}_${r['user_id']}',
    'poul_fichiers' =>
      RegExp(r'^[0-9a-f]{16}-[0-9]{8}[.]poul$').hasMatch('${r['nom']}') &&
          '${r['contenu']}'.length <= 900000 &&
          r['id'] == '${r['espace_id']}_${r['nom']}_${r['partie']}',
    _ => RegExp(r'^[0-9a-f]{64}$').hasMatch('${r['empreinte']}'),
  };

  static String _hash(String s) => [
    for (final b in SHA256Digest().process(utf8.encode(s)))
      b.toRadixString(16).padLeft(2, '0'),
  ].join();
}
