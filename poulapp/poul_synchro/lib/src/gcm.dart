import 'dart:typed_data';

/// AES-256-GCM written out for speed, for photos and documents: same bytes
/// as the general library, some twenty times faster. 96-bit nonce, 128-bit
/// tag. Only 32-bit operations: it also runs in a browser.
class FastGcm {
  FastGcm(Uint8List key) : _k = _expand(key) {
    final h = Uint32List(4);
    _block(h, 0, 0, 0, 0);
    _table = _multiples(h);
  }

  final Uint32List _k;
  late final Uint32List _table;

  Uint8List seal(Uint8List nonce, List<int> aad, Uint8List clear) {
    final out = Uint8List(clear.length + 16);
    _counter(nonce, clear, clear.length, out);
    out.setAll(clear.length, _tag(nonce, aad, out, clear.length));
    return out;
  }

  /// Null when it was altered.
  Uint8List? open(Uint8List nonce, List<int> aad, Uint8List sealed) {
    final n = sealed.length - 16;
    if (n < 0) return null;
    final tag = _tag(nonce, aad, sealed, n);
    var wrong = 0;
    for (var i = 0; i < 16; i++) {
      wrong |= tag[i] ^ sealed[n + i];
    }
    if (wrong != 0) return null;
    final out = Uint8List(n);
    _counter(nonce, sealed, n, out);
    return out;
  }

  // ---- The cipher, as a stream

  void _counter(Uint8List nonce, Uint8List x, int n, Uint8List out) {
    if (nonce.length != 12) throw ArgumentError('nonce');
    final n0 = _word(nonce, 0), n1 = _word(nonce, 4), n2 = _word(nonce, 8);
    final s = Uint32List(4);
    var count = 2, i = 0;
    for (; i + 16 <= n; i += 16) {
      _block(s, n0, n1, n2, count++);
      for (var j = 0; j < 4; j++) {
        final w = s[j], at = i + 4 * j;
        out[at] = x[at] ^ (w >>> 24);
        out[at + 1] = x[at + 1] ^ (w >>> 16 & 255);
        out[at + 2] = x[at + 2] ^ (w >>> 8 & 255);
        out[at + 3] = x[at + 3] ^ (w & 255);
      }
    }
    if (i == n) return;
    _block(s, n0, n1, n2, count);
    for (var j = 0; i < n; i++, j++) {
      out[i] = x[i] ^ (s[j >> 2] >>> (24 - 8 * (j & 3)) & 255);
    }
  }

  void _block(Uint32List out, int a, int b, int c, int d) {
    final k = _k, t = _tables;
    a ^= k[0];
    b ^= k[1];
    c ^= k[2];
    d ^= k[3];
    var i = 4;
    for (; i < 56; i += 4) {
      final e =
          t[a >>> 24] ^
          t[256 + (b >>> 16 & 255)] ^
          t[512 + (c >>> 8 & 255)] ^
          t[768 + (d & 255)] ^
          k[i];
      final f =
          t[b >>> 24] ^
          t[256 + (c >>> 16 & 255)] ^
          t[512 + (d >>> 8 & 255)] ^
          t[768 + (a & 255)] ^
          k[i + 1];
      final g =
          t[c >>> 24] ^
          t[256 + (d >>> 16 & 255)] ^
          t[512 + (a >>> 8 & 255)] ^
          t[768 + (b & 255)] ^
          k[i + 2];
      d =
          t[d >>> 24] ^
          t[256 + (a >>> 16 & 255)] ^
          t[512 + (b >>> 8 & 255)] ^
          t[768 + (c & 255)] ^
          k[i + 3];
      a = e;
      b = f;
      c = g;
    }
    out[0] = _last(a, b, c, d) ^ k[56];
    out[1] = _last(b, c, d, a) ^ k[57];
    out[2] = _last(c, d, a, b) ^ k[58];
    out[3] = _last(d, a, b, c) ^ k[59];
  }

  static int _last(int a, int b, int c, int d) =>
      (_box[a >>> 24] << 24 |
          _box[b >>> 16 & 255] << 16 |
          _box[c >>> 8 & 255] << 8 |
          _box[d & 255]) &
      0xffffffff;

  static Uint32List _expand(Uint8List key) {
    if (key.length != 32) throw ArgumentError('key');
    final w = Uint32List(60);
    for (var i = 0; i < 8; i++) {
      w[i] = _word(key, 4 * i);
    }
    var round = 1;
    for (var i = 8; i < 60; i++) {
      var t = w[i - 1];
      if (i % 8 == 0) {
        t = (t << 8 | t >>> 24) & 0xffffffff;
        t = _last(t, t, t, t);
        t ^= round << 24;
        round <<= 1;
      } else if (i % 8 == 4) {
        t = _last(t, t, t, t);
      }
      w[i] = w[i - 8] ^ t;
    }
    return w;
  }

