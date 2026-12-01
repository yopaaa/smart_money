import 'package:flutter/material.dart';

/// Wraps a screen body to detect horizontal swipe gestures between tabs without
/// conflicting with vertical scrolling or child tap targets.
///
/// - [onSwipeLeft]: triggered when dragging finger left-to-right (moving to the page on the left)
/// - [onSwipeRight]: triggered when dragging finger right-to-left (moving to the page on the right)
class HorizontalSwipeWrapper extends StatefulWidget {
  final Widget child;
  final VoidCallback? onSwipeLeft;
  final VoidCallback? onSwipeRight;
  final double distanceThreshold;
  final double velocityThreshold;

  const HorizontalSwipeWrapper({
    super.key,
    required this.child,
    this.onSwipeLeft,
    this.onSwipeRight,
    this.distanceThreshold = 60.0,
    this.velocityThreshold = 250.0,
  });

  @override
  State<HorizontalSwipeWrapper> createState() => _HorizontalSwipeWrapperState();
}

class _HorizontalSwipeWrapperState extends State<HorizontalSwipeWrapper> {
  double _dragDeltaX = 0.0;

  @override
  Widget build(BuildContext context) {
    if (widget.onSwipeLeft == null && widget.onSwipeRight == null) {
      return widget.child;
    }

    return GestureDetector(
      behavior: HitTestBehavior.translucent,
      onHorizontalDragStart: (_) => _dragDeltaX = 0.0,
      onHorizontalDragUpdate: (details) => _dragDeltaX += details.delta.dx,
      onHorizontalDragCancel: () => _dragDeltaX = 0.0,
      onHorizontalDragEnd: (details) {
        final velocity = details.primaryVelocity ?? 0.0;
        final delta = _dragDeltaX;
        _dragDeltaX = 0.0;

        if (velocity > widget.velocityThreshold ||
            delta > widget.distanceThreshold) {
          widget.onSwipeLeft?.call();
        } else if (velocity < -widget.velocityThreshold ||
            delta < -widget.distanceThreshold) {
          widget.onSwipeRight?.call();
        }
      },
      child: widget.child,
    );
  }
}
