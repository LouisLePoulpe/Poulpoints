import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';

import '../theme/poul_theme.dart';

/// A page with a header: a line under a sky. What scrolls up to the line takes
/// off into the sky, behind the title, and lands when it comes back.
///
/// The sky is painted under the page, and the header over it, see-through:
/// that is what lets things fly between the two. The page scrolls in a
/// [PoulList] or a [PoulScroll].
class PoulScaffold extends StatelessWidget {
  const PoulScaffold({
    super.key,
    required this.appBar,
    required this.body,
    this.floatingActionButton,
    this.bottomNavigationBar,
    this.resizeToAvoidBottomInset,
  });

  final PreferredSizeWidget appBar;
  final Widget body;
  final Widget? floatingActionButton, bottomNavigationBar;
  final bool? resizeToAvoidBottomInset;

  /// Whether the sky is painted under this part of a page.
  static bool hasSky(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<_Sky>() != null;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Scaffold(
      resizeToAvoidBottomInset: resizeToAvoidBottomInset,
      floatingActionButton: floatingActionButton,
      bottomNavigationBar: bottomNavigationBar,
      appBar: PreferredSize(
        preferredSize: appBar.preferredSize,
        child: Theme(
          data: theme.copyWith(
            appBarTheme: theme.appBarTheme.copyWith(
              backgroundColor: Colors.transparent,
            ),
          ),
          child: _Sky(child: appBar),
        ),
      ),
      body: CustomPaint(
        painter: _SkyPainter(
          PoulColors.of(context).header,
          Size(
            MediaQuery.sizeOf(context).width,
            // Not its [preferredSize]: the theme has its own height.
            AppBar.preferredHeightFor(context, appBar.preferredSize) +
                MediaQuery.paddingOf(context).top,
          ),
        ),
        child: _Sky(child: body),
      ),
    );
  }
}

class _Sky extends InheritedWidget {
  const _Sky({required super.child});
  @override
  bool updateShouldNotify(_Sky oldWidget) => false;
}

class _SkyPainter extends CustomPainter {
  const _SkyPainter(this.color, this.header);
  final Color color;
  final Size header;

  @override
  void paint(Canvas canvas, Size size) => canvas.drawRect(
    Offset(0, -header.height) & header,
    Paint()..color = color,
  );
  @override
  bool shouldRepaint(_SkyPainter old) =>
      old.color != color || old.header != header;
}

/// What scrolls under the header of a [PoulScaffold]; elsewhere, in a sheet or
/// a dialog, a plain scroll view. Its [slivers] fly when they are in a [Fly].
class PoulScroll extends StatelessWidget {
  const PoulScroll({
    super.key,
    required this.slivers,
    this.controller,
    this.keyboardDismissBehavior,
    this.semanticChildCount,
  });

  final List<Widget> slivers;
  final ScrollController? controller;
  final ScrollViewKeyboardDismissBehavior? keyboardDismissBehavior;
  final int? semanticChildCount;

  @override
  Widget build(BuildContext context) {
    final flies = PoulScaffold.hasSky(context);
    final scroll = CustomScrollView(
      controller: controller,
      keyboardDismissBehavior: keyboardDismissBehavior,
      semanticChildCount: semanticChildCount,
      slivers: [
        // Always there: something brought into view, by a screen reader or the
        // keyboard, stops at the line.
        if (flies)
          const SliverPersistentHeader(pinned: true, delegate: _Room()),
        ...slivers,
      ],
    );
    if (!flies) return scroll;
    return _Deck(
      child: CustomSingleChildLayout(
        delegate: const _Higher(),
        child: ScrollConfiguration(
          // Stretched, the page would come out over the line.
          behavior: ScrollConfiguration.of(context).copyWith(overscroll: false),
          child: _hasScrollBar
              ? MediaQuery(
                  data: MediaQuery.of(context).copyWith(
                    padding:
                        MediaQuery.paddingOf(context) +
                        const EdgeInsets.only(top: _Room.height),
                  ),
                  child: scroll,
                )
              : scroll,
        ),
      ),
    );
  }
}

bool get _hasScrollBar => switch (defaultTargetPlatform) {
  TargetPlatform.linux ||
  TargetPlatform.macOS ||
  TargetPlatform.windows => true,
  _ => false,
};

/// The list goes on above the line: what flies there is still painted.
class _Room extends SliverPersistentHeaderDelegate {
  const _Room();
  static const height = 220.0;

  @override
  double get minExtent => height;
  @override
  double get maxExtent => height;
  @override
  Widget build(BuildContext context, double shrinkOffset, bool overlaps) =>
      const SizedBox.expand();
  @override
  bool shouldRebuild(_Room oldDelegate) => false;
}