  static final Uint8List _box = () {
    final box = Uint8List(256);
    var p = 1, q = 1;
    do {
      // p goes through every value times 3, q is its inverse.
      p = (p ^ p << 1 ^ (p & 0x80 != 0 ? 0x11b : 0)) & 255;
      q ^= q << 1;
      q ^= q << 2;
      q ^= q << 4;
      q &= 255;
      if (q & 0x80 != 0) q ^= 0x09;
      int turn(int n) => (q << n | q >> (8 - n)) & 255;
      box[p] = q ^ turn(1) ^ turn(2) ^ turn(3) ^ turn(4) ^ 0x63;
    } while (p != 1);
    box[0] = 0x63;
    return box;
  }();

  /// Four tables of 256, one after the other.
  static final Uint32List _tables = () {
    final t = Uint32List(1024);
    for (var i = 0; i < 256; i++) {
      final s = _box[i], s2 = (s << 1 ^ (s & 0x80 != 0 ? 0x11b : 0)) & 255;
      final w = s2 << 24 | s << 16 | s << 8 | (s2 ^ s);
      t[i] = w;
      t[256 + i] = w >>> 8 | w << 24;
      t[512 + i] = w >>> 16 | w << 16;
      t[768 + i] = w >>> 24 | w << 8;
    }
    return t;
  }();

  // ---- The seal

  Uint8List _tag(Uint8List nonce, List<int> aad, Uint8List x, int n) {
    final y = Uint32List(4);
    final head = Uint8List.fromList(aad);
    _mix(y, head, head.length);
    _mix(y, x, n);
    // The lengths, in bits. A file is far below 2^53.
    y[0] ^= head.length ~/ 0x20000000;
    y[1] ^= head.length << 3 & 0xffffffff;
    y[2] ^= n ~/ 0x20000000;
    y[3] ^= n << 3 & 0xffffffff;
    _times(y);
    final s = Uint32List(4);
    _block(s, _word(nonce, 0), _word(nonce, 4), _word(nonce, 8), 1);
    final out = Uint8List(16);
    for (var i = 0; i < 16; i++) {
      out[i] = (s[i >> 2] ^ y[i >> 2]) >>> (24 - 8 * (i & 3)) & 255;
    }
    return out;
  }

  void _mix(Uint32List y, Uint8List x, int n) {
    var i = 0;
    for (; i + 16 <= n; i += 16) {
      y[0] ^= _word(x, i);
      y[1] ^= _word(x, i + 4);
      y[2] ^= _word(x, i + 8);
      y[3] ^= _word(x, i + 12);
      _times(y);
    }
    if (i == n) return;
    for (var j = 0; i < n; i++, j++) {
      y[j >> 2] ^= x[i] << (24 - 8 * (j & 3));
    }
    _times(y);
  }

  void _times(Uint32List y) {
    final t = _table;
    var a = 0, b = 0, c = 0, d = 0;
    for (var w = 0; w < 4; w++) {
      final v = y[w], base = w << 12;
      var at = base + (v >>> 24 << 2);
      a ^= t[at];
      b ^= t[at + 1];
      c ^= t[at + 2];
      d ^= t[at + 3];
      at = base + 1024 + ((v >>> 16 & 255) << 2);
      a ^= t[at];
      b ^= t[at + 1];
      c ^= t[at + 2];
      d ^= t[at + 3];
      at = base + 2048 + ((v >>> 8 & 255) << 2);
      a ^= t[at];
      b ^= t[at + 1];
      c ^= t[at + 2];
      d ^= t[at + 3];
      at = base + 3072 + ((v & 255) << 2);
      a ^= t[at];
      b ^= t[at + 1];
      c ^= t[at + 2];
      d ^= t[at + 3];
    }
    y[0] = a;
    y[1] = b;
    y[2] = c;
    y[3] = d;
  }

  /// For each of the 16 places and each value of a byte there, its product
  /// with [h].
  static Uint32List _multiples(Uint32List h) {
    final t = Uint32List(16 * 256 * 4);
    var a = h[0], b = h[1], c = h[2], d = h[3];
    for (var place = 0; place < 16; place++) {
      final base = place << 10;
      for (var bit = 0x80; bit > 0; bit >>= 1) {
        final at = base + (bit << 2);
        t[at] = a;
        t[at + 1] = b;
        t[at + 2] = c;
        t[at + 3] = d;
        final low = d & 1;
        d = d >>> 1 | (c & 1) << 31;
        c = c >>> 1 | (b & 1) << 31;
        b = b >>> 1 | (a & 1) << 31;
        a = a >>> 1 ^ (low == 1 ? 0xe1000000 : 0);
      }
      for (var v = 3; v < 256; v++) {
        final low = v & -v;
        if (low == v) continue;
        for (var i = 0; i < 4; i++) {
          t[base + (v << 2) + i] =
              t[base + (low << 2) + i] ^ t[base + ((v ^ low) << 2) + i];
        }
      }
    }
    return t;
  }

  static int _word(Uint8List b, int i) =>
      b[i] << 24 | b[i + 1] << 16 | b[i + 2] << 8 | b[i + 3];
}
