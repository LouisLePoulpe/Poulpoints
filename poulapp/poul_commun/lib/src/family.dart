import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import 'art/poulpe.dart';

/// The other apps of the family on this device. Accounts and items go from one
/// to another on Android only; on a Linux computer, they open each other.
class PoulFamily {
  const PoulFamily([
    this._channel = const MethodChannel('fr.poulapp/family'),
    this._launchers,
  ]);

  final MethodChannel _channel;

  /// Where outils/pc/installer.sh puts the launchers on a computer.
  final String? _launchers;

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

  /// Asks [app] for its account; the person agrees there. « none » when it
  /// has none, null when refused.
  Future<String?> askAccount(PoulApp app) async {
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
