import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../art/look.dart';
import '../art/poulpe.dart';
import '../theme/poul_theme.dart';
import 'flight.dart';

/// « Poul » light, the rest bold.
class PoulName extends StatelessWidget {
  const PoulName(this.app, {super.key, this.size = 25, this.color});

  final PoulApp app;
  final double size;
  final Color? color;

  @override
  Widget build(BuildContext context) => Text.rich(
    TextSpan(
      text: 'Poul',
      children: [
        TextSpan(
          text: app.suffix,
          style: const TextStyle(fontWeight: FontWeight.w700),
        ),
      ],
    ),
    maxLines: 1,
    softWrap: false,
    overflow: TextOverflow.fade,
    style: PoulText.title(
      size,
      weight: FontWeight.w400,
      color: color ?? PoulColors.of(context).ink,
    ),
  );
}

/// From this width on, every app of the family has its header on one line and
/// its tabs on the left, whatever the device.
const poulWideFrom = 840.0;

bool isPoulWide(BuildContext context) =>
    MediaQuery.sizeOf(context).width >= poulWideFrom;

/// Top of the main screens: the octopus opens the family, then the name of
/// the app, its actions, and what the screen shows.
class PoulHeader extends StatelessWidget implements PreferredSizeWidget {
  const PoulHeader({
    super.key,
    required this.app,
    required this.title,
    this.subtitle,
    this.actions = const [],
    this.trailing,
    this.onTitleTap,
    this.onFamily,
    this.look,
    this.onAccount,
    this.bottom,
    this.textScale = 1,
    this.compact = false,
  });

  final PoulApp app;
  final String title;
  final String? subtitle;

  /// Next to the name: search, settings.
  final List<Widget> actions;

  /// Next to the title: arrows, a month, a switch.
  final Widget? trailing;
  final VoidCallback? onTitleTap;
  final VoidCallback? onFamily;

  /// The octopus of who is signed in, which opens the account.
  final PoulpeLook? look;
  final VoidCallback? onAccount;

  /// Under the title, e.g. tabs.
  final PreferredSizeWidget? bottom;

  /// `MediaQuery.textScalerOf(context).scale(1)`: the height follows it.
  final double textScale;

  /// Wide screens and phones on their side: everything on one line.
  final bool compact;

  double get _scale => textScale.clamp(1, 1.6);
  double get _titleHeight => 36 * _scale + (subtitle == null ? 0 : 22 * _scale);

  /// The same with or without a subtitle, from one tab and one app to another.
  double get _compactHeight => max(52, 58 * _scale);

  /// Titles begin at the same place in every app, whatever its name.
  static const _brandWidth = 248.0;

  /// Room for the name on a phone: under it, half its size.
  static const _nameFrom = 70.0;

  @override
  Size get preferredSize => Size.fromHeight(
    (compact ? 6 + _compactHeight : 8 + 52 + 4 + max(48, _titleHeight)) +
        6 +
        (bottom?.preferredSize.height ?? 0) +
        headerLineWidth,
  );