class _Higher extends SingleChildLayoutDelegate {
  const _Higher();

  @override
  BoxConstraints getConstraintsForChild(BoxConstraints constraints) =>
      BoxConstraints.tight(
        Size(constraints.maxWidth, constraints.maxHeight + _Room.height),
      );
  @override
  Offset getPositionForChild(Size size, Size childSize) =>
      const Offset(0, -_Room.height);
  @override
  bool shouldRelayout(_Higher oldDelegate) => false;
}

/// The [ListView] of a page: each of its [children] flies by itself.
///
/// Several cards made by one child: put them in a [FlyColumn]. A field that
/// stays above the list goes before it in a [PoulAbove].
class PoulList extends StatelessWidget {
  const PoulList({
    super.key,
    this.padding,
    this.controller,
    this.keyboardDismissBehavior,
    required List<Widget> this.children,
  }) : itemCount = null,
       itemBuilder = null;

  const PoulList.builder({
    super.key,
    this.padding,
    this.controller,
    this.keyboardDismissBehavior,
    required int this.itemCount,
    required NullableIndexedWidgetBuilder this.itemBuilder,
  }) : children = null;

  final EdgeInsets? padding;
  final ScrollController? controller;
  final ScrollViewKeyboardDismissBehavior? keyboardDismissBehavior;
  final List<Widget>? children;
  final int? itemCount;
  final NullableIndexedWidgetBuilder? itemBuilder;

  @override
  Widget build(BuildContext context) {
    Widget item(int index, Widget child) => Fly.item(
      index,
      // The room left for the scroll bar is not for what is in the list.
      _hasScrollBar
          ? MediaQuery(data: MediaQuery.of(context), child: child)
          : child,
      key: child.key,
    );
    return PoulScroll(
      controller: controller,
      keyboardDismissBehavior: keyboardDismissBehavior,
      semanticChildCount: children?.length ?? itemCount,
      slivers: [
        SliverPadding(
          // Without a padding, a [ListView] keeps clear of the system bars.
          padding:
              padding ??
              EdgeInsets.only(bottom: MediaQuery.paddingOf(context).bottom),
          sliver: children != null
              ? SliverList.list(
                  children: [
                    for (final (index, child) in children!.indexed)
                      item(index, child),
                  ],
                )
              : SliverList.builder(
                  itemCount: itemCount,
                  itemBuilder: (context, index) =>
                      switch (itemBuilder!(context, index)) {
                        final child? => item(index, child),
                        null => null,
                      },
                ),
        ),
      ],
    );
  }
}

/// Things that stay [above] a list, such as a search field: what flies away
/// from the list passes behind them.
class PoulAbove extends StatelessWidget {
  const PoulAbove({super.key, required this.above, required this.child});

  final List<Widget> above;
  final Widget child;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    // From the bottom up, so that the list is painted first.
    verticalDirection: VerticalDirection.up,
    children: [
      Expanded(child: child),
      ...above.reversed,
    ],
  );
}

/// A child of a [PoulList] made of several things, each flying by itself.
class FlyColumn extends StatelessWidget {
  const FlyColumn({
    super.key,
    required this.children,
    this.crossAxisAlignment = CrossAxisAlignment.start,
  });

  final List<Widget> children;
  final CrossAxisAlignment crossAxisAlignment;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: crossAxisAlignment,
    mainAxisSize: MainAxisSize.min,
    children: [
      for (final (index, child) in children.indexed) Fly.item(index, child),
    ],
  );
}

class _Deck extends InheritedWidget {
  const _Deck({required super.child});
  @override
  bool updateShouldNotify(_Deck oldWidget) => false;
}

/// Takes off as a whole when it is scrolled over the line, lands when it comes
/// back. Does nothing out of a [PoulScroll] under a header.
class Fly extends StatefulWidget {
  const Fly({super.key, this.toLeft = false, required this.child});

  Fly.item(int index, Widget child, {Key? key})
    : this(
        key: switch (key ?? child.key) {
          final key? => ValueKey(key),
          null => null,
        },
        toLeft: index.isEven,
        child: child,
      );

  final bool toLeft;
  final Widget child;

  @override
  State<Fly> createState() => _FlyState();
}

class _Outer extends InheritedWidget {
  const _Outer(this.state, {required super.child});
  final _FlyState state;
  @override
  bool updateShouldNotify(_Outer oldWidget) => false;
}

class _FlyState extends State<Fly> with SingleTickerProviderStateMixin {
  /// From the ground, 0, to out of sight, 1.
  late final _flight = AnimationController(vsync: this);
  ScrollPosition? _position;
  _FlyState? _outer;

