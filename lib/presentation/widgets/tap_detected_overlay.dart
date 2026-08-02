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
      duration: const Duration(milliseconds: 400),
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
        _scaleController.reverse().then((_) {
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
              color: Colors.black.withValues(alpha: 0.75 * _scaleAnimation.value),
              child: Stack(
                children: [
                  // Full-screen Glitter Shower animation from top to bottom
                  Positioned.fill(
                    child: IgnorePointer(
                      child: CustomPaint(
                        painter: _GlitterShowerPainter(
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
                      // Ripple rings
                      SizedBox(
                        width: 220,
                        height: 220,
                        child: AnimatedBuilder(
                          animation: _rippleController,
                          builder: (context, _) {
                            return CustomPaint(
                              painter: _RipplePainter(
                                progress: _rippleController.value,
                                color: const Color(0xFF00F5D4),
                              ),
                              child: Center(
                                child: AnimatedBuilder(
                                  animation: _glowController,
                                  builder: (context, _) {
                                    return Container(
                                      width: 80,
                                      height: 80,
                                      decoration: BoxDecoration(
                                        shape: BoxShape.circle,
                                        color: const Color(0xFF00F5D4),
                                        boxShadow: [
                                          BoxShadow(
                                            color: const Color(0xFF00F5D4)
                                                .withValues(alpha: 0.3 + 0.4 * _glowController.value),
                                            blurRadius: 30 + 20 * _glowController.value,
                                            spreadRadius: 5 + 10 * _glowController.value,
                                          ),
                                        ],
                                      ),
                                      child: const Icon(
                                        Icons.touch_app_rounded,
                                        color: Color(0xFF0A0B10),
                                        size: 40,
                                      ),
                                    );
                                  },
                                ),
                              ),
                            );
                          },
                        ),
                      ),
                      const SizedBox(height: 32),
                      // "Device Detected!" text
                      const Text(
                        '📱 Device Detected!',
                        style: TextStyle(
                          fontSize: 26,
                          fontWeight: FontWeight.w800,
                          color: Color(0xFF00F5D4),
                          letterSpacing: -0.5,
                        ),
                      ),
                      const SizedBox(height: 10),
                      Text(
                        'Connected with ${widget.peerName}',
                        style: TextStyle(
                          fontSize: 14,
                          color: Colors.white.withValues(alpha: 0.7),
                          letterSpacing: 0.3,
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

class _RipplePainter extends CustomPainter {
  final double progress;
  final Color color;

  _RipplePainter({required this.progress, required this.color});

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height / 2);
    final maxRadius = size.width / 2;

    for (int i = 0; i < 3; i++) {
      final rippleProgress = ((progress + i * 0.33) % 1.0);
      final radius = maxRadius * rippleProgress;
      final opacity = (1.0 - rippleProgress).clamp(0.0, 0.6);

      final paint = Paint()
        ..color = color.withValues(alpha: opacity)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.5;

      canvas.drawCircle(center, radius, paint);
    }
  }

  @override
  bool shouldRepaint(covariant _RipplePainter oldDelegate) =>
      oldDelegate.progress != progress;
}

/// Renders shimmering glitter particles flowing directionally across the screen.
class _GlitterShowerPainter extends CustomPainter {
  final double progress;
  final bool isReceiver;

  _GlitterShowerPainter({required this.progress, required this.isReceiver});

  @override
  void paint(Canvas canvas, Size size) {
    final random = Random(42);
    final int particleCount = 55;

    for (int i = 0; i < particleCount; i++) {
      final double initialX = random.nextDouble() * size.width;
      final double initialYOffset = random.nextDouble();
      final double speed = 0.5 + random.nextDouble() * 0.8;
      final double rawYPos = ((initialYOffset + progress * speed) % 1.0) * size.height;
      final double yPos = isReceiver ? rawYPos : size.height - rawYPos;
      final double particleSize = 1.8 + random.nextDouble() * 3.5;

      // Shimmering opacity wave
      final double opacity = (sin((progress * 2 * pi) + i) * 0.4 + 0.5).clamp(0.1, 0.9);

      final Color particleColor = (i % 3 == 0)
          ? const Color(0xFFFFD700) // Gold
          : ((i % 3 == 1)
              ? const Color(0xFF00F5D4) // Cyan
              : Colors.white);

      final paint = Paint()
        ..color = particleColor.withValues(alpha: opacity)
        ..style = PaintingStyle.fill;

      canvas.drawCircle(Offset(initialX, yPos), particleSize, paint);
    }
  }

  @override
  bool shouldRepaint(covariant _GlitterShowerPainter oldDelegate) =>
      oldDelegate.progress != progress;
}
