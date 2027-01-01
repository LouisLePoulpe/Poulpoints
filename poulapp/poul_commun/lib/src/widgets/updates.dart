import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:poul_synchro/account.dart';

import '../art/poulpe.dart';
import '../family.dart';
import '../store.dart';
import '../theme/poul_theme.dart';
import 'family_page.dart';
import 'header.dart';

/// The installations asked from one screen, and how far they are.
class PoulInstalls extends ChangeNotifier {
  PoulInstalls(this.store, this.current);

  final PoulStore store;

  /// The app this runs in.
  final PoulApp current;

  /// From 0 to 1; at 1, Android waits for the person.
  final progress = <PoulApp, double>{};
  final problems = <PoulApp, StoreProblem>{};
  final done = <PoulApp>{};
  bool _gone = false;

  bool get busy => progress.isNotEmpty;

  /// One after the other, this app last: it closes to be replaced. Stops at
  /// the first problem. Whether everything is installed.
  Future<bool> run(List<PoulRelease> releases) async {
    final ordered = [
      for (final release in releases)
        if (release.app != current) release,
      for (final release in releases)
        if (release.app == current) release,
    ];
    for (final release in ordered) {
      final app = release.app;
      if (done.contains(app)) continue;
      problems.remove(app);
      progress[app] = 0;
      _tell();
      final problem = await store.install(
        release,
        itself: app == current,
        onProgress: (value) {
          progress[app] = value;
          _tell();
        },
      );
      progress.remove(app);
      if (problem == null) {
        done.add(app);
      } else {
        problems[app] = problem;
      }
      _tell();
      if (problem != null) return false;
    }
    return true;
  }

  void _tell() {
    if (!_gone) notifyListeners();
  }

  @override
  void dispose() {
    _gone = true;
    super.dispose();
  }
}

/// Around the main screen of an app: tells somebody who has an account about
/// the new versions of every app of the family on this device.
class PoulUpdates extends StatefulWidget {
  const PoulUpdates({
    super.key,
    required this.app,
    required this.account,
    required this.child,
    this.store = const PoulStore(),
    this.now = DateTime.now,
  });

  final PoulApp app;
  final PoulAccount? account;
  final PoulStore store;
  final DateTime Function() now;
  final Widget child;

  /// How often the catalogue is read, and how long « Plus tard » lasts.
  static const every = Duration(hours: 6), later = Duration(days: 7);

  @override
  State<PoulUpdates> createState() => _PoulUpdatesState();
}

class _PoulUpdatesState extends State<PoulUpdates> {
  static const _memory = 'versions';
  late final AppLifecycleListener _life;
  StreamSubscription<void>? _account;
  bool _checking = false;

  @override
  void initState() {
    super.initState();
    _life = AppLifecycleListener(onResume: _check);
    _account = widget.account?.changes.listen((_) => _check());
    PoulStore.familyAsked.addListener(_openFamily);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      unawaited(widget.store.listen());
      _check();
    });
  }

  @override
  void dispose() {
    _life.dispose();
    _account?.cancel();
    PoulStore.familyAsked.removeListener(_openFamily);
    super.dispose();
  }

  void _openFamily() {
    if (mounted) FamilyPage.open(context, widget.app);
  }

  Map<String, dynamic> _remembered(AccountStore store) {
    try {
      return jsonDecode(store.read(_memory) ?? '{}') as Map<String, dynamic>;
    } catch (_) {
      return {};
    }
  }

  /// Never over something the person is doing: then, next time.
  bool get _free => mounted && (ModalRoute.of(context)?.isCurrent ?? true);

  Future<void> _check() async {
    final account = widget.account;
    if (_checking || account == null || !account.signedIn || !_free) return;
    final memory = _remembered(account.store);
    final now = widget.now(), read = memory['read'];
    if (read is int &&
        now.millisecondsSinceEpoch - read < PoulUpdates.every.inMilliseconds &&
        now.millisecondsSinceEpoch >= read) {
      return;
    }
    _checking = true;
    try {
      final offers = await widget.store.look();
      if (!mounted) return;
      if (offers == null || !_free || !account.signedIn) return;
      void remember(Map<String, Object> news) => account.store.write(
        _memory,
        jsonEncode({..._remembered(account.store), ...news}),
      );
      remember({'read': now.millisecondsSinceEpoch});
      final postponed = switch (memory['later']) {
        {'until': final int until, 'apps': final Map apps}
            when until > now.millisecondsSinceEpoch =>
          apps,
        _ => const {},
      };
      final updates = offers.updates;
      if (updates.every((r) => postponed[r.app.name] == r.version)) return;
      final wanted = await UpdatesSheet.show(
        context,
        widget.app,
        updates,
        widget.store,
      );
      if (wanted != true) {
        remember({
          'later': {
            'until': widget.now().add(PoulUpdates.later).millisecondsSinceEpoch,
            'apps': {for (final r in updates) r.app.name: r.version},
          },
        });
      }
    } finally {
      _checking = false;
    }
  }

  @override
  Widget build(BuildContext context) => widget.child;
}

