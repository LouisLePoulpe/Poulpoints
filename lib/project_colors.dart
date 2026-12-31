import 'package:flutter/material.dart';
import 'package:poul_commun/poul_commun.dart';

/// Colours offered for a project, in the order of the rainbow. Those of the
/// family come from [PoulSubjects]. The names are read by screen readers.
const projectPalette = <(String, Color)>[
  ('Rouge', Color(0xFFD32F2F)),
  ('Corail', PoulSubjects.coral),
  ('Orange', PoulSubjects.orange),
  ('Jaune', Color(0xFFE0A800)),
  ('Citron', Color(0xFFB4BE1E)),
  ('Vert', PoulSubjects.green),
  ('Turquoise', PoulSubjects.turquoise),
  ('Ciel', Color(0xFF039BE5)),
  ('Bleu', Color(0xFF2F6BEA)),
  ('Lilas', PoulSubjects.lilac),
  ('Violet', Color(0xFF9C27B0)),
  ('Rose', PoulSubjects.pink),
  ('Brun', PoulSubjects.brown),
  ('Ardoise', PoulSubjects.slate),
];

/// The colour chosen for [project], or else the one its name gives.
Color projectColor(String project, Map<String, int> chosen) =>
    switch (chosen[project]) {
      final int argb => Color(argb),
      null => PoulSubjects.of(project),
    };

/// Asks for the colour of [project]. Null when nothing was chosen; the record
/// holds null for « Automatique ».
Future<({int? color})?> pickProjectColor(
  BuildContext context,
  String project,
  int? current,
) => showDialog<({int? color})>(
  context: context,
  builder: (context) => AlertDialog(
    title: Text('Couleur de « $project »'),
    content: SizedBox(
      width: 340,
      child: SingleChildScrollView(
        child: ProjectColorChoice(
          selected: current,
          automatic: PoulSubjects.of(project),
          onSelected: (color) => Navigator.pop(context, (color: color)),
        ),
      ),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('Annuler'),
      ),
    ],
  ),
);

/// Asks for the name of a new project, and its colour if the person wants one.
class NewProjectDialog extends StatefulWidget {
  const NewProjectDialog({super.key});

  @override
  State<NewProjectDialog> createState() => _NewProjectDialogState();
}

class _NewProjectDialogState extends State<NewProjectDialog> {
  final _name = TextEditingController();
  int? _color;

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('Nouveau projet'),
    content: SizedBox(
      width: 340,
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // Room for the label of the field, which rises when it is used.
            const SizedBox(height: 8),
            TextField(
              controller: _name,
              autofocus: true,
              decoration: const InputDecoration(labelText: 'Nom du projet'),
            ),
            const SizedBox(height: 16),
            const Text('Couleur'),
            ProjectColorChoice(
              selected: _color,
              onSelected: (color) => setState(() => _color = color),
            ),
          ],
        ),
      ),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('Annuler'),
      ),
      FilledButton(
        onPressed: () =>
            Navigator.pop(context, (name: _name.text.trim(), color: _color)),
        child: const Text('Créer'),
      ),
    ],
  );
}

class ProjectColorChoice extends StatelessWidget {
  const ProjectColorChoice({
    super.key,
    required this.selected,
    required this.onSelected,
    this.automatic,
  });

  /// Null for « Automatique ».
  final int? selected;
  final ValueChanged<int?> onSelected;

  /// What « Automatique » gives, when the name is known.
  final Color? automatic;

  @override
  Widget build(BuildContext context) => Column(
    mainAxisSize: MainAxisSize.min,
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Wrap(
        children: [
          for (final (name, color) in projectPalette)
            _Disc(
              name: name,
              color: color,
              selected: selected == color.toARGB32(),
              onTap: () => onSelected(color.toARGB32()),
            ),
        ],
      ),
      const SizedBox(height: 4),
      ChoiceChip(
        avatar: automatic == null || selected == null
            ? null
            : CircleAvatar(backgroundColor: automatic),
        label: const Text('Automatique'),
        tooltip: 'La couleur vient du nom du projet',
        selected: selected == null,
        onSelected: (_) => onSelected(null),
      ),
    ],
  );
}

/// A 32 px disc in a 48 px touch target.
class _Disc extends StatelessWidget {
  const _Disc({
    required this.name,
    required this.color,
    required this.selected,
    required this.onTap,
  });

  final String name;
  final Color color;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Semantics(
    button: true,
    selected: selected,
    child: Tooltip(
      message: name,
      child: InkWell(
        onTap: onTap,
        customBorder: const CircleBorder(),
        child: Padding(
          padding: const EdgeInsets.all(8),
          child: Container(
            width: 32,
            height: 32,
            decoration: BoxDecoration(
              color: color,
              shape: BoxShape.circle,
              border: selected
                  ? Border.all(color: PoulColors.of(context).ink, width: 3)
                  : null,
            ),
            child: selected
                ? Icon(
                    Icons.check,
                    size: 18,
                    color:
                        ThemeData.estimateBrightnessForColor(color) ==
                            Brightness.dark
                        ? Colors.white
                        : Colors.black,
                  )
                : null,
          ),
        ),
      ),
    ),
  );
}
