/// The PoulApp account: one person, all their apps, all their devices.
///
/// One password. The device turns it into a key, and that key into two
/// others: one to sign in, one to open the data. The server never sees the
/// password, nor anything that could open the data.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'eurobase.dart';
import 'poul_synchro.dart';
import 'signup_codes.dart';
import 'src/codes.dart';
import 'src/crypto.dart' as crypto;
import 'src/pbkdf2.dart';

export 'eurobase.dart';
export 'poul_synchro.dart';
export 'signup_codes.dart';

/// What the password becomes. Written down, it is the rescue key: it opens
/// the account without the password.
class AccountKey {
  AccountKey._(this._bytes);

  /// Takes a good half second: to run away from the screen's thread.
  factory AccountKey.fromPassword(
    String email,
    String password, {
    int iterations = iterations,
  }) => AccountKey._(
    pbkdf2(
      utf8.encode(password),
      utf8.encode(saltFor(email)),
      iterations,
      length: size,
    ),
  );

  /// Computed elsewhere, from [saltFor], [iterations] and [size].
  factory AccountKey.fromBytes(Uint8List bytes) {
    if (bytes.length != size) throw const FormatException('account key');
    return AccountKey._(bytes);
  }

  static const iterations = 600000, size = 20;
  static String saltFor(String email) => 'poulapp|1|${tidyEmail(email)}';

  factory AccountKey.fromRescue(String text) {
    final clean = tidyCode(text);
    if (clean.length != 36) throw const FormatException('rescue key');
    var bits = BigInt.zero;
    for (final c in clean.split('')) {
      final v = codeLetters.indexOf(c);
      if (v < 0) throw const FormatException('rescue key');
      bits = (bits << 5) | BigInt.from(v);
    }
    final bytes = Uint8List(size);
    var rest = bits >> 20;
    for (var i = size - 1; i >= 0; i--) {
      bytes[i] = (rest & BigInt.from(255)).toInt();
      rest >>= 8;
    }
    final key = AccountKey._(bytes);
    if ((bits & BigInt.from(0xFFFFF)).toInt() != key._check)
      throw const FormatException('rescue key');
    return key;
  }

  final Uint8List _bytes;

  int get _check {
    final sum = hmacSha256(_bytes, 'check');
    return (sum[0] << 16 | sum[1] << 8 | sum[2]) >> 4;
  }

  /// Nine groups of four letters.
  String get rescue {
    var bits = BigInt.zero;
    for (final b in _bytes) {
      bits = (bits << 8) | BigInt.from(b);
    }
    bits = (bits << 20) | BigInt.from(_check);
    return grouped(
      [
        for (var i = 35; i >= 0; i--)
          codeLetters[((bits >> (5 * i)) & BigInt.from(31)).toInt()],
      ].join(),
    );
  }

  /// What the server takes for the password.
  String get serverPassword => base64Url.encode(hmacSha256(_bytes, 'sign in'));

  /// Opens the keyring. Never leaves the device.
  Uint8List get box => hmacSha256(_bytes, 'keyring');
}

String tidyEmail(String email) => email.trim().toLowerCase();

enum AccountProblem {
  wrongPassword,
  emailTaken,
  confirmEmail,
  signupsClosed,
  badCode,
  tooMany,
  offline,
  notReady,
  other,
}

class AccountException implements Exception {
  const AccountException(this.problem, [this.cause]);
  final AccountProblem problem;
  final Object? cause;

  /// To show as it is.
  String get message => switch (problem) {
    AccountProblem.wrongPassword => 'Adresse ou mot de passe incorrect.',
    AccountProblem.emailTaken =>
      'Un compte existe déjà avec cette adresse. Connecte-toi.',
    AccountProblem.confirmEmail =>
      'Ouvre l’e-mail que tu viens de recevoir pour confirmer ton adresse, puis connecte-toi.',
    AccountProblem.signupsClosed =>
      'Les inscriptions sont fermées pour le moment.',
    AccountProblem.badCode =>
      'Ce code ne marche pas : il a déjà servi, il est trop vieux ou mal recopié. Demande-en un autre à Louis.',
    AccountProblem.tooMany => 'Trop d’essais. Attends quelques minutes.',
    AccountProblem.offline =>
      'Pas de connexion au serveur. Réessaie plus tard.',
    AccountProblem.notReady =>
      'Tes données ne sont pas encore toutes arrivées. Réessaie dans un instant.',
    AccountProblem.other =>
      'Le serveur a répondu quelque chose d’inattendu. Réessaie plus tard.',
  };

