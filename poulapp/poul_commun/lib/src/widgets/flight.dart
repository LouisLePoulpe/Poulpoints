import 'dart:math';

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
      scrollCacheExtent: flies ? _reach : null,
      slivers: slivers,
    );
    return flies ? _Deck(child: scroll) : scroll;
  }
}

/// Scrolled fast, a row is far above the line before its flight is over: the
/// list must not take it apart meanwhile.
const _reach = ScrollCacheExtent.pixels(_far);
const _far = 720.0;

/// The [ListView] of a page: each of its [children] flies by itself.
///
/// Several cards made by one child: put them in a [FlyColumn]. A field that
/// stays above the list goes before it in a [PoulAbove].
class PoulList extends StatelessWidget {
  const PoulList({
    super.key,
    this.padding,
    this.maxWidth,
    this.controller,
    this.keyboardDismissBehavior,
    required List<Widget> this.children,
  }) : itemCount = null,
       itemBuilder = null;

  const PoulList.builder({
    super.key,
    this.padding,
    this.maxWidth,
    this.controller,
    this.keyboardDismissBehavior,
    required int this.itemCount,
    required NullableIndexedWidgetBuilder this.itemBuilder,
  }) : children = null;

  final EdgeInsets? padding;

  /// On a wide screen, a column in the middle rather than long buttons.
  final double? maxWidth;
  final ScrollController? controller;
  final ScrollViewKeyboardDismissBehavior? keyboardDismissBehavior;
  final List<Widget>? children;
  final int? itemCount;
  final NullableIndexedWidgetBuilder? itemBuilder;

  @override
  Widget build(BuildContext context) {
    // Without a padding, a [ListView] keeps clear of the system bars.
    final around =
        padding ??
        EdgeInsets.only(bottom: MediaQuery.paddingOf(context).bottom);
    return PoulScroll(
      controller: controller,
      keyboardDismissBehavior: keyboardDismissBehavior,
      semanticChildCount: children?.length ?? itemCount,
      slivers: [
        SliverLayoutBuilder(
          builder: (context, constraints) => SliverPadding(
            padding:
                around +
                EdgeInsets.symmetric(
                  horizontal: maxWidth == null
                      ? 0
                      : max(0, (constraints.crossAxisExtent - maxWidth!) / 2),
                ),
            sliver: children != null
                ? SliverList.list(
                    children: [
                      for (final (index, child) in children!.indexed)
                        Fly.item(index, child),
                    ],
                  )
                : SliverList.builder(
                    itemCount: itemCount,
                    itemBuilder: (context, index) =>
                        switch (itemBuilder!(context, index)) {
                          final child? => Fly.item(index, child),
                          null => null,
                        },
                  ),
          ),
        ),
      ],
    );
  }
}

/// The [ReorderableListView] of a page: a long press picks a row up. Each of
/// the [children] needs a key.
class PoulReorderList extends StatelessWidget {
  const PoulReorderList({
    super.key,
    this.header,
    required this.onReorderItem,
    required this.children,
  });

  final Widget? header;
  final ReorderCallback onReorderItem;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final flies = PoulScaffold.hasSky(context);
    final list = ReorderableListView(
      header: switch (header) {
        final header? => Fly(child: header),
        null => null,
      },
      scrollCacheExtent: flies ? _reach : null,
      onReorderItem: onReorderItem,
      children: [
        for (final (index, child) in children.indexed)
          Fly.item(
            index,
            // What a row paints on its background flies with it.
            Material(type: MaterialType.transparency, child: child),
            key: child.key,
          ),
      ],
    );
    return flies ? _Deck(child: list) : list;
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

/// Around a scroll view. It paints what is in the air, over the list and out of
/// it: the list itself stays what it is, and ends at the line.
class _Deck extends StatelessWidget {
  const _Deck({required this.child});
  final Widget child;

