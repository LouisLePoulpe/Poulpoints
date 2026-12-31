import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import 'package:pointycastle/export.dart';

import 'gcm.dart';
import 'pbkdf2.dart';

final _random = Random.secure();

Uint8List randomBytes(int n) =>
    Uint8List.fromList(List.generate(n, (_) => _random.nextInt(256)));

String randomId([int bytes = 8]) =>
    randomBytes(bytes).map((b) => b.toRadixString(16).padLeft(2, '0')).join();

/// The content was altered, moved, cut short, or sealed with another key.
class Unreadable implements Exception {
  const Unreadable(this.what);
  final String what;
  @override
  String toString() => 'Unreadable($what)';
}

Uint8List _gcm(
  bool seal,
  Uint8List key,
  Uint8List nonce,
  String aad,
  Uint8List x,
) {
  if (x.length > 4096) {
    final fast = FastGcm(key), head = utf8.encode(aad);
    return seal
        ? fast.seal(nonce, head, x)
        : fast.open(nonce, head, x) ?? (throw Unreadable(aad));
  }
  final c = GCMBlockCipher(AESEngine())
    ..init(
      seal,
      AEADParameters(KeyParameter(key), 128, nonce, utf8.encode(aad)),
    );
  return c.process(x);
}

const _magic = [0x50, 0x4f, 0x55, 0x4c, 0x01]; // POUL, format 1

/// AES-256-GCM. [aad] ties the content to its place: it cannot be renamed.
Uint8List seal(Uint8List key, String aad, Uint8List clear) {
  final nonce = randomBytes(12), box = _gcm(true, key, nonce, aad, clear);
  return Uint8List(17 + box.length)
    ..setAll(0, _magic)
    ..setAll(5, nonce)
    ..setAll(17, box);
}

Uint8List open(Uint8List key, String aad, Uint8List sealed) {
  if (sealed.length < 33) throw Unreadable(aad);
  for (var i = 0; i < 5; i++) {
    if (sealed[i] != _magic[i]) throw Unreadable(aad);
  }
  try {
    return _gcm(false, key, sealed.sublist(5, 17), aad, sealed.sublist(17));
  } catch (_) {
    throw Unreadable(aad);
  }
}

Uint8List _pbkdf2(String pass, Uint8List salt, int iterations) =>
    pbkdf2(utf8.encode(pass), salt, iterations);

/// Exposed to check it against published vectors.
Uint8List pbkdf2ForTest(String pass, List<int> salt, int iterations) =>
    _pbkdf2(pass, Uint8List.fromList(salt), iterations);

/// A space is what a group of devices shares: "personal" for one's own
/// devices, "family" for the shopping list, meals and recipes.
class SpaceKey {
  SpaceKey(this.id, this.key, this.name);

  factory SpaceKey.create(String name) =>
      SpaceKey(randomId(16), randomBytes(32), name);

  final String id;
  final Uint8List key;
  final String name;

  /// To show as a QR code, or to keep on paper as the rescue key. It is the
  /// secret itself: whoever has it can read the space.
  String get invitation {
    final body = utf8.encode('$id${base64Url.encode(key)}$name');
    return 'POUL1.${base64Url.encode([..._sum(body), ...body])}';
  }

  static SpaceKey fromInvitation(String text) {
    try {
      final all = base64Url.decode(text.trim().split('POUL1.')[1]);
      final body = all.sublist(4);
      final sum = _sum(body);
      for (var i = 0; i < 4; i++) {
        if (sum[i] != all[i]) throw const FormatException();
      }
      final s = utf8.decode(body);
      return SpaceKey(
        s.substring(0, 32),
        base64Url.decode(s.substring(32, 76)),
        s.substring(76),
      );
    } catch (_) {
      throw const Unreadable('invitation');
    }
  }

  static List<int> _sum(List<int> b) =>
      SHA256Digest().process(Uint8List.fromList(b)).sublist(0, 4);

  /// The key itself, locked by a passphrase, to store next to the data.
  Uint8List lock(String passphrase, {int iterations = 600000}) {
    final salt = randomBytes(16);
    final box = seal(
      _pbkdf2(passphrase, salt, iterations),
      'poul-key|$iterations',
      utf8.encode(invitation),
    );
    return utf8.encode(
      jsonEncode({
        'v': 1,
        'kdf': 'pbkdf2-sha256',
        'iterations': iterations,
        'salt': base64.encode(salt),
        'box': base64.encode(box),
      }),
    );
  }

  static SpaceKey unlock(Uint8List locked, String passphrase) {
    final j = jsonDecode(utf8.decode(locked)) as Map<String, dynamic>;
    final n = j['iterations'] as int;
    if (j['v'] != 1 || n < 1 || n > 5000000) throw const Unreadable('key');
    final k = _pbkdf2(passphrase, base64.decode(j['salt'] as String), n);
    return fromInvitation(
      utf8.decode(open(k, 'poul-key|$n', base64.decode(j['box'] as String))),
    );
  }
}
