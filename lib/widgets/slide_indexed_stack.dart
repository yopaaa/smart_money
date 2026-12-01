import 'package:flutter/material.dart';

/// Displays one child at [index] while keeping all [children] alive in the tree
/// and animating horizontal slide transitions between the outgoing and incoming
/// children whenever [index] changes.
class SlideIndexedStack extends StatefulWidget {
  final int index;
  final List<Widget> children;
  final Duration duration;

  const SlideIndexedStack({
    super.key,
    required this.index,
    required this.children,
    this.duration = const Duration(milliseconds: 260),
  });

  @override
  State<SlideIndexedStack> createState() => _SlideIndexedStackState();
}

class _SlideIndexedStackState extends State<SlideIndexedStack>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;
  late final Animation<double> _curved;
  late int _currentIndex;
  int? _previousIndex;
  double _direction = 1.0;

  @override
  void initState() {
    super.initState();
    _currentIndex = widget.index;
    _controller = AnimationController(vsync: this, duration: widget.duration);
    _curved = CurvedAnimation(
      parent: _controller,
      curve: Curves.easeOutCubic,
    );
    _controller.addStatusListener((status) {
      if (status == AnimationStatus.completed && mounted) {
        setState(() {
          _previousIndex = null;
        });
      }
    });
  }

  @override
  void didUpdateWidget(covariant SlideIndexedStack oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.duration != oldWidget.duration) {
      _controller.duration = widget.duration;
    }
    if (widget.index != _currentIndex) {
      _previousIndex = _currentIndex;
      _direction = widget.index > _currentIndex ? 1.0 : -1.0;
      _currentIndex = widget.index;
      _controller.forward(from: 0.0);
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return ClipRect(
      child: Stack(
        fit: StackFit.expand,
        children: List.generate(widget.children.length, (i) {
          final isCurrent = i == _currentIndex;
          final isOutgoing = i == _previousIndex && _controller.isAnimating;
          final isVisible = isCurrent || isOutgoing;

          return Offstage(
            offstage: !isVisible,
            child: TickerMode(
              enabled: isVisible,
              child: AnimatedBuilder(
                animation: _curved,
                child: widget.children[i],
                builder: (context, child) {
                  Offset translation = Offset.zero;
                  if (_controller.isAnimating) {
                    if (isCurrent && _previousIndex != null) {
                      translation = Offset(
                        _direction * (1.0 - _curved.value),
                        0.0,
                      );
                    } else if (isOutgoing) {
                      translation = Offset(
                        -_direction * _curved.value,
                        0.0,
                      );
                    }
                  }
                  return FractionalTranslation(
                    translation: translation,
                    child: child,
                  );
                },
              ),
            ),
          );
        }),
      ),
    );
  }
}
