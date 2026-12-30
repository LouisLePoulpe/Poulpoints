import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// `poulapp/` is a copy of `~/dev/PoulApp`: changed there, never here. Only
/// checked where the original is.
void main() {
  final original = File(
    '${Platform.environment['HOME']}/dev/PoulApp/outils/copier.sh',
  );
  test('the common code is the same as the original', () {
    final result = Process.runSync(original.path, [
      '--verifier',
      Directory.current.path,
    ]);
    expect(result.exitCode, 0, reason: '${result.stdout}${result.stderr}');
  }, skip: original.existsSync() ? null : 'original not on this computer');
}