  @override
  String toString() => 'AccountException(${problem.name}, $cause)';
}

/// Where a device keeps its account: out of the backups, it holds the key.
abstract interface class AccountStore {
  String? read(String name);

  /// Whole or not at all; null deletes.
  void write(String name, String? value);
}

class MemoryAccountStore implements AccountStore {
  final values = <String, String>{};
  @override
  String? read(String name) => values[name];
  @override
  void write(String name, String? value) =>
      value == null ? values.remove(name) : values[name] = value;
}

class PoulAccount {
  PoulAccount(
    this.api,
    this._store, {
    this.derive = _deriveHere,
    int Function()? now,
  }) : _now = now {
    api
      ..onSession = ((_) => _keep())
      ..signInAgain = () => api.signIn(email!, _key!.serverPassword);
  }

  final Eurobase api;
  final AccountStore _store;

  /// Where the account is kept; the apps may keep small things of their own
  /// next to it, under other names.
  AccountStore get store => _store;
  final int Function()? _now;

  /// Password to key, wherever the app wants the work done.
  final Future<AccountKey> Function(String email, String password) derive;
  static Future<AccountKey> _deriveHere(String email, String password) async =>
      AccountKey.fromPassword(email, password);

  AccountKey? _key;
  String? _email;
  Replica? _personal;
  LiveSync? _live;
  final _changes = StreamController<void>.broadcast();
  final _synced = StreamController<(Replica, SyncReport)>.broadcast();

  bool get signedIn => _personal != null;
  String? get email => _email;

  /// One's own space, the same in every app and on every device.
  Replica get personal => _personal ?? (throw StateError('Signed out'));

  /// Signed in or out, or something changed in the personal space.
  Stream<void> get changes => _changes.stream;

  /// Any followed space, after each exchange with the server.
  Stream<(Replica, SyncReport)> get synced => _synced.stream;

  String get name => _personal?.get('profile', 'me')?['name'] as String? ?? '';

  /// See `PoulpeLook`; kept as text here.
  String get look => _personal?.get('profile', 'me')?['look'] as String? ?? '';

  /// To write down: opens the account when the password is forgotten.
  String get rescueKey => _key!.rescue;

  // ---- On this device

  /// Before the first screen. Needs no network.
  void open() {
    final saved = _store.read('account');
    if (saved == null) return;
    try {
      final j = jsonDecode(saved) as Map<String, dynamic>;
      final space = SpaceKey.fromInvitation(j['space'] as String);
      _key = AccountKey.fromRescue(j['key'] as String);
      _email = j['email'] as String;
      if (j['session'] case final Map<String, dynamic> s)
        api.session = Session.fromJson(s);
      final state = _store.read('personal');
      Replica replica;
      try {
        replica = state == null
            ? Replica(space, now: _now)
            : Replica.fromJson(
                space,
                jsonDecode(state) as Map<String, dynamic>,
                now: _now,
              );
      } catch (_) {
        // Lost here, still on the server.
        replica = Replica(space, now: _now);
      }
      _adopt(replica);
    } catch (_) {
      // Unreadable: signed out, the apps' own data are untouched.
      _forget();
    }
  }

  void _adopt(Replica replica) {
    replica.save = (_) async => _store.write('personal', replica.encode());
    _personal = replica;
  }

  void _keep() {
    if (_personal == null) return;
    _store.write(
      'account',
      jsonEncode({
        'v': 1,
        'email': _email,
        'key': _key!.rescue,
        'space': _personal!.space.invitation,
        'session': api.session?.toJson(),
      }),
    );
  }

  void _forget() {
    for (final app in _own.keys) {
      _store.write('appli-$app', null);
    }
    _own.clear();
    _reached.clear();
    _followed.clear();
    _key = null;
    _email = null;
    _personal = null;
    api.session = null;
    _store
      ..write('account', null)
      ..write('personal', null);
  }

