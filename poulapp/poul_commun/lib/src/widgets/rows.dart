import 'package:flutter/material.dart';

import '../art/poulpe.dart';
import '../theme/poul_theme.dart';
import 'flight.dart';

/// Round box to tick: yellow once done.
class PoulCheck extends StatelessWidget {
  const PoulCheck({
    super.key,
    required this.done,
    this.onChanged,
    this.size = 26,
    this.label,
  });

  final bool done;
  final ValueChanged<bool>? onChanged;
  final double size;
  final String? label;

  @override
  Widget build(BuildContext context) {
    final c = PoulColors.of(context);
    final box = AnimatedContainer(
      duration: const Duration(milliseconds: 160),
      width: size,
      height: size,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: done ? PoulColors.yellow : c.background,
        border: Border.all(color: done ? PoulColors.navy : c.ink, width: 2.5),
      ),
      child: done
          ? Icon(
              Icons.check_rounded,
              size: size - 9,
              color: PoulColors.navy,
              weight: 900,
            )
          : null,
    );
    return Semantics(
      checked: done,
      label: label,
      child: InkResponse(
        onTap: onChanged == null ? null : () => onChanged!(!done),
        radius: 24,
        child: SizedBox.square(dimension: 48, child: Center(child: box)),
      ),
    );
  }
}

/// A line coloured by its subject: a task, an article, an event.
class PoulRow extends StatelessWidget {
  const PoulRow({
    super.key,
    required this.title,
    this.subtitle,
    this.subject,
    this.done,
    this.onChecked,
    this.checkLabel,
    this.leading,
    this.from,
    this.trailing,
    this.onTap,
    this.onLongPress,
    this.dense = false,
  });

  final String title;
  final String? subtitle;

  /// Colour of what it is about; none for a white row with a border.
  final Color? subject;

  /// Shows a box to tick when not null.
  final bool? done;
  final ValueChanged<bool>? onChecked;
  final String? checkLabel;
  final Widget? leading;

  /// The app it comes from, when it is another one.
  final PoulApp? from;
  final Widget? trailing;
  final VoidCallback? onTap, onLongPress;
  final bool dense;

  @override
  Widget build(BuildContext context) {
    final c = PoulColors.of(context);
    final finished = done ?? false;
    final shape = RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(18),
      side: subject == null
          ? BorderSide(color: c.line, width: 2)
          : BorderSide.none,
    );
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Material(
        color: subject == null
            ? c.background
            : c.tint(subject!).withValues(alpha: finished ? .6 : 1),
        shape: shape,
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          onLongPress: onLongPress,
          child: ConstrainedBox(
            constraints: BoxConstraints(minHeight: dense ? 48 : 58),
            child: Row(
              children: [
                if (done != null)
                  Padding(
                    padding: const EdgeInsets.only(left: 1),
                    child: PoulCheck(
                      done: finished,
                      onChanged: onChecked,
                      label: checkLabel,
                    ),
                  )
                else
                  const SizedBox(width: 14),
                if (leading != null)
                  Padding(
                    padding: const EdgeInsets.only(right: 12),
                    child: leading,
                  ),
                Expanded(
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 6),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          title,
                          style:
                              PoulText.body(
                                16,
                                weight: FontWeight.w700,
                                color: finished ? c.rowMuted : c.ink,
                              ).copyWith(
                                decoration: finished
                                    ? TextDecoration.lineThrough
                                    : null,
                                decorationColor: c.rowMuted,
                              ),
                        ),
                        if (subtitle != null && subtitle!.isNotEmpty)
                          Text(
                            subtitle!,
                            style: PoulText.body(14, color: c.rowMuted),
                          ),
                      ],
                    ),
                  ),
                ),
                if (from != null)
                  Padding(
                    padding: const EdgeInsets.only(left: 8),
                    child: Poulpe(from, size: 28, semanticLabel: from!.label),
                  ),
                if (trailing != null)
                  Padding(
                    padding: const EdgeInsets.only(left: 6),
                    child: trailing,
                  ),
                const SizedBox(width: 12),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Title of a group of rows.
class PoulSection extends StatelessWidget {
  const PoulSection(this.title, {super.key, this.detail, this.trailing});

