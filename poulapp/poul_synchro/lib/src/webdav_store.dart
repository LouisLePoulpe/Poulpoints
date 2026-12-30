import 'dart:convert';
import 'dart:typed_data';

import 'package:http/http.dart' as http;
import 'package:xml/xml.dart';

import 'blob_store.dart';

/// A folder on a WebDAV server: Koofr, Nextcloud, a home server…
class WebDavStore implements BlobStore {
  WebDavStore(Uri folder, String user, String password, {http.Client? client})
    : _folder = folder.path.endsWith('/')
          ? folder
          : folder.replace(path: '${folder.path}/'),
      _auth = 'Basic ${base64.encode(utf8.encode('$user:$password'))}',
      _client = client ?? http.Client() {
    const local = {'localhost', '127.0.0.1', '::1'};
    if (folder.scheme != 'https' && !local.contains(folder.host)) {
      throw ArgumentError('WebDAV needs https');
    }
  }

  final Uri _folder;
  final String _auth;
  final http.Client _client;

  Future<http.Response> _call(
    String method,
    Uri url, {
    Map<String, String> headers = const {},
    Uint8List? body,
  }) async {
    final r = http.Request(method, url)
      ..headers.addAll({'authorization': _auth, ...headers})
      ..followRedirects = false;
    if (body != null) r.bodyBytes = body;
    return http.Response.fromStream(
      await _client.send(r).timeout(const Duration(seconds: 30)),
    );
  }

  Never _fail(String what, http.Response r) =>
      throw http.ClientException('$what: HTTP ${r.statusCode}');

  @override
  Future<List<String>> list() async {
    final r = await _call('PROPFIND', _folder, headers: {'depth': '1'});
    if (r.statusCode == 404) return [];
    if (r.statusCode != 207) _fail('list', r);
    return [
      for (final h in XmlDocument.parse(
        utf8.decode(r.bodyBytes),
      ).descendantElements.where((e) => e.localName == 'href'))
        if (!h.innerText.trim().endsWith('/'))
          Uri.parse(h.innerText.trim()).pathSegments.last,
    ];
  }

  @override
  Future<Uint8List?> read(String name) async {
    final r = await _call('GET', _folder.resolve(name));
    if (r.statusCode == 404) return null;
    if (r.statusCode != 200) _fail('read', r);
    return r.bodyBytes;
  }

  @override
  Future<void> create(String name, Uint8List bytes) async {
    Future<http.Response> put() => _call(
      'PUT',
      _folder.resolve(name),
      headers: {
        'if-none-match': '*',
        'content-type': 'application/octet-stream',
      },
      body: bytes,
    );
    var r = await put();
    if (r.statusCode == 404 || r.statusCode == 409) {
      await _makeFolders();
      r = await put();
    }
    if (r.statusCode == 412) throw BlobExists(name);
    if (r.statusCode ~/ 100 != 2) _fail('create', r);
  }

  Future<void> _makeFolders() async {
    final parts = _folder.pathSegments.where((s) => s.isNotEmpty).toList();
    for (var i = 1; i <= parts.length; i++) {
      // Existing folders answer 405: only the last PUT tells the truth.
      await _call(
        'MKCOL',
        _folder.replace(pathSegments: [...parts.take(i), '']),
      );
    }
  }

  @override
  Future<void> delete(String name) async {
    final r = await _call('DELETE', _folder.resolve(name));
    if (r.statusCode ~/ 100 != 2 && r.statusCode != 404) _fail('delete', r);
  }
}
