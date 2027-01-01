import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import 'art/poulpe.dart';

/// The other apps of the family on this device. Items go from one to another
/// on Android only; on a Linux computer, they open each other and lend their
/// account.
class PoulFamily {
  const PoulFamily([
    this._channel = const MethodChannel('fr.poulapp/family'),
    this._launchers,
    this._data,
  ]);

  final MethodChannel _channel;

  /// Where outils/pc/installer.sh puts the launchers on a computer.
  final String? _launchers;

  /// Where the apps of a computer keep their files, each in its own folder.
  final String? _data;

  File? _launcher(PoulApp app) {
    final folder =
        _launchers ??
        switch (Platform.environment['HOME']) {
          final home? => '$home/.local/bin',
          null => null,
        };
    final command = app.command;
    if (folder == null || command == null) return null;
    final file = File('$folder/$command');
    return file.existsSync() ? file : null;
  }

  static bool get onComputer =>
      !kIsWeb && defaultTargetPlatform == TargetPlatform.linux;

  static bool get _supported =>
      !kIsWeb && defaultTargetPlatform == TargetPlatform.android;

  Future<Set<PoulApp>> installed() async {
    if (onComputer) {
      return {
        for (final app in PoulApp.values)
          if (_launcher(app) != null) app,
      };
    }
    if (!_supported) return const {};
    try {
      final names = await _channel.invokeListMethod<String>('installed', {
        for (final app in PoulApp.values) app.name: ?app.packageName,
      });
      return {
        for (final app in PoulApp.values)
          if (names?.contains(app.name) ?? false) app,
      };
    } on PlatformException {
      return const {};
    } on MissingPluginException {
      return const {};
    }
  }

  /// Opens [app], on [item] when it knows how to show it.
  Future<bool> open(PoulApp app, {String? item}) async {
    if (onComputer) {
      final launcher = _launcher(app);
      if (launcher == null) return false;
      try {
        await Process.start(
          launcher.path,
          const [],
          mode: ProcessStartMode.detached,
        );
        return true;
      } on ProcessException {
        return false;
      }
    }
    if (!_supported || app.packageName == null) return false;
    try {
      return await _channel.invokeMethod<bool>('open', {
            'package': app.packageName,
            'item': ?item,
          }) ??
          false;
    } on PlatformException {
      return false;
    } on MissingPluginException {
      return false;
    }
  }

  /// The apps that may lend their account. A computer knows which ones have
  /// one; Android only says it when asked.
  Future<Set<PoulApp>> lenders() async => {
    for (final app in await installed())
      if (app != PoulApp.pause && (!onComputer || _accountOf(app) != null)) app,
  };

  /// On a computer, the apps are not closed to one another: all their files
  /// belong to the same person.
  String? _accountOf(PoulApp app) {
    final env = Platform.environment;
    final data =
        _data ??
        switch ((env['XDG_DATA_HOME'], env['HOME'])) {
          (final set?, _) when set.isNotEmpty => set,
          (_, final home?) => '$home/.local/share',
          _ => null,
        };
    final file = switch (app) {
      PoulApp.points => 'com.example.poulpoints/partage/account.json',
      PoulApp.pecule => '${app.packageName}/compte/account',
      _ => '${app.packageName}/partage/account.json',
    };
    if (data == null) return null;
    try {
      var text = File('$data/$file').readAsStringSync();
      // PoulPécule packs what it keeps, see its account-worker.js.
      if (app == PoulApp.pecule) {
        text = utf8.decode(gzip.decode(base64.decode(text)));
      }
      final j = jsonDecode(text) as Map<String, dynamic>;
      return jsonEncode({
        'v': 1,
        'email': j['email'] as String,
        'key': j['key'] as String,
      });
    } catch (_) {
      return null; // No account there, or nothing one can use.
    }
  }

  /// Asks [app] for its account. « none » when it has none, null when refused.
  /// On Android the person agrees there; on a computer, whoever asks must show
  /// them which account it is.
  Future<String?> askAccount(PoulApp app) async {
    if (onComputer) return _accountOf(app) ?? 'none';
    if (!_supported || app.packageName == null) return 'none';
    try {
      return await _channel.invokeMethod<String>('askAccount', {
        'package': app.packageName,
      });
    } on PlatformException {
      return 'none';
    } on MissingPluginException {
      return 'none';
    }
  }

  /// Copies a secret. Android is told that it is one, so as not to show it.
  Future<void> copySecret(String text) async {
    if (_supported) {
      try {
        return await _channel.invokeMethod<void>('copySecret', text);
      } on PlatformException {
        // Copied like any other text, below.
      } on MissingPluginException {
        // The same.
      }
    }
    await Clipboard.setData(ClipboardData(text: text));
  }

  /// Calls [show] when another app opens this one on something, now or later.
  void onItem(void Function(String item) show) {
    if (!_supported) return;
    Future<void> take() async {
      final item = await takeItem();
      if (item != null) show(item);
    }

    _channel.setMethodCallHandler((call) async {
      if (call.method == 'item') await take();
    });
    unawaited(take());
  }

  /// What another app asked to show when it opened this one; once only.
  Future<String?> takeItem() async {
    if (!_supported) return null;
    try {
      return await _channel.invokeMethod<String>('takeItem');
    } on PlatformException {
      return null;
    } on MissingPluginException {
      return null;
    }
  }
}
