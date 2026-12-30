import 'dart:math';

import 'package:flutter/material.dart';

import '../art/look.dart';
import '../art/poulpe.dart';
import '../theme/poul_theme.dart';
import '../widgets/flight.dart';

/// Where one makes an octopus in one's own image. Gives the look chosen, or
/// null when left without keeping it.
class WorkshopPage extends StatefulWidget {
  const WorkshopPage({super.key, required this.look, this.random});

  final PoulpeLook look;
  final Random? random;

  static Future<PoulpeLook?> open(BuildContext context, PoulpeLook look) =>
      Navigator.of(context).push(
        MaterialPageRoute<PoulpeLook>(
          fullscreenDialog: true,
          builder: (_) => WorkshopPage(look: look),
        ),
      );

  @override
  State<WorkshopPage> createState() => _WorkshopPageState();
}

const _tabs = [
  (LookPart.color, 'Couleur'),
  (LookPart.hair, 'Coiffure'),
  (LookPart.eyes, 'Yeux'),
  (LookPart.glasses, 'Lunettes'),
  (LookPart.mouth, 'Bouche'),
  (LookPart.beard, 'Barbe'),
  (LookPart.cheeks, 'Joues'),
  (LookPart.hat, 'Chapeau'),
  (LookPart.extra, 'Accessoire'),
];

class _WorkshopPageState extends State<WorkshopPage> {
  late final _random = widget.random ?? Random();
  late PoulpeLook _look = widget.look;
  final _before = <PoulpeLook>[];
  LookPart _part = LookPart.color;

  void _change(PoulpeLook look) {
    if (look == _look) return;
    setState(() {
      _before.add(_look);
      _look = look;
    });
  }

  @override
  Widget build(BuildContext context) {
    final c = PoulColors.of(context);
    final tall = MediaQuery.sizeOf(context).height > 620;
    return PoulScaffold(
      appBar: AppBar(
        title: const Text('Mon poulpe'),
        actions: [
          IconButton(
            onPressed: _before.isEmpty
                ? null
                : () => setState(() => _look = _before.removeLast()),
            tooltip: 'Annuler le dernier choix',
            icon: const Icon(Icons.undo_rounded),
          ),
          IconButton(
            onPressed: () => _change(PoulpeLook.random(_random)),
            tooltip: 'Au hasard',
            icon: const Icon(Icons.casino_outlined),
          ),
          const SizedBox(width: 6),
        ],
      ),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
            child: PersonPoulpe(
              _look,
              size: tall ? 220 : 130,
              semanticLabel: 'Ton poulpe : ${_look.description}',
            ),
          ),
          SizedBox(
            height: 40 + MediaQuery.textScalerOf(context).scale(10),
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: 16),
              itemCount: _tabs.length,
              separatorBuilder: (_, _) => const SizedBox(width: 8),
              itemBuilder: (context, i) {
                final (part, label) = _tabs[i];
                return ChoiceChip(
                  label: Text(label),
                  showCheckmark: false,
                  selected: part == _part,
                  onSelected: (_) => setState(() => _part = part),
                );
              },
            ),
          ),
          const SizedBox(height: 8),
          Expanded(
            child: CustomScrollView(
              key: PageStorageKey(_part),
              slivers: [
                if (_part == LookPart.hair || _part == LookPart.beard)
                  SliverPadding(
                    padding: const EdgeInsets.fromLTRB(16, 4, 16, 10),
                    sliver: SliverToBoxAdapter(
                      child: _Swatches(
                        part: LookPart.hairColor,
                        look: _look,
                        onChanged: _change,
                      ),
                    ),
                  ),
                if (_part == LookPart.color)
                  SliverPadding(
                    padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
                    sliver: SliverToBoxAdapter(
                      child: _Swatches(
                        part: LookPart.color,
                        look: _look,
                        onChanged: _change,
                        size: 54,
                      ),
                    ),
                  )
                else
                  SliverPadding(
                    padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
                    sliver: SliverGrid.extent(
                      maxCrossAxisExtent: 124,
                      mainAxisSpacing: 10,
                      crossAxisSpacing: 10,
                      childAspectRatio:
                          1 /
                          (1.12 +
                              MediaQuery.textScalerOf(context).scale(1) * .16),
                      children: [
                        for (final id in PoulpeLook.idsOf(_part))
                          _Choice(
                            look: _look.change(_part, id),
                            label: PoulpeLook.labelOf(_part, id),
                            selected: _look[_part] == id,
                            onTap: () => _change(_look.change(_part, id)),
                          ),
                      ],
                    ),
                  ),
              ],
            ),
          ),
          DecoratedBox(
            decoration: BoxDecoration(
              border: Border(top: BorderSide(color: c.line, width: 2)),
            ),
            child: SafeArea(
              top: false,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 10, 16, 12),
                child: SizedBox(
                  width: double.infinity,
                  child: FilledButton(
                    onPressed: () => Navigator.of(context).pop(_look),
                    child: const Text('Garder ce poulpe'),
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _Choice extends StatelessWidget {
  const _Choice({
    required this.look,
    required this.label,
    required this.selected,
    required this.onTap,
  });
  final PoulpeLook look;
  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = PoulColors.of(context);
    return Semantics(
      button: true,
      selected: selected,
      label: label,
      excludeSemantics: true,
      child: Material(
        color: selected ? c.tint(PoulColors.yellow) : c.background,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(20),
          side: BorderSide(
            color: selected ? c.edge : c.line,
            width: selected ? 3 : 2,
          ),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.all(6),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Expanded(child: FittedBox(child: PersonPoulpe(look, size: 90))),
                Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: PoulText.body(
                    13,
                    weight: FontWeight.w700,
                    color: c.ink,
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

class _Swatches extends StatelessWidget {
  const _Swatches({
    required this.part,
    required this.look,
    required this.onChanged,
    this.size = 38,
  });
  final LookPart part;
  final PoulpeLook look;
  final ValueChanged<PoulpeLook> onChanged;
  final double size;

  @override
  Widget build(BuildContext context) {
    final c = PoulColors.of(context);
    return Wrap(
      spacing: 8,
      runSpacing: 8,
      children: [
        for (final id in PoulpeLook.idsOf(part))
          Semantics(
            button: true,
            selected: look[part] == id,
            label: PoulpeLook.labelOf(part, id),
            child: Tooltip(
              message: PoulpeLook.labelOf(part, id),
              child: InkResponse(
                onTap: () => onChanged(look.change(part, id)),
                radius: size / 2 + 6,
                child: Container(
                  width: size,
                  height: size,
                  margin: const EdgeInsets.all(3),
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: lookColor(part, id),
                    border: Border.all(
                      color: look[part] == id ? c.edge : c.line,
                      width: look[part] == id ? 4 : 2,
                    ),
                  ),
                  child: look[part] == id
                      ? Icon(
                          Icons.check_rounded,
                          size: size * .6,
                          color: lookColor(part, id).computeLuminance() > .35
                              ? PoulColors.navy
                              : Colors.white,
                        )
                      : null,
                ),
              ),
            ),
          ),
      ],
    );
  }
}