  /// Whether [secret] is the password of this account, or its rescue key.
  /// Works without the network.
  Future<bool> isMine(String secret) async {
    final mine = _key, email = _email;
    if (mine == null || email == null) return false;
    try {
      if (AccountKey.fromRescue(secret).rescue == mine.rescue) return true;
    } on FormatException {
      // Not a rescue key.
    }
    return (await derive(email, secret)).rescue == mine.rescue;
  }

  // ---- Signing in

  /// With an invitation [code], or without one if the server takes signups
  /// from anybody.
  Future<void> create({
    required String email,
    required String password,
    required String name,
    String look = '',
    String? code,
  }) => _entering(() async {
    final key = await derive(email, password);
    if (code == null) {
      await api.signUp(tidyEmail(email), key.serverPassword);
    } else {
      await _signUpWith(tidyCode(code), tidyEmail(email), key.serverPassword);
    }
    await _enter(email, key);
    if (personal.get('profile', 'me') == null) {
      personal.put('profile', 'me', {'name': name.trim(), 'look': look});
    }
    await sendNow();
  });

  Future<void> _signUpWith(String code, String email, String password) async {
    AccountException? refused;
    try {
      await api.signUpWith(code, email, password);
    } on EurobaseError catch (e) {
      if (e.missing) throw AccountException(AccountProblem.signupsClosed, e);
      if (!e.refused) rethrow;
      // Unless a first try used it, whose answer got lost.
      refused = AccountException(AccountProblem.badCode, e);
    }
    try {
      await api.signIn(email, password);
    } on EurobaseError {
      if (refused == null) rethrow;
      throw refused;
    }
  }

  Future<void> signIn(String email, String password) =>
      _entering(() async => _signIn(email, await derive(email, password)));

  Future<void> signInWithRescue(String email, String rescue) =>
      _entering(() async {
        final AccountKey key;
        try {
          key = AccountKey.fromRescue(rescue);
        } on FormatException catch (e) {
          throw AccountException(AccountProblem.wrongPassword, e);
        }
        await _signIn(email, key);
      });

  Future<void> _signIn(String email, AccountKey key) async {
    await api.signIn(tidyEmail(email), key.serverPassword);
    await _enter(email, key);
  }

  Future<void> _entering(Future<void> Function() work) async {
    if (signedIn) throw StateError('Already signed in');
    try {
      await work();
      _changes.add(null);
      start();
    } catch (e) {
      _forget();
      throw switch (e) {
        AccountException() => e,
        EurobaseError(status: 401) => AccountException(
          AccountProblem.wrongPassword,
          e,
        ),
        EurobaseError(status: 409) => AccountException(
          AccountProblem.emailTaken,
          e,
        ),
        EurobaseError(status: 403, message: 'email_not_confirmed') =>
          AccountException(AccountProblem.confirmEmail, e),
        EurobaseError(status: 403) => AccountException(
          AccountProblem.signupsClosed,
          e,
        ),
        EurobaseError(status: 429) => AccountException(
          AccountProblem.tooMany,
          e,
        ),
        EurobaseError(:final status) when status >= 500 => AccountException(
          AccountProblem.offline,
          e,
        ),
        EurobaseError() ||
        Unreadable() => AccountException(AccountProblem.other, e),
        _ => AccountException(AccountProblem.offline, e),
      };
    }
  }

  /// The keyring: a space of its own, found from the user's number, that
  /// holds the key of the personal space, sealed with the account's.
  Future<void> _enter(String email, AccountKey key) async {
    final ring = SpaceKey(
      fingerprint('poul-trousseau|${api.userId}').substring(0, 32),
      key.box,
      '',
    );
    final store = EurobaseStore(api, ring.id);
    const file = '0000000000000000-00000001.poul';
    final spaces = EurobaseSpaces(api);
    final aad = 'keyring|${api.userId}';
    var box = await store.read(file);
    if (box == null) {
      // New account, or one whose creation stopped half-way.
      await spaces.create(ring);
      try {
        await store.create(
          file,
          seal(key.box, aad, utf8.encode(SpaceKey.create('Perso').invitation)),
        );
      } on BlobExists {
        // Another device was faster: its key is the good one.
      }
      box = await store.read(file);
    }
    final space = SpaceKey.fromInvitation(
      utf8.decode(crypto.open(key.box, aad, box!)),
    );
    if (!await spaces.isMember(space.id)) await spaces.create(space);
    final replica = Replica(space, now: _now);
    final report = await replica.sync(EurobaseStore(api, space.id));
    if (!report.complete) throw const AccountException(AccountProblem.notReady);
    _key = key;
    _email = tidyEmail(email);
    _adopt(replica);
    replica.takeChanges();
    _store.write('personal', replica.encode());
    _keep();
  }

