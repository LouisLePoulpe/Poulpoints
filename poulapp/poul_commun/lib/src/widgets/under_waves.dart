import 'package:flutter/material.dart';

import '../theme/waves.dart';

/// Right under a header: starts at the top of its waves, not at their bottom,
/// so that what scrolls is seen between them instead of being cut in a line.
///
/// What scrolls begins with [sliver], or else [inset], so that nothing hides
/// under the waves before it moves. [PoulList] does it all.
class UnderWaves extends StatelessWidget {
  const UnderWaves({super.key, required this.child});

  final Widget child;

  static const inset = EdgeInsets.only(top: WaveBorder.depth);

  /// As high as the waves, and always there: something brought into view, by a
  /// screen reader or the keyboard, stops below them.
  static const Widget sliver = SliverPersistentHeader(
    pinned: true,
    delegate: _Room(),
  );

  @override
  Widget build(BuildContext context) =>
      CustomSingleChildLayout(delegate: const _HigherTop(), child: child);
}

class _Room extends SliverPersistentHeaderDelegate {
  const _Room();

  @override
  double get minExtent => WaveBorder.depth;
  @override
  double get maxExtent => WaveBorder.depth;
  @override
  Widget build(BuildContext context, double shrinkOffset, bool overlaps) =>
      const SizedBox.expand();
  @override
  bool shouldRebuild(_Room oldDelegate) => false;
}

class _HigherTop extends SingleChildLayoutDelegate {
  const _HigherTop();

  @override
  BoxConstraints getConstraintsForChild(BoxConstraints constraints) =>
      BoxConstraints.tight(
        Size(constraints.maxWidth, constraints.maxHeight + WaveBorder.depth),
      );
  @override
  Offset getPositionForChild(Size size, Size childSize) =>
      const Offset(0, -WaveBorder.depth);
  @override
  bool shouldRelayout(_HigherTop oldDelegate) => false;
}

/// The [ListView] of a page whose header has waves. Under a search field or in
/// a sheet, a plain [ListView] does, or [underHeader] when it depends.
class PoulList extends StatelessWidget {
  const PoulList({
    super.key,
    this.padding,
    this.controller,
    this.underHeader = true,
    this.keyboardDismissBehavior,
    required List<Widget> this.children,
  }) : itemCount = null,
       itemBuilder = null;

  const PoulList.builder({
    super.key,
    this.padding,
    this.controller,
    this.underHeader = true,
    this.keyboardDismissBehavior,
    required int this.itemCount,
    required NullableIndexedWidgetBuilder this.itemBuilder,
  }) : children = null;

  final EdgeInsets? padding;
  final ScrollController? controller;
  final bool underHeader;
  final ScrollViewKeyboardDismissBehavior? keyboardDismissBehavior;
  final List<Widget>? children;
  final int? itemCount;
  final NullableIndexedWidgetBuilder? itemBuilder;

  @override
  Widget build(BuildContext context) {
    final list = children != null
        ? SliverList.list(children: children!)
        : SliverList.builder(itemCount: itemCount, itemBuilder: itemBuilder!);
    final scroll = CustomScrollView(
      controller: controller,
      keyboardDismissBehavior: keyboardDismissBehavior,
      semanticChildCount: children?.length ?? itemCount,
      slivers: [
        if (underHeader) UnderWaves.sliver,
        SliverPadding(
          // Without a padding, a [ListView] keeps clear of the system bars.
          padding:
              padding ??
              EdgeInsets.only(bottom: MediaQuery.paddingOf(context).bottom),
          sliver: list,
        ),
      ],
    );
    return underHeader ? UnderWaves(child: scroll) : scroll;
  }
}
