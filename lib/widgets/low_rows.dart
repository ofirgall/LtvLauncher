import 'dart:math' as math;

import 'package:flutter/material.dart';

/// Where the selected row rests in the low layout: its top at about half the screen's height.
const double lowRowAlignment = 0.6;

/// Space above the first row, so it starts where [centerSelected] would put it.
double lowRowTopPadding(double listHeight, double firstRowHeight) =>
    (lowRowAlignment * (listHeight - firstRowHeight) - _titleHeight).clamp(8, double.infinity).toDouble();

// The row's title, with the padding around it.
const double _titleHeight = 44;

/// Like [Scrollable.ensureVisible], but with a separate vertical position.
void centerSelected(BuildContext context, {required double vertical, required Curve curve, required Duration duration}) {
  BuildContext? target = context;
  while (target != null) {
    final scrollable = Scrollable.maybeOf(target);
    final box = target.findRenderObject();
    if (scrollable == null || box == null) return;
    final isVertical = axisDirectionToAxis(scrollable.axisDirection) == Axis.vertical;
    scrollable.position.ensureVisible(box, alignment: isVertical ? vertical : 0.5, curve: curve, duration: duration);
    target = scrollable.context;
  }
}

/// Makes a row see-through unless it's the selected one, and hides rows scrolled past.
/// The row that was last selected stays bright while the focus is in the status bar.
///
/// The tiles and titles draw themselves see-through with [RowInk] and [RowFade]. Fading the
/// whole row at once looks the same, but took 150 MB of graphics memory on a Chromecast.
class DimmedRow extends StatefulWidget {
  final ValueNotifier<int> selected;
  final int index;
  final double opacity;
  final Widget child;

  const DimmedRow({super.key, required this.selected, required this.index, required this.opacity, required this.child});

  @override
  State<DimmedRow> createState() => _DimmedRowState();
}

class _DimmedRowState extends State<DimmedRow> with SingleTickerProviderStateMixin {
  late final AnimationController _opacity =
      AnimationController(vsync: this, duration: const Duration(milliseconds: 200), value: _target);

  double get _target => widget.selected.value == widget.index ? 1 : widget.opacity;

  @override
  void initState() {
    super.initState();
    widget.selected.addListener(_update);
  }

  @override
  void didUpdateWidget(DimmedRow old) {
    super.didUpdateWidget(old);
    if (old.index != widget.index || old.opacity != widget.opacity) _update();
  }

  void _update() => _opacity.animateTo(_target);

  @override
  void dispose() {
    widget.selected.removeListener(_update);
    _opacity.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Focus(
        canRequestFocus: false,
        skipTraversal: true,
        onFocusChange: (focused) {
          if (focused) widget.selected.value = widget.index;
        },
        child: ValueListenableBuilder<int>(
          valueListenable: widget.selected,
          // Rows further up would be cut off behind the clock. Fully on or off needs no extra buffer.
          builder: (_, current, child) => Opacity(opacity: widget.index < current - 1 ? 0 : 1, child: child),
          child: RowOpacity(opacity: _opacity, child: widget.child),
        ),
      );
}

/// Tells the tiles and titles in a row how see-through to draw themselves.
class RowOpacity extends InheritedWidget {
  final Animation<double> opacity;

  const RowOpacity({super.key, required this.opacity, required super.child});

  /// Null when rows aren't dimmed.
  static Animation<double>? of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<RowOpacity>()?.opacity;

  @override
  bool updateShouldNotify(RowOpacity old) => old.opacity != opacity;
}

/// Like [Ink.image], and with the row's opacity when it's in a [DimmedRow].
class RowInk extends StatelessWidget {
  final ImageProvider image;
  final BoxFit? fit;
  final double? height;
  final ImageErrorListener? onImageError;

  /// Draws the tile's dark background too, for images with see-through parts.
  final bool background;

  const RowInk({super.key, required this.image, this.fit, this.height, this.onImageError, this.background = false});

  @override
  Widget build(BuildContext context) {
    final opacity = RowOpacity.of(context);
    if (opacity == null) return Ink.image(image: image, fit: fit, height: height, onImageError: onImageError);
    return AnimatedBuilder(
      animation: opacity,
      builder: (context, _) => Ink(
        height: height,
        decoration: BoxDecoration(
          // Nearly gone in a dimmed row, or the photo wouldn't show through the image.
          color: background ? Theme.of(context).canvasColor.withOpacity(math.pow(opacity.value, 4).toDouble()) : null,
          image: DecorationImage(image: image, fit: fit, opacity: opacity.value, onError: onImageError),
        ),
      ),
    );
  }
}

/// Fades something small, such as a title, with its row.
class RowFade extends StatelessWidget {
  final Widget child;

  const RowFade({super.key, required this.child});

  @override
  Widget build(BuildContext context) {
    final opacity = RowOpacity.of(context);
    return opacity == null ? child : FadeTransition(opacity: opacity, child: child);
  }
}
