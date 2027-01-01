import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../art/poulpe.dart';
import '../family.dart';
import '../store.dart';
import '../theme/poul_theme.dart';
import 'header.dart';
import 'updates.dart';

/// « La famille Poulp »: from one app to another, and where to install them.
class FamilyPage extends StatefulWidget {
  const FamilyPage({
    super.key,
    required this.current,
    this.family = const PoulFamily(),
    this.store = const PoulStore(),
    this.notes = const {},
  });

  final PoulApp current;
  final PoulFamily family;
  final PoulStore store;

  /// One line of news per app, instead of what it is for.
  final Map<PoulApp, String> notes;

  static Future<void> open(
    BuildContext context,
    PoulApp current, {
    Map<PoulApp, String> notes = const {},
  }) => Navigator.of(context, rootNavigator: true).push(
    MaterialPageRoute<void>(
      fullscreenDialog: true,
      builder: (_) => FamilyPage(current: current, notes: notes),
    ),
  );

  @override
  State<FamilyPage> createState() => _FamilyPageState();
}

class _FamilyPageState extends State<FamilyPage> {
  late final _installs = PoulInstalls(widget.store, widget.current);
  late final AppLifecycleListener _life;
  Set<PoulApp> _installed = const {};
  Map<PoulApp, PoulRelease> _offers = const {};

  /// The catalogue was read, or could not be.
  bool? _reached;

  @override
  void initState() {
    super.initState();
    _installs.addListener(_moved);
    // An app may have been installed or removed in the meantime.
    _life = AppLifecycleListener(onResume: _look);
    _look();
  }

  @override
  void dispose() {
    _life.dispose();
    _installs.dispose();
    super.dispose();
  }

  void _moved() => setState(() {});

  Future<void> _look() async {
    final installed = await widget.family.installed();
    if (!mounted) return;
    setState(() => _installed = installed);
    final offers = await widget.store.look();
    if (!mounted) return;
    setState(() {
      _reached = offers != null;
      if (offers != null) {
        _offers = {
          // This very app, when it was not put here by an installer.
          for (final MapEntry(key: app, value: release)
              in offers.releases.entries)
            if (app != widget.current || release.from != null) app: release,
        };
      }
    });
  }

  void _say(String text) => ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(text)));

  Future<void> _open(PoulApp app, bool here) async {
    if (app == widget.current) return Navigator.of(context).pop();
    if (here && await widget.family.open(app)) return;
    if (!mounted) return;
    if (_offers[app] case final release? when !here) return _install(release);
    _say(
      app.packageName == null
          ? '${app.label} arrive bientôt.'
          : app.command == null && PoulFamily.onComputer
          ? '${app.label} s’installe sur un téléphone.'
          : _reached == false
          ? StoreProblem.network.message
          : '${app.label} n’est pas sur cet appareil.',
    );
  }

  Future<void> _install(PoulRelease release) async {
    // Android can be asked again; only one download at a time.
    if (_installs.progress.values.any((value) => value < 1)) return;
    final app = release.app;
    if (app == widget.current) {
      await UpdatesSheet.show(context, app, [release], widget.store);
      return;
    }
    final installed = await _installs.run([release]);
    if (!mounted) return;
    if (installed) {
      await _look();
      if (!mounted) return;
      _say(
        release.from == null
            ? '${app.label} est installée.'
            : '${app.label} est à jour.',
      );
    } else if (_installs.problems[app] case final problem?) {
      _say(problem.message);
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = PoulColors.of(context);
    final installed = {..._installed, ..._installs.done, widget.current};
    final tiles = [
      for (final app in PoulApp.values)
        () {
          final here = installed.contains(app);
          final release = _installs.done.contains(app) ? null : _offers[app];
          return _Tile(
            key: ValueKey(app),
            app: app,
            here: here,
            note: app == widget.current
                ? 'Tu es ici'
                : here
                ? widget.notes[app] ?? app.purpose
                : app.packageName == null || release != null
                ? app.purpose
                : app.command == null && PoulFamily.onComputer
                ? 'Sur le téléphone'
                : 'Pas installée',
            action: app.packageName == null
                ? 'Bientôt'
                : release == null
                ? null
                : here
                ? 'Mettre à jour'
                : 'Installer · ${release.weight}',
            progress: _installs.progress[app],
            onAction: release == null ? null : () => _install(release),
            onTap: () => _open(app, here),
          );
        }(),
    ];
    return AnnotatedRegion<SystemUiOverlayStyle>(
      // The bars of the phone take the colour of the page.
      value:
          (Theme.of(context).appBarTheme.systemOverlayStyle ??
                  SystemUiOverlayStyle.dark)
              .copyWith(
                systemNavigationBarColor: c.header,
                systemNavigationBarContrastEnforced: false,
              ),
      child: Scaffold(
        backgroundColor: c.header,
        body: SafeArea(
          child: LayoutBuilder(
            builder: (context, space) {
              final columns = space.maxWidth < 600 ? 2 : 3;
              return SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(16, 10, 16, 24),
                child: Center(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 720),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        _head(c),
                        for (var i = 0; i < tiles.length; i += columns) ...[
                          SizedBox(height: i == 0 ? 6 : 14),
                          // A row is as high as its highest tile.
                          IntrinsicHeight(
                            child: Row(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                for (var j = i; j < i + columns; j++) ...[
                                  if (j > i) const SizedBox(width: 14),
                                  Expanded(
                                    child: j < tiles.length
                                        ? tiles[j]
                                        : const SizedBox(),
                                  ),
                                ],
                              ],
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                ),
              );
            },
          ),
        ),
      ),
    );
  }

  Widget _head(PoulColors c) => ConstrainedBox(
    constraints: const BoxConstraints(minHeight: 56),
    child: Row(
      children: [
        const SizedBox(width: 4),
        Expanded(
          child: Semantics(
            header: true,
            child: Text(
              'La famille Poulp',
              style: PoulText.title(
                30,
                weight: FontWeight.w700,
                color: c.headerInk,
              ),
            ),
          ),
        ),
        IconButton(
          onPressed: () => Navigator.of(context).pop(),
          tooltip: 'Fermer',
          constraints: const BoxConstraints.tightFor(width: 48, height: 48),
          icon: Icon(Icons.close_rounded, size: 30, color: c.headerInk),
        ),
      ],
    ),
  );
}

