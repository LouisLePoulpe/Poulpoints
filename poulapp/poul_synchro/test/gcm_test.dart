import 'dart:math';
import 'dart:typed_data';

import 'package:pointycastle/export.dart';
import 'package:poul_synchro/src/gcm.dart';
import 'package:test/test.dart';

Uint8List hex(String s) => Uint8List.fromList([
  for (var i = 0; i < s.length; i += 2)
    int.parse(s.substring(i, i + 2), radix: 16),
]);

/// The general library, to compare with.
Uint8List other(Uint8List key, Uint8List nonce, Uint8List aad, Uint8List x) =>
    (GCMBlockCipher(AESEngine())
          ..init(true, AEADParameters(KeyParameter(key), 128, nonce, aad)))
        .process(x);

void main() {
  // McGrew and Viega, test cases 13 to 16.
  const key =
      'feffe9928665731c6d6a8f9467308308feffe9928665731c6d6a8f9467308308';
  const nonce = 'cafebabefacedbaddecaf888';
  const clear =
      'd9313225f88406e5a55909c5aff5269a86a7a9531534f7da2e4c303d8a318a72'
      '1c3c0c95956809532fcf0e2449a6b525b16aedf5aa0de657ba637b391aafd255';
  const sealed =
      '522dc1f099567d07f47f37a32a84427d643a8cdcbfe5c0c97598a2bd2555d1aa'
      '8cb08e48590dbb3da7b08b1056828838c5f61e6393ba7a0abcc9f662898015ad';
  test('les vecteurs publiés', () {
    final zero = FastGcm(Uint8List(32));
    expect(
      zero.seal(Uint8List(12), const [], Uint8List(0)),
      hex('530f8afbc74536b9a963b4f1c4cb738b'),
    );
    expect(
      zero.seal(Uint8List(12), const [], Uint8List(16)),
      hex('cea7403d4d606b6e074ec5d3baf39d18d0d1c8a799996bf0265b98b5d48ab919'),
    );
    final c = FastGcm(hex(key));
    expect(
      c.seal(hex(nonce), const [], hex(clear)),
      hex('${sealed}b094dac5d93471bdec1a502270e3cc6c'),
    );
    expect(
      c.seal(
        hex(nonce),
        hex('feedfacedeadbeeffeedfacedeadbeefabaddad2'),
        hex(clear.substring(0, 120)),
      ),
      hex('${sealed.substring(0, 120)}76fc6ece0f4e1768cddf8853bb2d551b'),
    );
  });

  test('les mêmes octets que la bibliothèque, et rien d’abîmé ne passe', () {
    final r = Random(5);
    Uint8List some(int n) =>
        Uint8List.fromList([for (var i = 0; i < n; i++) r.nextInt(256)]);
    for (var i = 0; i < 400; i++) {
      final k = some(32), n = some(12), a = some(r.nextInt(40));
      final x = some(i < 70 ? i : r.nextInt(3000));
      final fast = FastGcm(k), s = fast.seal(n, a, x);
      expect(s, other(k, n, a, x));
      expect(fast.open(n, a, s), x);
      final bad = Uint8List.fromList(s);
      bad[r.nextInt(bad.length)] ^= 1 << r.nextInt(8);
      expect(fast.open(n, a, bad), isNull);
      expect(fast.open(n, [...a, 0], s), isNull);
    }
    final big = some(300000), k = some(32), n = some(12);
    expect(FastGcm(k).seal(n, const [], big), other(k, n, Uint8List(0), big));
  });
}
