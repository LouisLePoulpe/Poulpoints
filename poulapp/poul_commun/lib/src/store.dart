import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;

import 'art/poulpe.dart';
import 'family.dart';

/// An app of the family on this device.
@immutable
class InstalledApp {
  const InstalledApp(this.version, {this.code, this.package});

  final String version;

  /// Android only: what it compares, and the exact copy, e.g. a trial.
  final int? code;
  final String? package;
}

/// A published version, for this kind of device.
@immutable
class PoulRelease {
  const PoulRelease({
    required this.app,
    required this.version,
    required this.url,
    required this.sha256,
    required this.size,
    this.package,
    this.news,
    this.from,
  });

  final PoulApp app;
  final String version, url, sha256;
  final int size;
  final String? package;

  /// What is new, in one line.
  final String? news;

  /// The version it replaces here; null when the app is not installed.
  final String? from;

  /// « 29 Mo ».
  String get weight {
    final megas = size / 1e6;
    return megas < 1
        ? '${megas.toStringAsFixed(1).replaceFirst('.', ',')} Mo'
        : '${megas.round()} Mo';
  }
}

enum StoreProblem {
  network('Pas de connexion : réessaie plus tard.'),
  damaged('Le fichier reçu n’est pas le bon : rien n’a été installé.'),
  refused('Installation annulée.'),
  blocked(
    'Ton téléphone a bloqué l’installation : regarde du côté de Play Protect '
    'ou, sur un Samsung, de « Blocage auto » dans les réglages de sécurité.',
  ),
  incompatible('Cette version ne va pas sur cet appareil.'),
  failed('L’installation n’a pas marché. Réessaie plus tard.');

  const StoreProblem(this.message);
  final String message;
}

/// What can be installed or updated here.
@immutable
class PoulOffers {
  const PoulOffers(this.releases);

  /// Only the apps that are missing here, or older here.
  final Map<PoulApp, PoulRelease> releases;

  List<PoulRelease> get updates => [
    for (final release in releases.values)
      if (release.from != null) release,
  ];
}

/// The published versions of the apps, and how to install them. The file they
/// come from is checked before anything is installed: by PoulInstaller.java on
/// Android, by maj.py on a computer.
class PoulStore {
  const PoulStore({
    this.catalogue = address,
    this.channel = const MethodChannel('fr.poulapp/store'),
    this.newClient = http.Client.new,
    this.folder,
  });

  /// Written by outils/catalogue.py. It never moves: it is in every app.
  static const address = String.fromEnvironment(
    'POUL_CATALOGUE',
    defaultValue: 'https://louislepoulpe.github.io/PoulApp/versions.json',
  );

  final String catalogue;
  final MethodChannel channel;
  final http.Client Function() newClient;

  /// Where outils/pc/installer.sh puts the apps on a computer.
  final String? folder;

  static bool get _onPhone =>
      !kIsWeb && defaultTargetPlatform == TargetPlatform.android;

  String? get _folder {
    if (folder != null) return folder;
    final environment = Platform.environment;
    final data = environment['XDG_DATA_HOME'];
    if (data != null && data.isNotEmpty) return '$data/poulapp';
    final home = environment['HOME'];
    return home == null ? null : '$home/.local/share/poulapp';
  }

  /// The apps here and their versions.
  Future<Map<PoulApp, InstalledApp>> installed() async {
    if (PoulFamily.onComputer) {
      return {
        for (final app in PoulApp.values)
          if (_versionOnComputer(app) case final version?)
            app: InstalledApp(version),
      };
    }
    if (!_onPhone) return const {};
    try {
      final found = await channel.invokeMapMethod<String, Map>('versions', {
        for (final app in PoulApp.values) app.name: ?app.packageName,
      });
      return {
        for (final app in PoulApp.values)
          if (found?[app.name] case final Map here)
            app: InstalledApp(
              here['version'] as String? ?? '',
              code: here['code'] as int?,
              package: here['package'] as String?,
            ),
      };
    } on PlatformException {
      return const {};
    } on MissingPluginException {
      return const {};
    }
  }

  /// `poulplan` leads to `poulplan-1.6.2-2026-12-31-020202`.
  String? _versionOnComputer(PoulApp app) {
    final link = Link('$_folder/${app.command}');
    if (app.command == null || !link.existsSync()) return null;
    final target = link.targetSync().split('/').last;
    return RegExp('^${app.command}-([0-9.]+)-').firstMatch(target)?[1];
  }

  /// Reads the catalogue. Null when it cannot be reached.
  Future<PoulOffers?> look() async {
    if (!_onPhone && !PoulFamily.onComputer) return null;
    // The tests of an app never read the real one.
    if (newClient == http.Client.new &&
        Platform.environment.containsKey('FLUTTER_TEST')) {
      return null;
    }
    final client = newClient();
    try {
      final answer = await client
          .get(Uri.parse(catalogue))
          .timeout(const Duration(seconds: 15));
      if (answer.statusCode != 200) return null;
      final here = await installed();
      if (PoulFamily.onComputer) {
        return readCatalogue(utf8.decode(answer.bodyBytes), here);
      }
      final own = await channel.invokeMethod<String>('own') ?? '';
      final text = utf8.decode(answer.bodyBytes);
      final offers = readCatalogue(text, here, own: own);
      // PoulPause has no Internet: it reads it here.
      await channel.invokeMethod<void>('keep', text);
      return offers;
    } on Exception {
      return null;
    } finally {
      client.close();
    }
  }

