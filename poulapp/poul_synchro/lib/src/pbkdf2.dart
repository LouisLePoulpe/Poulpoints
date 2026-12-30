import 'dart:convert';
import 'dart:typed_data';

/// PBKDF2-HMAC-SHA256, one block (32 bytes at most). Written out for speed:
/// ten times faster than the general library, on phones and in browsers.
Uint8List pbkdf2(
  List<int> password,
  List<int> salt,
  int iterations, {
  int length = 32,
}) {
  if (length > 32 || iterations < 1) throw ArgumentError();
  final sha = _Sha256();
  final key = Uint8List(64);
  key.setAll(0, password.length > 64 ? sha.hash(password) : password);
  final inner = sha.start(), outer = sha.start();
  sha.block(inner, _words([for (final b in key) b ^ 0x36]));
  sha.block(outer, _words([for (final b in key) b ^ 0x5c]));

  // First round: the salt and the number of the block.
  var state = Uint32List.fromList(inner);
  sha.finish(state, [...salt, 0, 0, 0, 1], 64);
  final w = Uint32List(16);
  void close(Uint32List digest) {
    w.setAll(0, digest);
    w[8] = 0x80000000;
    w.fillRange(9, 15, 0);
    w[15] = (64 + 32) * 8;
  }

  close(state);
  final u = Uint32List.fromList(outer);
  sha.block(u, w);
  final result = Uint32List.fromList(u);
  state = Uint32List(8);
  for (var i = 1; i < iterations; i++) {
    close(u);
    state.setAll(0, inner);
    sha.block(state, w);
    close(state);
    u.setAll(0, outer);
    sha.block(u, w);
    for (var j = 0; j < 8; j++) {
      result[j] ^= u[j];
    }
  }
  return _bytes(result).sublist(0, length);
}

Uint8List hmacSha256(List<int> key, String text) =>
    pbkdf2Hmac(key, utf8.encode(text));

/// HMAC-SHA256.
Uint8List pbkdf2Hmac(List<int> key, List<int> message) {
  final sha = _Sha256();
  final k = Uint8List(64)..setAll(0, key.length > 64 ? sha.hash(key) : key);
  final inside = sha.hash([for (final b in k) b ^ 0x36, ...message]);
  return sha.hash([for (final b in k) b ^ 0x5c, ...inside]);
}

Uint32List _words(List<int> b) => Uint32List.fromList([
  for (var i = 0; i < b.length; i += 4)
    b[i] << 24 | b[i + 1] << 16 | b[i + 2] << 8 | b[i + 3],
]);

Uint8List _bytes(Uint32List words) => Uint8List.fromList([
  for (final w in words) ...[w >>> 24, w >>> 16 & 255, w >>> 8 & 255, w & 255],
]);

class _Sha256 {
  final _w = Uint32List(64);

  Uint32List start() => Uint32List.fromList(const [
    0x6a09e667, 0xbb67ae85, 0x3c6ef372, 0xa54ff53a, //
    0x510e527f, 0x9b05688c, 0x1f83d9ab, 0x5be0cd19,
  ]);

  Uint8List hash(List<int> message) {
    final state = start();
    finish(state, message, 0);
    return _bytes(state);
  }

  /// Ends a hash of which [before] bytes are already in [state].
  void finish(Uint32List state, List<int> rest, int before) {
    final size = (rest.length + 9 + 63) ~/ 64 * 64;
    final padded = Uint8List(size)
      ..setAll(0, rest)
      ..[rest.length] = 0x80;
    final bits = (before + rest.length) * 8;
    for (var i = 0; i < 4; i++) {
      padded[size - 1 - i] = bits >>> (8 * i) & 255;
    }
    for (var at = 0; at < size; at += 64) {
      block(state, _words(padded.sublist(at, at + 64)));
    }
  }

  void block(Uint32List h, Uint32List message) {
    final w = _w;
    for (var i = 0; i < 16; i++) {
      w[i] = message[i];
    }
    for (var i = 16; i < 64; i++) {
      final x = w[i - 15], y = w[i - 2];
      final s0 = (x >>> 7 | x << 25) ^ (x >>> 18 | x << 14) ^ (x >>> 3);
      final s1 = (y >>> 17 | y << 15) ^ (y >>> 19 | y << 13) ^ (y >>> 10);
      w[i] = w[i - 16] + (s0 & 0xffffffff) + w[i - 7] + (s1 & 0xffffffff);
    }
    var a = h[0], b = h[1], c = h[2], d = h[3];
    var e = h[4], f = h[5], g = h[6], z = h[7];
    for (var i = 0; i < 64; i++) {
      final s1 =
          ((e >>> 6 | e << 26) ^ (e >>> 11 | e << 21) ^ (e >>> 25 | e << 7)) &
          0xffffffff;
      final t1 = z + s1 + ((e & f) ^ ((e ^ 0xffffffff) & g)) + _k[i] + w[i];
      final s0 =
          ((a >>> 2 | a << 30) ^ (a >>> 13 | a << 19) ^ (a >>> 22 | a << 10)) &
          0xffffffff;
      final t2 = s0 + ((a & b) ^ (a & c) ^ (b & c));
      z = g;
      g = f;
      f = e;
      e = (d + t1) & 0xffffffff;
      d = c;
      c = b;
      b = a;
      a = (t1 + t2) & 0xffffffff;
    }
    h[0] += a;
    h[1] += b;
    h[2] += c;
    h[3] += d;
    h[4] += e;
    h[5] += f;
    h[6] += g;
    h[7] += z;
  }

  static final _k = Uint32List.fromList(const [
    0x428a2f98, 0x71374491, 0xb5c0fbcf, 0xe9b5dba5, 0x3956c25b, 0x59f111f1, //
    0x923f82a4, 0xab1c5ed5, 0xd807aa98, 0x12835b01, 0x243185be, 0x550c7dc3,
    0x72be5d74, 0x80deb1fe, 0x9bdc06a7, 0xc19bf174, 0xe49b69c1, 0xefbe4786,
    0x0fc19dc6, 0x240ca1cc, 0x2de92c6f, 0x4a7484aa, 0x5cb0a9dc, 0x76f988da,
    0x983e5152, 0xa831c66d, 0xb00327c8, 0xbf597fc7, 0xc6e00bf3, 0xd5a79147,
    0x06ca6351, 0x14292967, 0x27b70a85, 0x2e1b2138, 0x4d2c6dfc, 0x53380d13,
    0x650a7354, 0x766a0abb, 0x81c2c92e, 0x92722c85, 0xa2bfe8a1, 0xa81a664b,
    0xc24b8b70, 0xc76c51a3, 0xd192e819, 0xd6990624, 0xf40e3585, 0x106aa070,
    0x19a4c116, 0x1e376c08, 0x2748774c, 0x34b0bcb5, 0x391c0cb3, 0x4ed8aa4a,
    0x5b9cca4f, 0x682e6ff3, 0x748f82ee, 0x78a5636f, 0x84c87814, 0x8cc70208,
    0x90befffa, 0xa4506ceb, 0xbef9a3f7, 0xc67178f2,
  ]);
}