  /// Others fly in this one: it stays, they go one by one.
  int _inner = 0;
  bool _up = false, _calm = false, _waiting = false;

  /// A screen reader goes through the page: nothing leaves.
  bool _read = false;

  /// What remains of a high card when it goes: enough to have read it.
  static const _left = 120.0;
  static double _edge(double height) =>
      max(min(height * .35, 20), height - _left);

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _calm = MediaQuery.disableAnimationsOf(context);
    _read = MediaQuery.accessibleNavigationOf(context);
    _flight
      ..duration = Duration(milliseconds: _calm ? 120 : 380)
      ..reverseDuration = Duration(milliseconds: _calm ? 120 : 430);
    final flies = context.dependOnInheritedWidgetOfExactType<_Deck>() != null;
    final position = flies ? Scrollable.maybeOf(context)?.position : null;
    if (position != _position) {
      _position?.removeListener(_look);
      _position = position?..addListener(_look);
    }
    final outer = context.getInheritedWidgetOfExactType<_Outer>()?.state;
    if (outer != _outer) {
      _outer?._inner--;
      _outer = outer;
      _outer?._inner++;
    }
  }

  @override
  void didUpdateWidget(Fly oldWidget) {
    super.didUpdateWidget(oldWidget);
    // Its height may have changed.
    _lookLater();
  }

  /// Once the page is laid out again.
  void _lookLater() {
    if (_position == null || _waiting) return;
    _waiting = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _waiting = false;
      if (mounted) _look(later: true);
    });
  }

  @override
  void dispose() {
    _position?.removeListener(_look);
    _outer?._inner--;
    _flight.dispose();
    super.dispose();
  }

  /// How much of it is over the line, or null while it is not in the list.
  double? _past(RenderBox box) {
    for (RenderObject? o = box; o != null; o = o.parent) {
      // Kept by the list although it is far away.
      if (o.parentData case final SliverMultiBoxAdaptorParentData data) {
        if (data.keptAlive || data.layoutOffset == null) return null;
        break;
      }
    }
    final viewport = RenderAbstractViewport.maybeOf(box);
    return viewport == null
        ? null
        : _position!.pixels - viewport.getOffsetToReveal(box, 0).offset;
  }

  /// One writes in it, or the keyboard has come to it.
  bool get _inUse {
    final focused = FocusManager.instance.primaryFocus?.context;
    if (focused == null) return false;
    var here = false;
    focused.visitAncestorElements((e) => !(here = e == context));
    return here;
  }

  void _look({bool first = false, bool later = false}) {
    final box = context.findRenderObject() as _RenderFlight?;
    if (box == null || !box.attached || !box.hasSize) return;
    final past = _inner > 0 ? 0.0 : _past(box);
    if (past == null) {
      // The list may take it back in this very frame.
      if (!later) _lookLater();
      return;
    }
    final height = box.size.height;
    // A little margin, so that a finger that trembles does not play with it.
    final edge = _edge(height) - (_up ? 6 : 0);
    final up = past > edge && !_read && !_inUse;
    if (first) {
      box.start(past);
      _flight.value = up ? 1 : 0;
    } else {
      box.past = past;
      if (up != _up) up ? _flight.forward() : _flight.reverse();
    }
    _up = up;
    box.up = up;
  }

  @override
  Widget build(BuildContext context) => _position == null
      ? widget.child
      : _Outer(
          this,
          child: _Flight(
            flight: _flight,
            toLeft: widget.toLeft,
            calm: _calm,
            onFirstPaint: () => _look(first: true),
            child: widget.child,
          ),
        );
}

class _Flight extends SingleChildRenderObjectWidget {
  const _Flight({
    required this.flight,
    required this.toLeft,
    required this.calm,
    required this.onFirstPaint,
    super.child,
  });

  final AnimationController flight;
  final bool toLeft, calm;
  final VoidCallback onFirstPaint;

  @override
  _RenderFlight createRenderObject(BuildContext context) =>
      _RenderFlight(flight, onFirstPaint)
        ..toLeft = toLeft
        ..calm = calm;
  @override
  void updateRenderObject(BuildContext context, _RenderFlight renderObject) =>
      renderObject
        ..toLeft = toLeft
        ..calm = calm;
}

/// Where something is in its flight: moved, turned, squeezed, faded.
typedef _Pose = ({
  double at,
  double x,
  double y,
  double turn,
  double wide,
  double high,
  double opacity,
});

class _RenderFlight extends RenderProxyBox {
  _RenderFlight(this._flight, this._onFirstPaint);

  final AnimationController _flight;
  VoidCallback? _onFirstPaint;
  bool toLeft = false, calm = false, up = false;

