/// The common server of the Poulp apps, on Eurobase: accounts, spaces, sealed
/// files and live updates. No dart:io here either.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import 'package:http/http.dart' as http;
import 'package:pointycastle/digests/sha256.dart';
import 'package:web_socket_channel/web_socket_channel.dart';

import 'poul_synchro.dart';

class EurobaseError implements Exception {
  EurobaseError(this.status, this.message);
  final int status;
  final String message;
  bool get refused => status == 403;
  bool get exists => status == 409;
  bool get missing => status == 404;
  @override
  String toString() => 'Eurobase $status: $message';
}

/// The session ended: the person has to sign in again.
class SignedOut implements Exception {
  @override
  String toString() => 'SignedOut';
}

class Session {
  Session(this.access, this.refresh, this.userId, this.expires);

  factory Session.fromServer(Map<String, dynamic> j) => Session(
    j['access_token'] as String,
    j['refresh_token'] as String,
    (j['user'] as Map)['id'] as String,
    DateTime.now().add(
      Duration(seconds: (j['expires_in'] as num?)?.toInt() ?? 3600),
    ),
  );

  factory Session.fromJson(Map<String, dynamic> j) => Session(
    j['access'] as String,
    j['refresh'] as String,
    j['user'] as String,
    DateTime.parse(j['expires'] as String),
  );

  final String access, refresh, userId;
  final DateTime expires;

  /// Secret: to keep in the device's secure storage only.
  Map<String, dynamic> toJson() => {
    'access': access,
    'refresh': refresh,
    'user': userId,
    'expires': expires.toIso8601String(),
  };
}

class Eurobase {
  Eurobase(
    this.url,
    this.publicKey, {
    this.session,
    http.Client Function() newClient = http.Client.new,
    this.idle = const Duration(seconds: 10),
  }) : _newClient = newClient {
    if (!publicKey.startsWith('eb_pk_')) {
      throw ArgumentError('Only the public key (eb_pk_…) may be in an app');
    }
    const local = {'localhost', '127.0.0.1', '::1'};
    if (url.scheme != 'https' && !local.contains(url.host)) {
      throw ArgumentError('Eurobase needs https');
    }
  }

  final Uri url;
  final String publicKey;
  final http.Client Function() _newClient;

  /// After that long without a request, the kept connection may be dead
  /// without our knowing: the server hangs up while a phone sleeps.
  final Duration idle;
  http.Client? _http;
  DateTime _lastUse = DateTime.now();
  int _busy = 0;

  Future<http.Response> _exchange(
    http.BaseRequest r, {
    Duration limit = const Duration(seconds: 30),
  }) async {
    if (_busy == 0 && DateTime.now().difference(_lastUse).abs() > idle) {
      _http?.close();
      _http = null;
    }
    _busy++;
    try {
      return await http.Response.fromStream(
        await (_http ??= _newClient()).send(r),
      ).timeout(limit);
    } finally {
      _busy--;
      _lastUse = DateTime.now();
    }
  }

  Session? session;

  /// Called at each change: a refresh token is only good once, so the new one
  /// must be stored right away.
  void Function(Session?)? onSession;

  /// Signs in again by itself when the session is over, if the app can.
  Future<void> Function()? signInAgain;

  void _set(Session? s) {
    session = s;
    onSession?.call(s);
  }

  Future<void> signUp(String email, String password) =>
      _enter('signup', {'email': email, 'password': password, 'locale': 'fr'});

  /// Creates the account only: see eurobase/inscription.js. Refused when the
  /// invitation [code] is not good; missing when the server has no such thing.
  Future<void> signUpWith(String code, String email, String password) => _send(
    'POST',
    '/v1/functions/inscription',
    body: {'code': code, 'email': email, 'password': password},
  );

  Future<void> signIn(String email, String password) =>
      _enter('signin', {'email': email, 'password': password});

  Future<void> _enter(String how, Map<String, Object?> body) async {
    final j = await _send('POST', '/v1/auth/$how', body: body);
    if (j is! Map<String, dynamic> || j['access_token'] == null) {
      throw EurobaseError(403, 'email_not_confirmed');
    }
    _set(Session.fromServer(j));
  }