  /// What the app does before the account goes: `erasing` when everything
  /// online goes with it. A failure then stops the erasure.
  final beforeLeaving = <Future<void> Function({required bool erasing})>[];

  /// The data of the apps stay on the device; only the account leaves it.
  Future<void> signOut() async {
    for (final prepare in [...beforeLeaving]) {
      try {
        await prepare(erasing: false);
      } catch (_) {}
    }
    await stop();
    try {
      if (personal.hasUnsent) await sendNow();
    } catch (_) {}
    try {
      await api.signOut();
    } catch (_) {}
    _forget();
    _changes.add(null);
  }

  /// Erases from the server everything that is this person's own. The apps
  /// leave the shared spaces first, see [beforeLeaving]. The address stays known to the server:
  /// Eurobase only lets its administrator remove it.
  Future<void> erase() async {
    try {
      for (final prepare in [...beforeLeaving]) {
        await prepare(erasing: true);
      }
      await SignupCodes(this).cancelAll();
      await stop();
      if (personal.get('space', 'fichiers') != null) {
        final files = EurobaseFiles(api);
        for (final name in (await files.list()).keys) {
          await files.delete(name);
        }
      }
      for (final space in [
        for (final id in personal.all('space').keys)
          if (id.startsWith('appli-')) ownSpace(id.substring(6)).id,
        personal.space.id,
        fingerprint('poul-trousseau|${api.userId}').substring(0, 32),
      ]) {
        final store = EurobaseStore(api, space);
        for (final file in await store.list()) {
          await store.delete(file);
        }
        await EurobaseSpaces(api).remove(space, api.userId);
        try {
          await api.delete('poul_espaces', space);
        } on EurobaseError catch (e) {
          if (!e.missing) rethrow;
        }
      }
    } on Object catch (e) {
      start();
      throw AccountException(
        e is EurobaseError && e.status < 500
            ? AccountProblem.other
            : AccountProblem.offline,
        e,
      );
    }
    try {
      await api.signOut();
    } catch (_) {}
    _forget();
    _changes.add(null);
  }

  // ---- Up to date

  /// Follows the personal space, live, as long as the app is open.
  void start() {
    if (!signedIn || _live != null) return;
    _live = LiveSync(
      api,
      [personal, ..._followed],
      onSynced: (replica, report) {
        if (replica == _personal) {
          _store.write('personal', replica.encode());
          if (replica.takeChanges().isNotEmpty) _changes.add(null);
        }
        _synced.add((replica, report));
      },
    )..start();
  }

  /// Told at once of what changes elsewhere.
  bool get connected => _live?.connected ?? false;

  Future<void> stop() async {
    await _live?.stop();
    _live = null;
  }

  final _followed = <Replica>[];

  /// A shared space, on the same connection as the personal one.
  void follow(Replica replica) {
    if (!_followed.contains(replica)) _followed.add(replica);
    _live?.follow(replica);
  }

  void unfollow(Replica replica) {
    _followed.remove(replica);
    _live?.unfollow(replica);
  }

  /// To call after a change in a followed space.
  void sendSoon(Replica replica) => _live?.changed(replica);

  // ---- The data of one app, for this person alone

  final _own = <String, Replica>{};
  final _reached = <String>{};

  /// Made from the personal space, so that every device finds the same one
  /// without having to agree first, and nobody else can.
  SpaceKey ownSpace(String app) => SpaceKey(
    fingerprint('poul-appli|$app|${personal.space.id}').substring(0, 32),
    hmacSha256(personal.space.key, 'appli|$app'),
    app,
  );