  static bool around(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<_OnDeck>() != null;

  @override
  Widget build(BuildContext context) => _OnDeck(child: _DeckBox(child: child));
}

class _OnDeck extends InheritedWidget {
  const _OnDeck({required super.child});
  @override
  bool updateShouldNotify(_OnDeck oldWidget) => false;
}

class _DeckBox extends SingleChildRenderObjectWidget {
  const _DeckBox({required super.child});
  @override
  _RenderDeck createRenderObject(BuildContext context) => _RenderDeck();
}

class _RenderDeck extends RenderProxyBox {
  final _inTheAir = <_RenderFlight>{};

  void add(_RenderFlight flight) {
    if (_inTheAir.add(flight)) markNeedsPaint();
  }

  void remove(_RenderFlight flight) {
    if (_inTheAir.remove(flight)) markNeedsPaint();
  }

  // A flight paints itself again at each frame, not the whole page.
  @override
  bool get isRepaintBoundary => true;

  @override
  void paint(PaintingContext context, Offset offset) {
    super.paint(context, offset);
    if (_inTheAir.isEmpty) return;
    context.pushClipRect(
      true,
      offset,
      // Up to the top of the screen, but not over what is beside.
      Rect.fromLTRB(0, -_far, size.width, size.height),
      (context, offset) {
        for (final flight in _inTheAir) {
          final place = flight.getTransformTo(this);
          // Kept by the list, although it is nowhere.
          if (place.storage[0] == 0) continue;
          flight.paintInTheAir(
            context,
            offset + MatrixUtils.transformPoint(place, Offset.zero),
          );
        }
      },
    );
  }
}

/// Takes off as a whole when it is scrolled over the line, lands when it comes
/// back: what a screen reader goes to is brought back below the line. Android
/// does not tell a screen reader from an automatic clicker or an app blocker
/// ([MediaQueryData.accessibleNavigation]), so nothing depends on it. Does nothing out of a [PoulScroll] under a header.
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
  bool _up = false, _calm = false, _waiting = false, _placed = false;

  /// A screen reader went to something in it: it stays as long as it is there.
  bool _asked = false;
  void _show() {
    _asked = true;
    _look();
  }

  /// What remains of a high card when it goes: enough to have read it.
  static const _left = 120.0;
  static double _edge(double height) =>
      max(min(height * .35, 20), height - _left);

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _calm = MediaQuery.disableAnimationsOf(context);
    _flight
      ..duration = Duration(milliseconds: _calm ? 120 : 380)
      ..reverseDuration = Duration(milliseconds: _calm ? 120 : 430);
    final position = _Deck.around(context)
        ? Scrollable.maybeOf(context)?.position
        : null;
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

  void _look({bool later = false}) {
    final box = context.findRenderObject() as _RenderFlight?;
    if (box == null || !box.attached || !box.hasSize) return;
    final past = _inner > 0 ? 0.0 : _past(box);
    if (past == null) {
      // The list may take it back in this very frame.
      if (!later) _lookLater();
      return;
    }
    final height = box.size.height;
    if (_asked && (past <= 0 || past >= height)) {
      _asked = false;
      if (past > 0) {
        // Out of sight, as in any page: nothing to see leaving.
        _up = box.up = true;
        box.past = past;
        _flight.value = 1;
        return;
      }
    }
    // A little margin, so that a finger that trembles does not play with it.
    final edge = _edge(height) - (_up ? 6 : 0);
    final up = past > edge && !_asked && !_inUse;
    if (!_placed) {
      _placed = true;
      box.start(past);
      _flight.value = up ? 1 : 0;
    } else {
      if (up && !_up) box.leave(past, _edge(height));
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
            onFirstPaint: _look,
            onAsked: _show,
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
    required this.onAsked,
    super.child,
  });

  final AnimationController flight;
  final bool toLeft, calm;
  final VoidCallback onFirstPaint, onAsked;

  @override
  _RenderFlight createRenderObject(BuildContext context) =>
      _RenderFlight(flight, onFirstPaint, onAsked)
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
  _RenderFlight(this._flight, this._onFirstPaint, this._onAsked);