  Future<void> signOut() async {
    final s = session;
    _set(null);
    if (s == null) return;
    await _send('POST', '/v1/auth/signout', body: {'refresh_token': s.refresh});
  }

  Future<void>? _refreshing;

  Future<void> _refresh() => _refreshing ??= () async {
    final s = session;
    if (s == null) throw SignedOut();
    try {
      final j = await _send(
        'POST',
        '/v1/auth/refresh',
        body: {'refresh_token': s.refresh},
      );
      _set(
        Session.fromServer({
          'user': {'id': s.userId},
          ...j as Map,
        }),
      );
    } on EurobaseError catch (e) {
      if (e.status != 401 && e.status != 403) rethrow;
      try {
        if (signInAgain case final again?) return await again();
      } on EurobaseError catch (e) {
        // Only a refusal ends the session; a server in trouble does not.
        if (e.status != 401 && e.status != 403) rethrow;
      }
      _set(null);
      throw SignedOut();
    }
  }().whenComplete(() => _refreshing = null);

  /// A token good for at least one more minute.
  Future<String> freshToken() async {
    if (session == null) throw SignedOut();
    final limit = DateTime.now().add(const Duration(minutes: 1));
    if (session!.expires.isBefore(limit)) await _refresh();
    return session!.access;
  }

  String get userId => session?.userId ?? (throw SignedOut());

  Future<Object?> _send(
    String method,
    String path, {
    Map<String, String>? query,
    Object? body,
    String? token,
  }) async {
    for (var attempt = 0; ; attempt++) {
      final r =
          http.Request(method, url.replace(path: path, queryParameters: query))
            ..headers['apikey'] = publicKey
            ..followRedirects = false;
      if (token != null) r.headers['authorization'] = 'Bearer $token';
      if (body != null) {
        r.headers['content-type'] = 'application/json';
        r.body = jsonEncode(body);
      }
      final http.Response a;
      try {
        a = await _exchange(r);
      } on http.ClientException {
        // Cut in between. Reading again is harmless; a write may have gone
        // through, so that is left to the caller.
        if (method != 'GET' || attempt > 0) rethrow;
        continue;
      }
      // Too many requests: nothing was done, so trying again is safe.
      if (a.statusCode == 429 && attempt < 4 && !path.startsWith('/v1/auth/')) {
        await Future<void>.delayed(Duration(milliseconds: 400 << attempt));
        continue;
      }
      Object? j;
      try {
        j = a.bodyBytes.isEmpty ? null : jsonDecode(utf8.decode(a.bodyBytes));
      } on FormatException {
        if (a.statusCode ~/ 100 == 2) {
          throw EurobaseError(502, 'unreadable answer');
        }
      }
      if (a.statusCode ~/ 100 == 2) return j;
      throw EurobaseError(
        a.statusCode,
        j is Map && j['error'] is String ? j['error'] as String : 'HTTP error',
      );
    }
  }

  Future<Object?> _db(
    String method,
    String path, {
    Map<String, String>? query,
    Object? body,
  }) async {
    Future<Object?> go(String token) =>
        _send(method, '/v1/db/$path', query: query, body: body, token: token);
    final token = await freshToken();
    try {
      return await go(token);
    } on EurobaseError catch (e) {
      if (e.status != 401) rethrow;
      if (session?.access == token) await _refresh();
      return go(await freshToken());
    }
  }

  /// Same as [_db], with bytes: the storage of files.
  Future<Uint8List> _files(
    String method,
    String path, {
    Map<String, String>? query,
    (String key, Uint8List bytes)? upload,
  }) async {
    Future<Uint8List> go(String token) async {
      for (var attempt = 0; ; attempt++) {
        final to = url.replace(path: path, queryParameters: query);
        final http.BaseRequest r = upload == null
            ? http.Request(method, to)
            : (http.MultipartRequest(method, to)
                ..fields['key'] = upload.$1
                ..files.add(
                  http.MultipartFile.fromBytes(
                    'file',
                    upload.$2,
                    filename: upload.$1,
                  ),
                ));
        r.headers['apikey'] = publicKey;
        r.headers['authorization'] = 'Bearer $token';
        r.followRedirects = false;
        final a = await _exchange(r, limit: const Duration(minutes: 3));
        if (a.statusCode ~/ 100 == 2) return a.bodyBytes;
        if (a.statusCode == 429 && attempt < 4) {
          await Future<void>.delayed(Duration(milliseconds: 400 << attempt));
          continue;
        }
        throw EurobaseError(a.statusCode, a.reasonPhrase ?? 'HTTP error');
      }
    }

    final token = await freshToken();
    try {
      return await go(token);
    } on EurobaseError catch (e) {
      if (e.status != 401) rethrow;
      if (session?.access == token) await _refresh();
      return go(await freshToken());
    }
  }

