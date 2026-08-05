import 'dart:math' as math;
import 'package:flutter/material.dart';

/// Animated pulse / radar indicator shown when TapShare service is actively running.
class PulseIndicator extends StatefulWidget {
  final bool isRunning;
  final double size;
  final Color color;

  const PulseIndicator({
    super.key,
    required this.isRunning,
    this.size = 180.0,
    this.color = const Color(0xFF00F5D4),
  });

  @override
  State<PulseIndicator> createState() => _PulseIndicatorState();
}

class _PulseIndicatorState extends State<PulseIndicator>
    with SingleTickerProviderStateMixin {
  late AnimationController _controller;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 2000),
    );
    if (widget.isRunning) {
      _controller.repeat();
    }
  }

  @override
  void didUpdateWidget(covariant PulseIndicator oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.isRunning && !_controller.isAnimating) {
      _controller.repeat();
    } else if (!widget.isRunning && _controller.isAnimating) {
      _controller.stop();
      _controller.reset();
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (!widget.isRunning) {
      return Container(
        width: widget.size,
        height: widget.size,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          color: Colors.white.withValues(alpha: 0.05),
          border: Border.all(
            color: Colors.white.withValues(alpha: 0.1),
            width: 1.5,
          ),
        ),
        child: const Center(
          child: Icon(
            Icons.phonelink_off_rounded,
            size: 48,
            color: Colors.white38,
          ),
        ),
      );
    }

    return AnimatedBuilder(
      animation: _controller,
      builder: (context, child) {
        return Stack(
          alignment: Alignment.center,
          children: [
            // Outer expanding ripple 1
            _buildRipple(_controller.value, widget.size),
            // Outer expanding ripple 2 (delayed offset)
            _buildRipple((_controller.value + 0.5) % 1.0, widget.size),
            // Inner solid glowing circle
            Container(
              width: widget.size * 0.55,
              height: widget.size * 0.55,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                gradient: RadialGradient(
                  colors: [
                    widget.color.withValues(alpha: 0.35),
                    widget.color.withValues(alpha: 0.1),
                  ],
                ),
                boxShadow: [
                  BoxShadow(
                    color: widget.color.withValues(alpha: 0.4),
                    blurRadius: 30,
                    spreadRadius: 2,
                  ),
                ],
                border: Border.all(color: widget.color, width: 2),
              ),
              child: Center(
                child: Icon(
                  Icons.sensors_rounded,
                  size: 44,
                  color: widget.color,
                ),
              ),
            ),
          ],
        );
      },
    );
  }

  Widget _buildRipple(double progress, double maxSize) {
    final currentSize = maxSize * 0.55 + (maxSize * 0.45 * progress);
    final opacity = math.max(0.0, 1.0 - progress);

    return Container(
      width: currentSize,
      height: currentSize,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        border: Border.all(
          color: widget.color.withValues(alpha: opacity * 0.6),
          width: 2.0,
        ),
      ),
    );
  }
}