  /// Where an [app] keeps its own data online. Works without network; apart
  /// from the personal space, which every app of the family downloads.
  Replica own(String app) => _own[app] ??= () {
    final space = ownSpace(app);
    Replica replica;
    try {
      replica = Replica.fromJson(
        space,
        jsonDecode(_store.read('appli-$app')!) as Map<String, dynamic>,
        now: _now,
      );
    } catch (_) {
      // First time, or lost here: the server has it.
      replica = Replica(space, now: _now);
    }
    return replica
      ..save = (_) async => _store.write('appli-$app', replica.encode());
  }();

  /// Changes them: kept here at once, sent at the next exchange, soon when
  /// one already took place.
  void editOwn(String app, void Function(Replica own) change) {
    final replica = own(app);
    change(replica);
    _store.write('appli-$app', replica.encode());
    if (_reached.contains(app)) sendSoon(replica);
  }

  /// Makes sure that the space of an [app] is there. For [exchangeOwn], and
  /// for an app that writes in it by itself.
  Future<SpaceKey> reachOwn(String app) async {
    final space = ownSpace(app);
    if (_reached.contains(app)) return space;
    final spaces = EurobaseSpaces(api);
    if (!await spaces.isMember(space.id)) await spaces.create(space);
    if (personal.get('space', 'appli-$app') == null) {
      edit((p) => p.put('space', 'appli-$app', {'own': true}));
    }
    _reached.add(app);
    return space;
  }

  /// The photos and documents of this person. The mark tells any app that
  /// erases the account that there are some.
  EurobaseFiles get files {
    if (personal.get('space', 'fichiers') == null) {
      edit((p) => p.put('space', 'fichiers', {'own': true}));
    }
    return EurobaseFiles(api);
  }

  /// Exchanges with the server now, then stays up to date. Throws when it
  /// cannot be reached or when something is missing.
  Future<SyncReport> exchangeOwn(String app) async {
    final replica = own(app), space = replica.space;
    await reachOwn(app);
    final sending = replica.hasUnsent;
    final report = await replica.sync(EurobaseStore(api, space.id));
    if (!report.complete) throw const AccountException(AccountProblem.notReady);
    if (sending) {
      try {
        await EurobaseLive.ring(api, space.id, replica.device);
      } catch (_) {
        // The other devices will see it at their next exchange.
      }
    }
    follow(replica);
    return report;
  }

  /// Changes the personal space: kept here at once, sent when possible.
  void edit(void Function(Replica personal) change) {
    change(personal);
    _store.write('personal', personal.encode());
    sendSoon(personal);
    _changes.add(null);
  }

  void rename(String name) =>
      edit((p) => p.put('profile', 'me', {'name': name.trim()}));
  void changeLook(String look) =>
      edit((p) => p.put('profile', 'me', {'look': look}));

  /// Exchanges the personal space once: for work done while the app is not on
  /// screen, when nothing is followed live.
  Future<void> sendNow() async {
    await personal.sync(EurobaseStore(api, personal.space.id));
    try {
      await EurobaseLive.ring(api, personal.space.id, personal.device);
    } catch (_) {
      // The other devices will see it at their next exchange.
    }
  }

  /// Exchanges the personal space now, for work that must not start from an
  /// old copy. Throws when the server cannot be reached or when something is
  /// missing; tells the other devices only when something was sent.
  Future<void> exchangePersonal() async {
    final replica = personal, sending = replica.hasUnsent;
    final report = await replica.sync(EurobaseStore(api, replica.space.id));
    if (replica.takeChanges().isNotEmpty) _changes.add(null);
    if (!report.complete) throw const AccountException(AccountProblem.notReady);
    if (!sending) return;
    try {
      await EurobaseLive.ring(api, replica.space.id, replica.device);
    } catch (_) {
      // The other devices will see it at their next exchange.
    }
  }

  // ---- For another app of the family, on the same device

  /// Everything another app needs to use this account. A secret.
  String get handover =>
      jsonEncode({'v': 1, 'email': _email, 'key': _key!.rescue});

  Future<void> signInWithHandover(String text) async {
    final Map<String, dynamic> j;
    try {
      j = jsonDecode(text) as Map<String, dynamic>;
    } catch (e) {
      throw AccountException(AccountProblem.other, e);
    }
    await signInWithRescue(j['email'] as String, j['key'] as String);
  }
}