  final AnimationController _flight;
  VoidCallback? _onFirstPaint;
  final VoidCallback _onAsked;
  bool toLeft = false, calm = false, up = false;

  double past = 0;

  /// Where it was when it left. In the air it no longer follows the page: at
  /// any speed, it takes off from the line.
  double _from = 0;
  bool _fast = false;
  void leave(double past, double edge) {
    _from = min(past, edge + 24);
    _fast = past - this.past > 3;
  }

  /// The first place may be found while painting: nothing to paint again.
  void start(double past) => this.past = past;

  _RenderDeck? _deck;
  bool get _flying => _flight.value > 0 && _flight.value < 1;
  void _move() {
    if (_onFirstPaint != null) return;
    if (_flying && _deck != null) return _deck!.markNeedsPaint();
    if (_flying) {
      RenderObject? o = parent;
      while (o != null && o is! _RenderDeck) {
        o = o.parent;
      }
      _deck = (o as _RenderDeck?)?..add(this);
    } else {
      _deck?.remove(this);
      _deck = null;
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
    _deck?.remove(this);
    _deck = null;
    super.detach();
  }

  // It crouches, then shoots off; on landing it bounces once.
  static const _off = <_Pose>[
    (at: 0, x: 0, y: 0, turn: 0, wide: 1, high: 1, opacity: 1),
    (at: .22, x: 0, y: 5, turn: 0, wide: 1.03, high: .93, opacity: 1),
    (at: .5, x: 12, y: -65, turn: 5, wide: .82, high: .76, opacity: .55),
    (at: 1, x: 34, y: -190, turn: 14, wide: .45, high: .45, opacity: 0),
  ];
  // Scrolled faster, there is no time to crouch: the next ones are coming.
  static const _shoot = <_Pose>[
    (at: 0, x: 0, y: 0, turn: 0, wide: 1, high: 1, opacity: 1),
    (at: .3, x: 12, y: -40, turn: 7, wide: .82, high: .78, opacity: .7),
    (at: .6, x: 22, y: -98, turn: 11, wide: .64, high: .62, opacity: .4),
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

  @override
  void paint(PaintingContext context, Offset offset) {
    if (_onFirstPaint case final first?) {
      first();
      _onFirstPaint = null;
    }
    if (_deck == null && _flight.value < 1) super.paint(context, offset);
  }

  void paintInTheAir(PaintingContext context, Offset offset) {
    final t = _flight.value;
    // Its upper part had already gone under the header.
    final top = max(calm ? past : min(past, size.height - _piece), 0.0);
    final center = Offset(size.width / 2, (top + size.height) / 2);
    final side = toLeft ? -1 : 1;
    final (move, opacity) = calm
        ? (Matrix4.identity(), 1 - t)
        : up && _fast
        ? _pose(_shoot, t, center, side)
        : up
        ? _pose(_off, Curves.easeIn.transform(t), center, side)
        : _pose(_down, Curves.easeOut.transform(1 - t), center, side);
    // Gone before the list takes it apart.
    final fade = (_far - 20 - (past - size.height)) / 100;
    final still = up && !calm ? max(past - _from, 0.0) : 0.0;
    context.pushOpacity(
      offset + Offset(0, still),
      (opacity.clamp(0, 1) * fade.clamp(0, 1) * 255).round(),
      (context, offset) => context.pushTransform(
        true,
        offset,
        move,
        (context, offset) => top == 0
            ? super.paint(context, offset)
            : context.pushClipRect(
                true,
                offset,
                Rect.fromLTRB(-40, top, size.width + 40, size.height + 40),
                super.paint,
              ),
      ),
    );
  }

  @override
  void showOnScreen({
    RenderObject? descendant,
    Rect? rect,
    Duration duration = Duration.zero,
    Curve curve = Curves.ease,
  }) {
    super.showOnScreen(
      descendant: descendant,
      rect: rect,
      duration: duration,
      curve: curve,
    );
    _onAsked();
  }

  @override
  bool hitTest(BoxHitTestResult result, {required Offset position}) =>
      !up && super.hitTest(result, position: position);
}
