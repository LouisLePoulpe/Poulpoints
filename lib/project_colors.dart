import 'package:flutter/material.dart';
import 'package:poul_commun/poul_commun.dart';

/// Colours offered for a category, in the order of the rainbow. Those of the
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

/// The colour chosen for the category [project], or else the one its name
/// gives.
Color projectColor(String project, Map<String, int> chosen) =>
    switch (chosen[project]) {
      final int argb => Color(argb),
      null => PoulSubjects.of(project),
    };

/// Asks for the name and the colour of a category: a new one, or [current].
/// Null when nothing was decided.
class CategoryDialog extends StatefulWidget {
  const CategoryDialog({
    super.key,
    this.current,
    this.color,
    required this.taken,
  });

  final String? current;

  /// The one it has, chosen or not.
  final Color? color;

  /// The other ones.
  final Iterable<String> taken;

  @override
  State<CategoryDialog> createState() => _CategoryDialogState();
}

class _CategoryDialogState extends State<CategoryDialog> {
  late final _name = TextEditingController(text: widget.current);
  late Color? _color = widget.color;
  String? _error;

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  void _submit() {
    final name = _name.text.trim(), key = categoryKey(name);
    final error = name.isEmpty
        ? 'Le nom est obligatoire'
        : widget.taken.any((other) => categoryKey(other) == key)
        ? 'Cette catégorie existe déjà'
        : null;
    if (error != null) {
      setState(() => _error = error);
      return;
    }
    Navigator.pop(context, (name: name, color: _color?.toARGB32()));
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: Text(
      widget.current == null ? 'Nouvelle catégorie' : 'Modifier la catégorie',
    ),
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
              // The keyboard would hide the colours.
              autofocus: widget.current == null,
              textCapitalization: TextCapitalization.sentences,
              decoration: InputDecoration(labelText: 'Nom', errorText: _error),
              onSubmitted: (_) => _submit(),
            ),
            const SizedBox(height: 16),
            const Text('Couleur'),
            Wrap(
              children: [
                // Chosen in PoulPlan, which offers others.
                if (widget.color case final own?
                    when !projectPalette.any((c) => _same(c.$2, own)))
                  _disc('Couleur actuelle', own),
                for (final (name, color) in projectPalette) _disc(name, color),
              ],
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
        onPressed: _submit,
        child: Text(widget.current == null ? 'Créer' : 'Enregistrer'),
      ),
    ],
  );

  static bool _same(Color a, Color? b) => a.toARGB32() == b?.toARGB32();

  Widget _disc(String name, Color color) => _Disc(
    name: name,
    color: color,
    selected: _same(color, _color),
    onTap: () => setState(() => _color = color),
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
