/// Inviting somebody who has no account, while the server takes no signups:
/// a code opens one account, once, within seven days. Only the person found
/// by eurobase/4-invitations.sql may hand them out.
library;

import 'dart:math';

import 'account.dart';
import 'src/codes.dart';

class SignupCode {
  const SignupCode(this.id, this.text, this.expires);
  final String id;

  /// The server only has its fingerprint: null until the personal space
  /// brings it from the device it was made on.
  final String? text;
  final DateTime expires;

  /// To show as it is: « 8 janvier ».
  String get until =>
      '${expires.day == 1 ? '1er' : expires.day} ${const [
        'janvier', 'février', 'mars', 'avril', 'mai', 'juin', 'juillet', //
        'août', 'septembre', 'octobre', 'novembre', 'décembre',
      ][expires.month - 1]}';

  /// To send to the person.
  String get message =>
      'Je t’invite dans la famille PoulApp ! '
      'Choisis une appli ici : https://github.com/LouisLePoulpe/PoulApp\n'
      'Ouvre-la, va dans « Mon compte », touche « Créer mon compte » et '
      'tape ce code : $text\n'
      'Il marche une seule fois, jusqu’au $until.';
}

class SignupCodes {
  SignupCodes(this._account);
  final PoulAccount _account;
  static const length = 12;
  static const _table = 'poul_codes', _kept = 'code';

  /// Whether what was typed looks like a code.
  static bool complete(String typed) => tidyCode(typed).length == length;

  /// Whether this person may invite: the server decides.
  Future<bool> allowed() async {
    try {
      final rows = await _account.api.rows('poul_gardiens', {
        'select': 'user_id',
      });
      return rows.isNotEmpty;
    } on EurobaseError catch (e) {
      // The server does not know about codes yet.
      if (e.missing) return false;
      rethrow;
    }
  }

  Future<void> create() async {
    final random = Random.secure();
    final text = [
      for (var i = 0; i < length; i++)
        codeLetters[random.nextInt(codeLetters.length)],
    ].join();
    final api = _account.api, print = fingerprint(text);
    await api.insert(_table, {'user_id': api.userId, 'empreinte': print});
    _account.edit((p) => p.put(_kept, print, {'text': text}));
  }

  /// Those that still open an account, the latest first. Used or too old,
  /// they are cleared away.
  Future<List<SignupCode>> waiting() async {
    final waiting = <SignupCode>[];
    for (final row in await _account.api.rows(_table, {
      'order': 'cree_le.desc',
      'limit': '1000',
    })) {
      final id = row['id'] as String, print = row['empreinte'] as String;
      final expires = DateTime.parse(row['expire_le'] as String).toLocal();
      if (row['utilise_le'] == null && expires.isAfter(DateTime.now())) {
        final text = _account.personal.get(_kept, print)?['text'] as String?;
        waiting.add(
          SignupCode(id, text == null ? null : grouped(text), expires),
        );
      } else {
        await _clear(id, print);
      }
    }
    return waiting;
  }

  /// The code no longer opens anything.
  Future<void> cancel(SignupCode code) => _clear(
    code.id,
    code.text == null ? null : fingerprint(tidyCode(code.text!)),
  );

  Future<void> cancelAll() async {
    try {
      for (final code in await waiting()) {
        await cancel(code);
      }
    } on EurobaseError catch (e) {
      if (!e.missing) rethrow;
    }
  }

  Future<void> _clear(String id, String? print) async {
    try {
      await _account.api.delete(_table, id);
    } on EurobaseError catch (e) {
      // Cleared meanwhile from another device.
      if (!e.missing) rethrow;
    }
    if (print != null && _account.personal.get(_kept, print) != null) {
      _account.edit((p) => p.remove(_kept, print));
    }
  }
}