  @override
  Widget build(BuildContext context) {
    final c = PoulColors.of(context);
    final heading = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        Semantics(
          header: true,
          // A long date gets smaller rather than cut.
          child: FittedBox(
            fit: BoxFit.scaleDown,
            alignment: AlignmentDirectional.centerStart,
            child: Text(
              title,
              maxLines: 1,
              style: PoulText.title(
                27,
                weight: FontWeight.w700,
                color: c.headerInk,
              ),
            ),
          ),
        ),
        if (subtitle != null)
          Text(
            subtitle!,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: PoulText.body(16, color: c.headerInk),
          ),
      ],
    );
    final tappable = onTitleTap == null
        ? heading
        : InkWell(
            borderRadius: BorderRadius.circular(14),
            onTap: onTitleTap,
            child: heading,
          );
    final buttons = [
      ...actions,
      if (onAccount != null)
        IconButton(
          onPressed: onAccount,
          tooltip: 'Mon compte',
          padding: const EdgeInsets.all(4),
          icon: look == null
              ? const Icon(Icons.account_circle_outlined)
              : PersonPoulpe(look!, size: 38),
        ),
      const SizedBox(width: 6),
    ];
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value:
          Theme.of(context).appBarTheme.systemOverlayStyle ??
          SystemUiOverlayStyle.dark,
      child: Material(
        color: PoulScaffold.hasSky(context) ? Colors.transparent : c.header,
        shape: headerLine(c.edge),
        child: SafeArea(
          bottom: false,
          child: MediaQuery.withClampedTextScaling(
            maxScaleFactor: 1.6,
            child: IconTheme.merge(
              data: IconThemeData(color: c.headerInk),
              child: Padding(
                padding: const EdgeInsets.only(bottom: headerLineWidth),
                child: Column(
                  children: [
                    if (compact) ...[
                      const SizedBox(height: 6),
                      SizedBox(
                        height: _compactHeight,
                        child: Row(
                          children: [
                            SizedBox(
                              width: _brandWidth * _scale,
                              child: Row(
                                children: [
                                  const SizedBox(width: 10),
                                  _FamilyButton(app: app, onTap: onFamily),
                                  const SizedBox(width: 4),
                                  Flexible(
                                    child: PoulName(app, color: c.headerInk),
                                  ),
                                ],
                              ),
                            ),
                            Expanded(
                              child: Row(
                                children: [
                                  Flexible(child: tappable),
                                  const SizedBox(width: 8),
                                  ?trailing,
                                ],
                              ),
                            ),
                            ...buttons,
                          ],
                        ),
                      ),
                    ] else ...[
                      const SizedBox(height: 8),
                      SizedBox(
                        height: 52,
                        child: Row(
                          children: [
                            const SizedBox(width: 10),
                            _FamilyButton(app: app, onTap: onFamily),
                            const SizedBox(width: 4),
                            Expanded(
                              child: LayoutBuilder(
                                // Too small to read: the octopus is enough.
                                builder: (context, space) =>
                                    space.maxWidth < _nameFrom
                                    ? const SizedBox.shrink()
                                    : FittedBox(
                                        fit: BoxFit.scaleDown,
                                        alignment:
                                            AlignmentDirectional.centerStart,
                                        child: PoulName(
                                          app,
                                          color: c.headerInk,
                                        ),
                                      ),
                              ),
                            ),
                            ...buttons,
                          ],
                        ),
                      ),
                      const SizedBox(height: 4),
                      ConstrainedBox(
                        constraints: BoxConstraints(
                          minHeight: max(48, _titleHeight),
                        ),
                        child: Row(
                          children: [
                            const SizedBox(width: 16),
                            Expanded(child: tappable),
                            ?trailing,
                            const SizedBox(width: 8),
                          ],
                        ),
                      ),
                    ],
                    const SizedBox(height: 6),
                    ?bottom,
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _FamilyButton extends StatelessWidget {
  const _FamilyButton({required this.app, this.onTap});
  final PoulApp app;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) => Semantics(
    button: onTap != null,
    label: 'Ouvrir la famille Poulp',
    excludeSemantics: true,
    child: InkResponse(
      onTap: onTap,
      radius: 30,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 6),
        child: Poulpe(app),
      ),
    ),
  );
}

/// Previous and next, for the headers of days, weeks and months.
class PoulArrows extends StatelessWidget {
  const PoulArrows({
    super.key,
    required this.onPrevious,
    required this.onNext,
    this.previousLabel = 'Précédent',
    this.nextLabel = 'Suivant',
  });

  final VoidCallback? onPrevious, onNext;
  final String previousLabel, nextLabel;

  @override
  Widget build(BuildContext context) => Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      IconButton(
        onPressed: onPrevious,
        tooltip: previousLabel,
        icon: const Icon(Icons.arrow_back_ios_new_rounded, size: 22),
      ),
      IconButton(
        onPressed: onNext,
        tooltip: nextLabel,
        icon: const Icon(Icons.arrow_forward_ios_rounded, size: 22),
      ),
    ],
  );
}

/// Tabs at the bottom, with a line above them.
class PoulNavBar extends StatelessWidget {
  const PoulNavBar({
    super.key,
    required this.selectedIndex,
    required this.onSelected,
    required this.destinations,
  });

  final int selectedIndex;
  final ValueChanged<int> onSelected;
  final List<NavigationDestination> destinations;

  @override
  Widget build(BuildContext context) => DecoratedBox(
    position: DecorationPosition.foreground,
    decoration: BoxDecoration(
      border: Border(
        top: BorderSide(color: PoulColors.of(context).line, width: 2),
      ),
    ),
    child: MediaQuery.withClampedTextScaling(
      maxScaleFactor: 1.3,
      child: NavigationBar(
        selectedIndex: selectedIndex,
        onDestinationSelected: onSelected,
        destinations: destinations,
      ),
    ),
  );
}

/// The same tabs, on the left of wide screens, see [isPoulWide].
class PoulNavRail extends StatelessWidget {
  const PoulNavRail({
    super.key,
    required this.selectedIndex,
    required this.onSelected,
    required this.destinations,
    required this.child,
  });

  final int selectedIndex;
  final ValueChanged<int> onSelected;
  final List<NavigationDestination> destinations;

  /// What the chosen tab shows.
  final Widget child;

  @override
  Widget build(BuildContext context) => Row(
    children: [
      MediaQuery.withClampedTextScaling(
        maxScaleFactor: 1.3,
        child: NavigationRail(
          labelType: NavigationRailLabelType.all,
          // Wide enough for « Aujourd’hui »: the same in every app.
          minWidth: 96,
          // A phone on its side is not high enough for every tab.
          scrollable: true,
          selectedIndex: selectedIndex,
          onDestinationSelected: onSelected,
          destinations: [
            for (final d in destinations)
              NavigationRailDestination(
                icon: d.icon,
                selectedIcon: d.selectedIcon,
                label: Text(d.label),
              ),
          ],
        ),
      ),
      const VerticalDivider(width: 1),
      Expanded(child: child),
    ],
  );
}