  Future<List<Map<String, dynamic>>> rows(
    String table,
    Map<String, String> query,
  ) async {
    final j = await _db('GET', table, query: query);
    return ((j as Map)['data'] as List? ?? []).cast<Map<String, dynamic>>();
  }

  Future<void> insert(String table, Map<String, Object?> row) =>
      _db('POST', table, body: row);

  Future<void> update(String table, String id, Map<String, Object?> row) =>
      _db('PATCH', '$table/$id', body: row);

  Future<void> delete(String table, String id) => _db('DELETE', '$table/$id');
}

/// All the server ever knows of an invitation code.
String fingerprint(String s) => [
  for (final b in SHA256Digest().process(utf8.encode(s)))
    b.toRadixString(16).padLeft(2, '0'),
].join();

/// Who may reach which space.
class EurobaseSpaces {
  EurobaseSpaces(this.api);
  final Eurobase api;

  Future<void> _unlessThere(Future<void> insert) async {
    try {
      await insert;
    } on EurobaseError catch (e) {
      if (!e.exists) rethrow;
    }
  }

  Map<String, Object?> _me(String space) => {
    'id': '${space}_${api.userId}',
    'espace_id': space,
    'user_id': api.userId,
  };

  /// Can be called again after a failure half-way.
  Future<void> create(SpaceKey space) async {
    await _unlessThere(
      api.insert('poul_espaces', {'id': space.id, 'user_id': api.userId}),
    );
    await _unlessThere(api.insert('poul_membres', _me(space.id)));
    await _unlessThere(api.insert('poul_sonnettes', _me(space.id)));
  }

  /// For a QR code, good for a day. It holds the key of the space: as secret
  /// as a password. The server only gets the fingerprint of the code.
  Future<String> invite(SpaceKey space) async {
    final code = randomId(16);
    await api.insert('poul_invitations', {
      'espace_id': space.id,
      'user_id': api.userId,
      'empreinte': fingerprint(code),
    });
    return '${space.invitation}.$code';
  }

  /// To call once everybody is in.
  Future<void> closeInvitations(String space) async {
    for (final i in await api.rows('poul_invitations', {
      'select': 'id',
      'espace_id': 'eq.$space',
      'user_id': 'eq.${api.userId}',
      'limit': '1000',
    })) {
      try {
        await api.delete('poul_invitations', i['id'] as String);
      } on EurobaseError catch (e) {
        // Closed meanwhile from another device.
        if (!e.missing) rethrow;
      }
    }
  }

  Future<SpaceKey> join(String invitation) async {
    final text = invitation.trim();
    final cut = text.lastIndexOf('.');
    if (cut < 10) throw const Unreadable('invitation');
    final space = SpaceKey.fromInvitation(text.substring(0, cut));
    try {
      await _unlessThere(
        api.insert('poul_membres', {
          ..._me(space.id),
          'preuve': text.substring(cut + 1),
        }),
      );
    } on EurobaseError catch (e) {
      // An outdated code does not matter to somebody already in.
      if (!e.refused || !await isMember(space.id)) rethrow;
    }
    await _unlessThere(api.insert('poul_sonnettes', _me(space.id)));
    return space;
  }

  Future<bool> isMember(String space) async => (await api.rows('poul_membres', {
    'select': 'id',
    'id': 'eq.${space}_${api.userId}',
  })).isNotEmpty;

  Future<List<String>> members(String space) async => [
    for (final r in await api.rows('poul_sonnettes', {
      'select': 'id',
      'espace_id': 'eq.$space',
      'limit': '1000',
    }))
      (r['id'] as String).split('_').last,
  ];