  final String title;
  final String? detail;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    final c = PoulColors.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(2, 12, 2, 4),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.baseline,
        textBaseline: TextBaseline.alphabetic,
        children: [
          Expanded(
            child: Semantics(
              header: true,
              child: Text(
                title,
                style: PoulText.title(
                  19,
                  weight: FontWeight.w500,
                  color: c.ink,
                ),
              ),
            ),
          ),
          if (detail != null)
            Text(detail!, style: PoulText.body(14, color: c.muted)),
          ?trailing,
        ],
      ),
    );
  }
}

/// Settings that go together: a title, then a card around the tiles.
class PoulGroup extends StatelessWidget {
  const PoulGroup({super.key, this.title, required this.children});

  final String? title;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(horizontal: 14),
    child: FlyColumn(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (title case final title?) PoulSection(title),
        PoulCard(
          padding: const EdgeInsets.symmetric(vertical: 4),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: children,
          ),
        ),
      ],
    ),
  );
}

/// White card with a border and, if wanted, a title.
class PoulCard extends StatelessWidget {
  const PoulCard({
    super.key,
    this.title,
    this.trailing,
    required this.child,
    this.subject,
    this.padding = const EdgeInsets.all(16),
    this.onTap,
  });

  final String? title;
  final Widget? trailing;
  final Widget child;

  /// Tints and borders the card, for a figure or a highlight.
  final Color? subject;
  final EdgeInsetsGeometry padding;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final c = PoulColors.of(context);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Material(
        color: subject == null ? c.background : c.tint(subject!),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(22),
          side: BorderSide(color: subject ?? c.line, width: 2),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: Padding(
            padding: padding,
            child: title == null
                ? child
                : Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Expanded(
                            child: Text(
                              title!,
                              style: PoulText.title(
                                19,
                                weight: FontWeight.w500,
                                color: c.ink,
                              ),
                            ),
                          ),
                          ?trailing,
                        ],
                      ),
                      const SizedBox(height: 10),
                      child,
                    ],
                  ),
          ),
        ),
      ),
    );
  }
}

/// How far along: thick and round.
class PoulBar extends StatelessWidget {
  const PoulBar(
    this.value, {
    super.key,
    this.color = PoulColors.blue,
    this.height = 14,
    this.label,
  });

  final double value;
  final Color color;
  final double height;
  final String? label;

  @override
  Widget build(BuildContext context) => Semantics(
    label: label,
    value: '${(value.clamp(0, 1) * 100).round()} %',
    child: ClipRRect(
      borderRadius: BorderRadius.circular(height),
      child: SizedBox(
        height: height,
        child: ColoredBox(
          color: PoulColors.of(context).bar,
          child: Align(
            alignment: AlignmentDirectional.centerStart,
            child: FractionallySizedBox(
              widthFactor: value.clamp(0, 1).toDouble(),
              heightFactor: 1,
              child: DecoratedBox(
                decoration: BoxDecoration(
                  color: color,
                  borderRadius: BorderRadius.circular(height),
                ),
              ),
            ),
          ),
        ),
      ),
    ),
  );
}

/// Nothing to show yet: the octopus says what to do.
class PoulEmpty extends StatelessWidget {
  const PoulEmpty({
    super.key,
    this.app,
    required this.title,
    this.message,
    this.action,
    this.asleep = false,
  });

  final PoulApp? app;
  final String title;
  final String? message;
  final Widget? action;
  final bool asleep;

  @override
  Widget build(BuildContext context) {
    final c = PoulColors.of(context);
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(28),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Poulpe(app, size: 132, asleep: asleep),
            const SizedBox(height: 16),
            Text(
              title,
              textAlign: TextAlign.center,
              style: PoulText.title(24, weight: FontWeight.w700, color: c.ink),
            ),
            if (message != null) ...[
              const SizedBox(height: 8),
              Text(
                message!,
                textAlign: TextAlign.center,
                style: PoulText.body(16, color: c.muted),
              ),
            ],
            if (action != null) ...[const SizedBox(height: 20), action!],
          ],
        ),
      ),
    );
  }
}
