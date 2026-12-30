import 'package:flutter/material.dart';

import '../art/poulpe.dart';
import '../family.dart';
import '../theme/poul_theme.dart';
import 'header.dart';

/// « La famille Poulp »: from one app to another.
class FamilyPage extends StatefulWidget {
  const FamilyPage({
    super.key,
    required this.current,
    this.family = const PoulFamily(),
    this.notes = const {},
  });

  final PoulApp current;
  final PoulFamily family;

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
  late final Future<Set<PoulApp>> _installed = widget.family.installed();

  Future<void> _open(PoulApp app, bool installed) async {
    if (app == widget.current) return Navigator.of(context).pop();
    final messenger = ScaffoldMessenger.of(context);
    if (installed && await widget.family.open(app)) return;
    messenger
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(content: Text('${app.label} n’est pas sur cet appareil.')),
      );
  }

  @override
  Widget build(BuildContext context) {
    final c = PoulColors.of(context);
    return Scaffold(
      backgroundColor: c.header,
      body: SafeArea(
        child: FutureBuilder(
          future: _installed,
          builder: (context, snapshot) {
            final installed = {...?snapshot.data, widget.current};
            return CustomScrollView(
              slivers: [
                SliverPadding(
                  padding: const EdgeInsets.fromLTRB(20, 18, 8, 6),
                  sliver: SliverToBoxAdapter(
                    child: Row(
                      children: [
                        Expanded(
                          child: Semantics(
                            header: true,
                            child: Text(
                              'La famille Poulp',
                              style: PoulText.title(
                                32,
                                weight: FontWeight.w700,
                                color: c.headerInk,
                              ),
                            ),
                          ),
                        ),
                        IconButton(
                          onPressed: () => Navigator.of(context).pop(),
                          tooltip: 'Fermer',
                          icon: Icon(
                            Icons.close_rounded,
                            size: 30,
                            color: c.headerInk,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                SliverPadding(
                  padding: const EdgeInsets.fromLTRB(16, 6, 16, 24),
                  sliver: SliverGrid.builder(
                    gridDelegate: SliverGridDelegateWithMaxCrossAxisExtent(
                      maxCrossAxisExtent: 220,
                      mainAxisSpacing: 14,
                      crossAxisSpacing: 14,
                      mainAxisExtent:
                          168 + MediaQuery.textScalerOf(context).scale(46),
                    ),
                    itemCount: PoulApp.values.length,
                    itemBuilder: (context, i) {
                      final app = PoulApp.values[i];
                      final here = installed.contains(app);
                      return _Tile(
                        app: app,
                        here: here,
                        note: app == widget.current
                            ? 'Tu es ici'
                            : here
                            ? widget.notes[app] ?? app.purpose
                            : app.packageName == null
                            ? app.purpose
                            : app.command == null && PoulFamily.onComputer
                            ? 'Sur le téléphone'
                            : 'Pas installée',
                        onTap: () => _open(app, here),
                      );
                    },
                  ),
                ),
              ],
            );
          },
        ),
      ),
    );
  }
}

class _Tile extends StatelessWidget {
  const _Tile({
    required this.app,
    required this.here,
    required this.note,
    required this.onTap,
  });
  final PoulApp app;
  final bool here;
  final String note;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = PoulColors.of(context);
    return Semantics(
      button: true,
      label: '${app.label}, $note',
      excludeSemantics: true,
      child: Material(
        color: c.background,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(26),
          side: BorderSide(color: c.edge, width: 2.5),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(6, 12, 6, 10),
            child: Column(
              children: [
                Opacity(opacity: here ? 1 : .45, child: Poulpe(app, size: 128)),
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
        ),
      ),
    );
  }
}