  /// [own] is the Android identifier of this app; without it, for a computer.
  /// What cannot be understood is left out: a later catalogue may say more.
  static PoulOffers readCatalogue(
    String text,
    Map<PoulApp, InstalledApp> installed, {
    String? own,
  }) {
    final releases = <PoulApp, PoulRelease>{};
    final Object? all = switch (jsonDecode(text)) {
      {'format': 1, 'apps': final Object apps} => apps,
      _ => null,
    };
    if (all is! Map) return const PoulOffers({});
    for (final app in PoulApp.values) {
      final entry = all[app.name];
      if (entry is! Map) continue;
      final here = installed[app];
      final file = own == null
          ? entry['linux']
          : _fileFor(app, entry['android'], here, own);
      if (file case {
        'url': final String url,
        'sha256': final String sha256,
        'size': final int size,
      }) {
        final version = (file['version'] ?? entry['version']) as Object?;
        if (version is! String) continue;
        if (here != null) {
          final code = file['code'];
          final newer = own == null
              ? compareVersions(version, here.version) > 0
              : code is int && here.code != null && code > here.code!;
          if (!newer) continue;
        }
        releases[app] = PoulRelease(
          app: app,
          version: version,
          url: url,
          sha256: sha256,
          size: size,
          package: file['package'] as String?,
          news: entry['news'] is String ? entry['news'] as String : null,
          from: here?.version,
        );
      }
    }
    return PoulOffers(releases);
  }

  /// The file of the copy that is here; else the one to install from this
  /// app: trial copies go together.
  static Map? _fileFor(
    PoulApp app,
    Object? files,
    InstalledApp? here,
    String own,
  ) {
    if (files is! List) return null;
    Map? named(String? package) {
      for (final file in files) {
        if (file is Map && file['package'] == package) return file;
      }
      return null;
    }

    if (here != null) return named(here.package);
    return (own.endsWith('.essai')
            ? named('${app.packageName}.essai')
            : null) ??
        named(app.packageName);
  }

  /// Negative, zero or positive, like « 1.10.0 » and « 1.9.2 ».
  static int compareVersions(String a, String b) {
    List<int> parts(String v) => [
      for (final part in v.split('.')) int.tryParse(part) ?? 0,
    ];
    final x = parts(a), y = parts(b);
    for (var i = 0; i < x.length || i < y.length; i++) {
      final step = (i < x.length ? x[i] : 0) - (i < y.length ? y[i] : 0);
      if (step != 0) return step;
    }
    return 0;
  }

  static Completer<StoreProblem?>? _running;
  static ValueChanged<double>? _progress;

  /// Goes up when PoulPause, which has no Internet, sends somebody here to
  /// install an app.
  static final familyAsked = ValueNotifier(0);

  /// To call once the app can show something.
  Future<void> listen() async {
    if (!_onPhone) return;
    channel.setMethodCallHandler((call) async {
      switch (call.method) {
        case 'progress':
          _progress?.call(call.arguments as double);
        case 'end':
          _finish(_problem(call.arguments as String?));
        case 'family':
          await _takeFamily();
      }
    });
    await _takeFamily();
  }

  Future<void> _takeFamily() async {
    try {
      if (await channel.invokeMethod<bool>('takeFamily') ?? false) {
        familyAsked.value++;
      }
    } on PlatformException {
      // Nothing was asked.
    } on MissingPluginException {
      // The same.
    }
  }

  static void _finish(StoreProblem? problem) {
    final running = _running;
    _running = null;
    _progress = null;
    running?.complete(problem);
  }

  static StoreProblem? _problem(String? name) => name == null
      ? null
      : StoreProblem.values.asNameMap()[name] ?? StoreProblem.failed;

  /// Null once installed. [onProgress] goes from 0 to 1; at 1, Android asks
  /// the person. An app that updates itself is closed before the end.
  Future<StoreProblem?> install(
    PoulRelease release, {
    required ValueChanged<double> onProgress,
    bool itself = false,
  }) async {
    if (PoulFamily.onComputer) {
      return _installOnComputer(release, onProgress, itself);
    }
    await listen();
    _finish(StoreProblem.refused);
    final running = _running = Completer();
    _progress = onProgress;
    try {
      final problem = await channel.invokeMethod<String>('install', {
        'url': release.url,
        'package': release.package,
        'sha256': release.sha256,
        'size': release.size,
      });
      if (problem != null) _finish(_problem(problem));
    } on PlatformException {
      _finish(StoreProblem.failed);
    } on MissingPluginException {
      _finish(StoreProblem.failed);
    }
    return running.future;
  }

  /// maj.py reads the catalogue again by itself: only the name is given.
  Future<StoreProblem?> _installOnComputer(
    PoulRelease release,
    ValueChanged<double> onProgress,
    bool itself,
  ) async {
    try {
      // On its own: it goes on when it closes this very app to replace it.
      final work = await Process.start('python3', [
        '$_folder/maj.py',
        'installer',
        release.app.name,
        '--catalogue=$catalogue',
        if (itself) '--rouvrir',
      ], mode: ProcessStartMode.detachedWithStdio);
      unawaited(work.stderr.drain<void>());
      final lines = work.stdout
          .transform(utf8.decoder)
          .transform(const LineSplitter());
      await for (final line in lines) {
        switch (jsonDecode(line)) {
          case {'progress': final num done}:
            onProgress(done.toDouble());
          case {'end': final String? problem}:
            return _problem(problem);
        }
      }
    } on ProcessException {
      return StoreProblem.failed;
    } on FormatException {
      return StoreProblem.failed;
    }
    return StoreProblem.failed;
  }
}