/// « Nouvelles versions ». Gives true once everything is installed.
class UpdatesSheet extends StatefulWidget {
  const UpdatesSheet({
    super.key,
    required this.current,
    required this.updates,
    required this.store,
  });

  final PoulApp current;
  final List<PoulRelease> updates;
  final PoulStore store;

  static Future<bool?> show(
    BuildContext context,
    PoulApp current,
    List<PoulRelease> updates,
    PoulStore store,
  ) => showModalBottomSheet<bool>(
    context: context,
    isScrollControlled: true,
    useRootNavigator: true,
    useSafeArea: true,
    constraints: const BoxConstraints(maxWidth: 560),
    builder: (_) =>
        UpdatesSheet(current: current, updates: updates, store: store),
  );

  @override
  State<UpdatesSheet> createState() => _UpdatesSheetState();
}

class _UpdatesSheetState extends State<UpdatesSheet> {
  late final _installs = PoulInstalls(widget.store, widget.current);

  @override
  void dispose() {
    _installs.dispose();
    super.dispose();
  }

  Future<void> _go() async {
    final done = await _installs.run(widget.updates);
    if (done && mounted) Navigator.of(context).pop(true);
  }

  @override
  Widget build(BuildContext context) {
    final c = PoulColors.of(context);
    final one = widget.updates.length == 1;
    final itself = widget.updates.any((r) => r.app == widget.current);
    final note = [
      if (itself)
        PoulFamily.onComputer
            ? '${widget.current.label} se ferme, puis se rouvre à jour.'
            : '${widget.current.label} se ferme à la fin : rouvre-la ensuite.',
      'Tes données restent en place.',
    ].join(' ');
    return ListenableBuilder(
      listenable: _installs,
      builder: (context, _) => SingleChildScrollView(
        // Above the buttons of Android: « Plus tard » would leave the app.
        padding: EdgeInsets.fromLTRB(
          20,
          20,
          20,
          16 + MediaQuery.paddingOf(context).bottom,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Semantics(
              header: true,
              child: Text(
                one ? 'Nouvelle version' : 'Nouvelles versions',
                style: PoulText.title(
                  26,
                  weight: FontWeight.w700,
                  color: c.ink,
                ),
              ),
            ),
            const SizedBox(height: 6),
            for (final release in widget.updates) _row(c, release),
            const SizedBox(height: 8),
            Text(note, style: PoulText.body(14, color: c.muted)),
            const SizedBox(height: 14),
            FilledButton(
              onPressed: _installs.busy ? null : _go,
              child: Text(one ? 'Mettre à jour' : 'Tout mettre à jour'),
            ),
            const SizedBox(height: 4),
            TextButton(
              onPressed: () => Navigator.of(context).pop(false),
              child: Text(_installs.busy ? 'Fermer' : 'Plus tard'),
            ),
          ],
        ),
      ),
    );
  }

  Widget _row(PoulColors c, PoulRelease release) {
    final app = release.app, progress = _installs.progress[app];
    final problem = _installs.problems[app];
    final detail = [
      '${release.version} (tu as la ${release.from})',
      release.weight,
    ].join(' · ');
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Poulpe(app, size: 54),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                PoulName(app, size: 20),
                Text(detail, style: PoulText.body(14, color: c.muted)),
                if (release.news case final news?)
                  Text(news, style: PoulText.body(15, color: c.ink)),
                if (problem != null)
                  Text(
                    problem.message,
                    style: PoulText.body(14, color: c.negative),
                  ),
                if (progress != null) ...[
                  const SizedBox(height: 6),
                  InstallProgress(progress),
                ],
              ],
            ),
          ),
          if (_installs.done.contains(app))
            Icon(
              Icons.check_circle_rounded,
              color: c.positive,
              semanticLabel: 'Installée',
            ),
        ],
      ),
    );
  }
}

/// A line that fills up, then what is awaited.
class InstallProgress extends StatelessWidget {
  const InstallProgress(this.value, {super.key});
  final double value;

  @override
  Widget build(BuildContext context) {
    final c = PoulColors.of(context);
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        ClipRRect(
          borderRadius: BorderRadius.circular(6),
          child: LinearProgressIndicator(
            value: value >= 1 ? null : value,
            minHeight: 10,
            color: PoulColors.blue,
            backgroundColor: c.bar,
            semanticsLabel: 'Téléchargement',
          ),
        ),
        Text(
          value >= 1 ? 'Installation…' : '${(value * 100).round()} %',
          style: PoulText.body(13, color: c.rowMuted),
        ),
      ],
    );
  }
}