  /// By the owner, or by oneself to leave. What was already received stays on
  /// the device: follow with [Replica.renewed] to change the key.
  Future<void> remove(String space, String user) async {
    // A code still open would let them straight back in.
    if (user != api.userId) await closeInvitations(space);
    await api.delete('poul_sonnettes', '${space}_$user');
    await api.delete('poul_membres', '${space}_$user');
  }
}

/// The sealed files of one space.
class EurobaseStore implements BlobStore {
  EurobaseStore(
    this.api,
    this.space, {
    this.partSize = 700000,
    this.prefix = '',
  });
  final Eurobase api;
  final String space;

  /// Only the files whose name begins this way: for an app that keeps many
  /// things in one space and reads them one at a time.
  final String prefix;

  /// A request may weigh 1 MB at most: bigger files travel in parts.
  final int partSize;

  static const _table = 'poul_fichiers';
  final Map<String, List<Map<String, dynamic>>> _ahead = {};

  String _n(int i) => i.toString().padLeft(3, '0');
  String _id(String name, int part) => '${space}_${name}_${_n(part)}';

  @override
  Future<List<String>> list() async {
    _ahead.clear();
    final names = <String>[];
    final size = prefix.isEmpty ? 1000 : 60;
    var after = prefix.isEmpty ? '' : '${space}_$prefix';
    while (true) {
      final page = await api.rows(_table, {
        'select': 'id,nom,partie',
        'espace_id': 'eq.$space',
        'order': 'id.asc',
        'limit': '$size',
        if (after != '') 'id': 'gt.$after',
      });
      for (final r in page) {
        final name = r['nom'] as String;
        // In order: what follows belongs to others.
        if (!name.startsWith(prefix)) return names;
        if (r['partie'] == '001') names.add(name);
      }
      if (page.length < size) return names;
      after = page.last['id'] as String;
    }
  }

  @override
  Future<Uint8List?> read(String name) async {
    var rows = _ahead.remove(name);
    if (rows == null) {
      // The next files of the same device are wanted too, most of the time.
      _ahead.clear();
      final device = name.split('-').first;
      final page = await api.rows(_table, {
        'select': 'id,nom,partie,parties,contenu',
        'espace_id': 'eq.$space',
        'nom': 'gte.$name',
        'order': 'id.asc',
        'limit': '12',
      });
      for (final r in page) {
        final n = r['nom'] as String;
        if (n.startsWith(device)) (_ahead[n] ??= []).add(r);
      }
      rows = _ahead.remove(name);
      if (rows == null) return null;
    }
    final count = int.parse(rows.first['parties'] as String);
    final parts = {for (final r in rows) r['partie'] as String: r['contenu']};
    for (var i = 1; i <= count; i++) {
      if (parts[_n(i)] != null) continue;
      final r = await api.rows(_table, {
        'select': 'contenu',
        'id': 'eq.${_id(name, i)}',
      });
      // Its device has just merged and removed it.
      if (r.isEmpty) return null;
      parts[_n(i)] = r.single['contenu'];
    }
    return base64.decode(
      [for (var i = 1; i <= count; i++) parts[_n(i)]].join(),
    );
  }

  @override
  Future<void> create(String name, Uint8List bytes) async {
    final text = base64.encode(bytes);
    final count = max(1, (text.length / partSize).ceil());
    if (count > 999) throw EurobaseError(413, 'file too big');
    Future<void> put(int i) => api.insert(_table, {
      'id': _id(name, i),
      'espace_id': space,
      'user_id': api.userId,
      'nom': name,
      'partie': _n(i),
      'parties': _n(count),
      'contenu': text.substring(
        (i - 1) * partSize,
        min(i * partSize, text.length),
      ),
    });
    // The first part goes last: a file shows up only once complete.
    for (var i = count; i >= 1; i--) {
      try {
        await put(i);
      } on EurobaseError catch (e) {
        if (!e.exists) rethrow;
        if (i == 1 ||
            (await api.rows(_table, {
              'select': 'id',
              'id': 'eq.${_id(name, 1)}',
            })).isNotEmpty) {
          throw BlobExists(name);
        }
        // Left by a sending cut short: that part is of no use to anyone.
        await api.delete(_table, _id(name, i));
        await put(i);
      }
    }
  }