  double _past = 0;
  set past(double value) {
    if (value == _past) return;
    final cut = max(value, 0.0) != max(_past, 0.0);
    _past = value;
    if (cut && _flight.isDismissed) markNeedsPaint();
  }

  /// The first place, found while painting: nothing to paint again.
  void start(double past) => _past = past;

  bool _flying = false;
  void _move() {
    if (_onFirstPaint != null) return;
    final flying = _flight.value > 0 && _flight.value < 1;
    if (flying != _flying) {
      _flying = flying;
      markNeedsCompositingBitsUpdate();
    }
    markNeedsPaint();
  }

  @override
  void attach(PipelineOwner owner) {
    super.attach(owner);
    _flight.addListener(_move);
  }

  @override
  void detach() {
    _flight.removeListener(_move);
    super.detach();
  }

  @override
  bool get alwaysNeedsCompositing => _flying;

  // It crouches, then shoots off; on landing it bounces once.
  static const _off = <_Pose>[
    (at: 0, x: 0, y: 0, turn: 0, wide: 1, high: 1, opacity: 1),
    (at: .22, x: 0, y: 5, turn: 0, wide: 1.03, high: .93, opacity: 1),
    (at: .5, x: 12, y: -65, turn: 5, wide: .82, high: .76, opacity: .55),
    (at: 1, x: 34, y: -190, turn: 14, wide: .45, high: .45, opacity: 0),
  ];
  static const _down = <_Pose>[
    (at: 0, x: 34, y: -190, turn: 14, wide: .45, high: .45, opacity: 0),
    (at: .4, x: 14, y: -75, turn: 6, wide: .79, high: .73, opacity: .55),
    (at: .68, x: 0, y: 5, turn: 0, wide: 1.03, high: .93, opacity: 1),
    (at: .84, x: 0, y: -4, turn: 0, wide: .99, high: 1.03, opacity: 1),
    (at: 1, x: 0, y: 0, turn: 0, wide: 1, high: 1, opacity: 1),
  ];

  /// Of a high card, only the end flies: the rest had already gone.
  static const _piece = 140.0;

  static (Matrix4, double) _pose(
    List<_Pose> way,
    double t,
    Offset center,
    int side,
  ) {
    final next = way.indexWhere((p) => p.at >= t).clamp(1, way.length - 1);
    final a = way[next - 1], b = way[next];
    final k = ((t - a.at) / (b.at - a.at)).clamp(0.0, 1.0);
    double mix(double from, double to) => from + (to - from) * k;
    final Offset(dx: x, dy: y) = center;
    return (
      Matrix4.translationValues(x + side * mix(a.x, b.x), y + mix(a.y, b.y), 0)
        ..rotateZ(side * mix(a.turn, b.turn) * pi / 180)
        ..scaleByDouble(mix(a.wide, b.wide), mix(a.high, b.high), 1, 1)
        ..translateByDouble(-x, -y, 0, 1),
      mix(a.opacity, b.opacity),
    );
  }

  /// It ends at [top], the line when it is on the ground.
  void _paintFrom(double top, PaintingContext context, Offset offset) {
    if (top <= 0) return super.paint(context, offset);
    context.pushClipRect(
      needsCompositing,
      offset,
      Rect.fromLTRB(-40, top, size.width + 40, size.height + 40),
      super.paint,
    );
  }

  @override
  void paint(PaintingContext context, Offset offset) {
    if (_onFirstPaint case final first?) {
      first();
      _onFirstPaint = null;
    }
    final t = _flight.value;
    if (t == 1) return;
    if (t == 0 || !_flying) return _paintFrom(_past, context, offset);
    final top = calm ? _past : min(_past, size.height - _piece);
    final center = Offset(size.width / 2, (max(top, 0) + size.height) / 2);
    final side = toLeft ? -1 : 1;
    final (move, opacity) = calm
        ? (Matrix4.identity(), 1 - t)
        : up
        ? _pose(_off, Curves.easeIn.transform(t), center, side)
        : _pose(_down, Curves.easeOut.transform(1 - t), center, side);
    // Scrolled fast, it goes up with the page: the title stays readable.
    final fade = 1 - (_past - _FlyState._edge(size.height) - 20) / 100;
    context.pushOpacity(
      offset,
      (opacity.clamp(0, 1) * fade.clamp(0, 1) * 255).round(),
      (context, offset) => context.pushTransform(
        needsCompositing,
        offset,
        move,
        (context, offset) => _paintFrom(top, context, offset),
      ),
    );
  }

  @override
  bool hitTest(BoxHitTestResult result, {required Offset position}) =>
      !up && position.dy >= _past && super.hitTest(result, position: position);
}
