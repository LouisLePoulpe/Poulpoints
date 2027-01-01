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

/// The categories by name, each one followed by what is in it.
List<({String category, bool inside})> orderedCategories(
  Iterable<String> projects,
  Map<String, String> parents,
) => categoryTree(
  [...projects]..sort(),
  ref: (p) => p,
  parent: (p) => parents[p],
);

typedef EditedCategory = ({String name, int? color, String? parent});

/// Asks for the name and the colour of a category, and what it is in: a new
/// one, or [current]. Null when nothing was decided.
class CategoryDialog extends StatefulWidget {
  const CategoryDialog({
    super.key,
    this.current,
    this.color,
    this.parent,
    required this.taken,
    this.main = const {},
  });

  final String? current;

  /// The one it has, chosen or not.
  final Color? color;

  /// The category it is in, or where a new one goes at first.
  final String? parent;

  /// The other ones.
  final Iterable<String> taken;

  /// The colours of those it may be put in; null when it stays a main one,
  /// with its own sub-categories.
  final Map<String, Color>? main;

  @override
  State<CategoryDialog> createState() => _CategoryDialogState();
}

class _CategoryDialogState extends State<CategoryDialog> {
  late final _name = TextEditingController(text: widget.current);
  late String? _parent = widget.parent;
  late Color? _color =
      widget.color ?? (_parent == null ? null : widget.main?[_parent]);

  /// A chosen colour stays; otherwise a new one takes the colour of the
  /// category it is in.
  late bool _chosen = widget.current != null;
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
    Navigator.pop<EditedCategory>(context, (
      name: name,
      color: _color?.toARGB32(),
      parent: _parent,
    ));
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: Text(
      widget.current != null
          ? 'Modifier la catégorie'
          : widget.parent != null
          ? 'Nouvelle sous-catégorie'
          : 'Nouvelle catégorie',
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
            if (widget.main case final main? when main.isNotEmpty) ...[
              DropdownButtonFormField<String?>(
                initialValue: _parent,
                isExpanded: true,
                decoration: const InputDecoration(labelText: 'Dans'),
                items: [
                  const DropdownMenuItem(
                    value: null,
                    child: Text('Aucune : catégorie principale'),
                  ),
                  for (final name in main.keys)
                    DropdownMenuItem(
                      value: name,
                      child: Text(name, overflow: TextOverflow.ellipsis),
                    ),
                ],
                onChanged: (name) => setState(() {
                  _parent = name;
                  if (!_chosen) _color = main[name] ?? _color;
                }),
              ),
              const SizedBox(height: 16),
            ] else if (widget.main == null) ...[
              const Text(
                'Elle contient des sous-catégories : elle reste une catégorie '
                'principale.',
              ),
              const SizedBox(height: 16),
            ],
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
    onTap: () => setState(() {
      _color = color;
      _chosen = true;
    }),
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