  @override
  Future<void> delete(String name) async {
    final rows = await api.rows(_table, {
      'select': 'id',
      'espace_id': 'eq.$space',
      'nom': 'eq.$name',
      'order': 'id.asc',
      'limit': '1000',
    });
    for (final r in rows) {
      try {
        await api.delete(_table, r['id'] as String);
      } on EurobaseError catch (e) {
        if (!e.missing) rethrow;
      }
    }
  }
}

/// The large files of one person: photos and documents, sealed by the app
/// before they come here. The server gives them back to that person only.
class EurobaseFiles {
  EurobaseFiles(this.api);
  final Eurobase api;

  /// What the server takes at once.
  static const largest = 10 * 1000 * 1000;

  String get _mine => 'poul-${api.userId}-';
  String _path(String name) =>
      '/v1/storage/${Uri.encodeComponent('$_mine$name')}';

  /// Replaces the one of the same name.
  Future<void> write(String name, Uint8List bytes) async {
    if (bytes.length > largest) throw EurobaseError(413, 'file too big');
    await api._files(
      'POST',
      '/v1/storage/upload',
      upload: ('$_mine$name', bytes),
    );
  }

  /// Null when it is not there.
  Future<Uint8List?> read(String name) async {
    try {
      return await api._files('GET', _path(name));
    } on EurobaseError catch (e) {
      if (e.missing) return null;
      rethrow;
    }
  }

  Future<void> delete(String name) async {
    try {
      await api._files('DELETE', _path(name));
    } on EurobaseError catch (e) {
      if (!e.missing) rethrow;
    }
  }

  /// Names and sizes.
  Future<Map<String, int>> list([String prefix = '']) async {
    final all = <String, int>{};
    String? cursor;
    do {
      final page =
          jsonDecode(
                utf8.decode(
                  await api._files(
                    'GET',
                    '/v1/storage',
                    query: {
                      'prefix': '$_mine$prefix',
                      'limit': '1000',
                      'cursor': ?cursor,
                    },
                  ),
                ),
              )
              as Map;
      for (final o in page['objects'] as List? ?? const []) {
        final key = (o as Map)['key'] as String;
        if (key.startsWith(_mine)) {
          all[key.substring(_mine.length)] = (o['size'] as num?)?.toInt() ?? 0;
        }
      }
      final next = page['has_more'] == true ? page['next_cursor'] : null;
      cursor = next is String && next.isNotEmpty && next != cursor
          ? next
          : null;
    } while (cursor != null);
    return all;
  }
}

/// Tells at once which space has something new.
class EurobaseLive {
  EurobaseLive(this.api, {this.onConnected, required this.onRing});
  final Eurobase api;

  /// After each connection: rings may have been missed in between.
  final void Function()? onConnected;
  final void Function(String space, String? device) onRing;

  WebSocketChannel? _socket;
  Timer? _again;
  int _failures = 0;
  bool _on = false;

  /// Whether the server would tell about a change right now.
  bool connected = false;

  void start() {
    if (_on) return;
    _on = true;
    unawaited(_connect());
  }

  Future<void> stop() async {
    _on = false;
    _again?.cancel();
    final s = _socket;
    _socket = null;
    await s?.sink.close().timeout(
      const Duration(seconds: 2),
      onTimeout: () => null,
    );
  }