/// The same in PoulPécule (`Family.jsx`) and PoulPause (`FamilyActivity`):
/// what changes here changes there.
class _Tile extends StatelessWidget {
  const _Tile({
    super.key,
    required this.app,
    required this.here,
    required this.note,
    required this.onTap,
    this.action,
    this.onAction,
    this.progress,
  });
  final PoulApp app;
  final bool here;
  final String note;

  /// The button under it; without [onAction], only a word.
  final String? action;
  final VoidCallback? onAction;
  final double? progress;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = PoulColors.of(context);
    return Material(
      color: c.background,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(26),
        side: BorderSide(color: c.edge, width: 2.5),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        excludeFromSemantics: true,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(10, 12, 10, 12),
          child: Column(
            children: [
              Semantics(
                button: true,
                label: '${app.label}, $note',
                excludeSemantics: true,
                onTap: onTap,
                child: Column(
                  children: [
                    Opacity(
                      opacity: here ? 1 : .45,
                      child: Poulpe(app, size: 110),
                    ),
                    const SizedBox(height: 4),
                    PoulName(app, size: 21),
                    Text(
                      note,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      textAlign: TextAlign.center,
                      style: PoulText.body(
                        14,
                        weight: FontWeight.w700,
                        color: c.rowMuted,
                      ),
                    ),
                  ],
                ),
              ),
              if (progress != null || action != null) const Spacer(),
              if (progress case final value?)
                _foot(Center(child: InstallProgress(value)))
              else if (action case final action?)
                _foot(_Action(action, app: app, onTap: onAction)),
            ],
          ),
        ),
      ),
    );
  }

  /// The same height for the button and for the progress that replaces it.
  static Widget _foot(Widget child) => Padding(
    padding: const EdgeInsets.only(top: 8),
    child: ConstrainedBox(
      constraints: const BoxConstraints(
        minHeight: 48,
        minWidth: double.infinity,
      ),
      child: child,
    ),
  );
}

/// A small pill: yellow to press, plain when it only says something.
class _Action extends StatelessWidget {
  const _Action(this.text, {required this.app, this.onTap});
  final String text;
  final PoulApp app;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final c = PoulColors.of(context);
    final pill = FittedBox(
      child: Text(
        text,
        style: PoulText.body(
          15,
          weight: FontWeight.w800,
          color: onTap == null ? c.rowMuted : PoulColors.navy,
        ),
      ),
    );
    return Semantics(
      button: onTap != null,
      label: onTap == null ? null : '$text ${app.label}',
      excludeSemantics: onTap != null,
      onTap: onTap,
      child: Material(
        color: onTap == null ? c.bar : PoulColors.yellow,
        shape: StadiumBorder(
          side: onTap == null
              ? BorderSide.none
              : BorderSide(color: c.edge, width: 2),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          excludeFromSemantics: true,
          child: Container(
            constraints: const BoxConstraints(minHeight: 48),
            alignment: Alignment.center,
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 4),
            child: pill,
          ),
        ),
      ),
    );
  }
}
