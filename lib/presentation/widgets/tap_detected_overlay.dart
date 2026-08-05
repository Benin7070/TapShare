import 'dart:math';
import 'package:flutter/material.dart';

/// Full-screen animated overlay with concentric ripple animation
/// shown when a BLE tap is detected between two phones.
class TapDetectedOverlay extends StatefulWidget {
  final VoidCallback? onDismiss;
  final String peerName;
  final bool isReceiver;

  const TapDetectedOverlay({
    super.key,
    this.onDismiss,
    this.peerName = 'Device',
    this.isReceiver = true,
  });

  @override
  State<TapDetectedOverlay> createState() => _TapDetectedOverlayState();
}

class _TapDetectedOverlayState extends State<TapDetectedOverlay>
    with TickerProviderStateMixin {
  late AnimationController _rippleController;
  late AnimationController _glowController;
  late AnimationController _scaleController;
  late Animation<double> _scaleAnimation;

  @override
  void initState() {
    super.initState();

    _rippleController = AnimationController(
      duration: const Duration(milliseconds: 1500),
      vsync: this,
    )..repeat();

    _glowController = AnimationController(
      duration: const Duration(milliseconds: 800),
      vsync: this,
    )..repeat(reverse: true);

    _scaleController = AnimationController(
      duration: const Duration(milliseconds: 600),
      vsync: this,
    );
    _scaleAnimation = CurvedAnimation(
      parent: _scaleController,
      curve: Curves.elasticOut,
    );
    _scaleController.forward();

    // Auto-dismiss after 2.5 seconds
    Future.delayed(const Duration(milliseconds: 2500), () {
      if (mounted) {
        _scaleController.reverse(from: 1.0).then((_) {
          widget.onDismiss?.call();
        });
      }
    });
  }

  @override
  void dispose() {
    _rippleController.dispose();
    _glowController.dispose();
    _scaleController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Colors.transparent,
      child: AnimatedBuilder(
        animation: _scaleAnimation,
        builder: (context, child) {
          return Opacity(
            opacity: _scaleAnimation.value.clamp(0.0, 1.0),
            child: Container(
              color: Colors.black.withValues(
                alpha: 0.75 * _scaleAnimation.value,
              ),
              child: Stack(
                children: [
                  // Full-screen Premium Liquid Wave Flow
                  Positioned.fill(
                    child: IgnorePointer(
                      child: CustomPaint(
                        painter: _PremiumWaveFlowPainter(
                          progress: _rippleController.value,
                          isReceiver: widget.isReceiver,
                        ),
                      ),
                    ),
                  ),
                  Center(
                    child: Transform.scale(
                      scale: _scaleAnimation.value,
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          // Central floating icon with glowing pulse
                          AnimatedBuilder(
                            animation: _glowController,
                            builder: (context, _) {
                              final glow = _glowController.value;
                              return Container(
                                width: 100,
                                height: 100,
                                decoration: BoxDecoration(
                                  shape: BoxShape.circle,
                                  gradient: const LinearGradient(
                                    colors: [
                                      Color(0xFF00F5D4),
                                      Color(0xFF00B4D8),
                                    ],
                                    begin: Alignment.topLeft,
                                    end: Alignment.bottomRight,
                                  ),
                                  boxShadow: [
                                    BoxShadow(
                                      color: const Color(
                                        0xFF00F5D4,
                                      ).withValues(alpha: 0.4 + 0.6 * glow),
                                      blurRadius: 40 + 30 * glow,
                                      spreadRadius: 10 + 15 * glow,
                                    ),
                                  ],
                                ),
                                child: Center(
                                  child: Icon(
                                    widget.isReceiver
                                        ? Icons.download_rounded
                                        : Icons.upload_rounded,
                                    color: Colors.black.withValues(alpha: 0.8),
                                    size: 50,
                                  ),
                                ),
                              );
                            },
                          ),
                          const SizedBox(height: 40),
                          // Premium text
                          const Text(
                            'TAP DETECTED',
                            style: TextStyle(
                              fontSize: 28,
                              fontWeight: FontWeight.w900,
                              color: Colors.white,
                              letterSpacing: 2.5,
                              shadows: [
                                Shadow(
                                  color: Color(0xFF00F5D4),
                                  blurRadius: 20,
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(height: 8),
                          Text(
                            widget.isReceiver
                                ? 'Receiving from ${widget.peerName}'
                                : 'Sending to ${widget.peerName}',
                            style: TextStyle(
                              fontSize: 16,
                              fontWeight: FontWeight.w600,
                              color: Colors.white.withValues(alpha: 0.9),
                              letterSpacing: 0.5,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }
}

/// Renders a beautiful sweeping fluid neon wave crossing the screen.
/// Bottom to top for sender, top to bottom for receiver.
class _PremiumWaveFlowPainter extends CustomPainter {
  final double progress;
  final bool isReceiver;

  _PremiumWaveFlowPainter({required this.progress, required this.isReceiver});

  @override
  void paint(Canvas canvas, Size size) {
    // We create multiple layered waves to simulate a rich fluid effect
    final waveCount = 3;

    for (int i = 0; i < waveCount; i++) {
      // Offset each wave's progress slightly to create trailing tails
      double waveProgress = (progress - (i * 0.15)) % 1.0;
      if (waveProgress < 0) waveProgress += 1.0;

      // Base Y position sweeps across the screen based on direction
      // Sender: bottom (size.height) -> top (0)
      // Receiver: top (0) -> bottom (size.height)
      double baseY = isReceiver
          ? (size.height * 1.5 * waveProgress) - (size.height * 0.2)
          : size.height -
                ((size.height * 1.5 * waveProgress) - (size.height * 0.2));

      final path = Path();

      // We will draw the wave as a large block of color that sweeps over
      path.moveTo(0, isReceiver ? 0 : size.height);
      path.lineTo(0, baseY);

      // Create organic bezier curves for the fluid wave front
      for (double x = 0; x <= size.width; x += 10) {
        // Use sine waves combined with time (progress) and space (x)
        double waveHeight =
            sin((x / size.width * 2 * pi) + (progress * 4 * pi) + i) * 30 +
            cos((x / size.width * 3 * pi) - (progress * 2 * pi)) * 20;

        // If it's a sender (moving up), the wave front crests upwards (subtract waveHeight)
        // If receiver (moving down), the wave front crests downwards (add waveHeight)
        double y = isReceiver ? baseY + waveHeight : baseY - waveHeight;
        path.lineTo(x, y);
      }

      path.lineTo(size.width, isReceiver ? 0 : size.height);
      path.close();

      // Opacity fades out towards the end of the animation to make it look smooth
      double opacity = 1.0;
      if (waveProgress > 0.8) {
        opacity = (1.0 - waveProgress) / 0.2;
      }
      // Layering opacity
      opacity *= (1.0 - (i * 0.2));

      // Gradient representing the glowing neon fluid
      final rect = Rect.fromLTWH(0, 0, size.width, size.height);
      final gradient = LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: isReceiver
            ? [
                const Color(0xFF00B4D8).withValues(alpha: opacity * 0.6),
                const Color(0xFF00F5D4).withValues(alpha: opacity * 0.1),
              ]
            : [
                const Color(0xFF00F5D4).withValues(alpha: opacity * 0.1),
                const Color(0xFF00B4D8).withValues(alpha: opacity * 0.6),
              ],
      );

      final paint = Paint()
        ..shader = gradient.createShader(rect)
        ..style = PaintingStyle.fill;

      canvas.drawPath(path, paint);

      // Draw a highly glowing bright neon leading edge line
      final linePaint = Paint()
        ..color = const Color(0xFF00F5D4).withValues(alpha: opacity * 0.8)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 4.0 - i
        ..maskFilter = const MaskFilter.blur(BlurStyle.solid, 8);

      final edgePath = Path();
      edgePath.moveTo(0, baseY);
      for (double x = 0; x <= size.width; x += 10) {
        double waveHeight =
            sin((x / size.width * 2 * pi) + (progress * 4 * pi) + i) * 30 +
            cos((x / size.width * 3 * pi) - (progress * 2 * pi)) * 20;
        double y = isReceiver ? baseY + waveHeight : baseY - waveHeight;
        edgePath.lineTo(x, y);
      }
      canvas.drawPath(edgePath, linePaint);
    }
  }

  @override
  bool shouldRepaint(covariant _PremiumWaveFlowPainter oldDelegate) =>
      oldDelegate.progress != progress;
}