  Future<void> _connect() async {
    WebSocketChannel? s;
    try {
      final token = await api.freshToken();
      if (!_on) return;
      final claims =
          jsonDecode(
                utf8.decode(
                  base64Url.decode(base64Url.normalize(token.split('.')[1])),
                ),
              )
              as Map;
      s = WebSocketChannel.connect(
        api.url.replace(
          scheme: api.url.scheme == 'https' ? 'wss' : 'ws',
          path: '/v1/realtime',
          queryParameters: {
            'token': token,
            if (claims['project_id'] is String)
              'project_id': claims['project_id'] as String,
          },
        ),
      );
      _socket = s;
      await s.ready.timeout(const Duration(seconds: 20));
      s.sink.add(
        jsonEncode({'action': 'subscribe', 'channel': 'db:poul_sonnettes'}),
      );
      await for (final m in s.stream) {
        if (!_on) return;
        final j = m is String ? jsonDecode(m) : null;
        if (j is! Map) continue;
        if (j['action'] == 'subscribed') {
          _failures = 0;
          connected = true;
          onConnected?.call();
        }
        final r = j['record'];
        if (j['channel'] == 'db:poul_sonnettes' &&
            r is Map &&
            r['coup'] is String &&
            r['espace_id'] is String) {
          onRing(r['espace_id'] as String, r['appareil'] as String?);
        }
      }
    } on SignedOut {
      _on = false;
    } catch (_) {
      // Offline, or the server let go: tried again below.
    }
    if (identical(_socket, s)) _socket = null;
    connected = false;
    if (!_on) return;
    final wait = min(30000, 1000 << min(_failures++, 5));
    _again = Timer(
      Duration(milliseconds: wait + Random().nextInt(500)),
      () => unawaited(_connect()),
    );
  }

  /// Rings for every member, one's own other devices included.
  static Future<void> ring(Eurobase api, String space, String device) async {
    final bells = await api.rows('poul_sonnettes', {
      'select': 'id',
      'espace_id': 'eq.$space',
      'limit': '1000',
    });
    final blow = {'coup': randomId(8), 'appareil': device};
    await Future.wait([
      for (final b in bells)
        api.update('poul_sonnettes', b['id'] as String, blow),
    ]);
  }
}

/// Keeps one device up to date: sends what changes here, fetches what changes
/// elsewhere, and tries again by itself when the network comes back.
class LiveSync {
  LiveSync(this.api, this.replicas, {this.onSynced}) {
    _live = EurobaseLive(
      api,
      onConnected: () => replicas.forEach(_soon),
      onRing: (space, device) {
        for (final r in replicas) {
          if (r.space.id == space && r.device != device) _soon(r);
        }
      },
    );
  }

  final Eurobase api;
  final List<Replica> replicas;
  final void Function(Replica, SyncReport)? onSynced;

  /// One more space to keep up to date, on the same connection.
  void follow(Replica r) {
    if (!replicas.contains(r)) replicas.add(r);
    _soon(r);
  }

  void unfollow(Replica r) {
    replicas.remove(r);
    _timers.remove(r)?.cancel();
    _failures.remove(r);
    _bellDue.remove(r);
  }

  late final EurobaseLive _live;
  bool get connected => _live.connected;
  final Map<Replica, Timer> _timers = {};
  final Map<Replica, int> _failures = {};
  final Set<Replica> _bellDue = {};
  bool _on = false;

  void start() {
    _on = true;
    _live.start();
    replicas.forEach(_soon);
  }

  Future<void> stop() async {
    _on = false;
    for (final t in _timers.values) {
      t.cancel();
    }
    _timers.clear();
    await _live.stop();
  }

  /// To call after a change made here. A burst of changes leaves together.
  void changed(Replica r) => _soon(r, const Duration(milliseconds: 250));

  void _soon(Replica r, [Duration wait = const Duration(milliseconds: 20)]) {
    if (!_on || !replicas.contains(r)) return;
    _timers[r]?.cancel();
    _timers[r] = Timer(wait, () => unawaited(_run(r)));
  }

  Future<void> _run(Replica r) async {
    var failed = false;
    try {
      final report = await r.sync(
        EurobaseStore(api, r.space.id, prefix: r.prefix),
      );
      if (report.sent > 0) _bellDue.add(r);
      failed = report.unreachable > 0;
      onSynced?.call(r, report);
      if (_bellDue.contains(r)) {
        await EurobaseLive.ring(api, r.space.id, r.device);
        _bellDue.remove(r);
      }
      // A file is still on its way.
      if (report.waiting.isNotEmpty) failed = true;
    } catch (_) {
      failed = true;
    }
    if (!failed) {
      _failures.remove(r);
      return;
    }
    final n = _failures[r] = (_failures[r] ?? 0) + 1;
    _soon(r, Duration(seconds: min(60, 1 << min(n, 6))));
  }
}
