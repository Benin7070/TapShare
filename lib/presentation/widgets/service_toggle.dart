import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

/// Premium glassmorphic service toggle switch for TapShare background service.
class ServiceToggle extends StatelessWidget {
  final bool isRunning;
  final bool isLoading;
  final VoidCallback onToggle;

  const ServiceToggle({
    super.key,
    required this.isRunning,
    required this.isLoading,
    required this.onToggle,
  });

  @override
  Widget build(BuildContext context) {
    final activeColor = const Color(0xFF00F5D4);
    final inactiveColor = const Color(0xFF6C63FF);

    return GestureDetector(
      onTap: () {
        HapticFeedback.mediumImpact();
        onToggle();
      },
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 350),
        curve: Curves.easeInOut,
        width: 280,
        height: 64,
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(32),
          gradient: LinearGradient(
            colors: isRunning
                ? [
                    activeColor.withValues(alpha: 0.25),
                    activeColor.withValues(alpha: 0.1),
                  ]
                : [
                    inactiveColor.withValues(alpha: 0.2),
                    Colors.white.withValues(alpha: 0.05),
                  ],
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
          ),
          border: Border.all(
            color: isRunning
                ? activeColor.withValues(alpha: 0.8)
                : Colors.white.withValues(alpha: 0.18),
            width: 1.5,
          ),
          boxShadow: isRunning
              ? [
                  BoxShadow(
                    color: activeColor.withValues(alpha: 0.25),
                    blurRadius: 24,
                    spreadRadius: 2,
                    offset: const Offset(0, 8),
                  ),
                ]
              : [],
        ),
        child: Stack(
          alignment: Alignment.center,
          children: [
            if (isLoading)
              const SizedBox(
                width: 24,
                height: 24,
                child: CircularProgressIndicator(
                  strokeWidth: 2.5,
                  color: Colors.white,
                ),
              )
            else
              Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Icon(
                    isRunning
                        ? Icons.power_settings_new_rounded
                        : Icons.play_arrow_rounded,
                    color: isRunning ? activeColor : Colors.white,
                    size: 26,
                  ),
                  const SizedBox(width: 12),
                  Text(
                    isRunning ? 'STOP TAPSHARE' : 'START TAPSHARE',
                    style: TextStyle(
                      color: isRunning ? activeColor : Colors.white,
                      fontSize: 15,
                      fontWeight: FontWeight.w700,
                      letterSpacing: 1.4,
                    ),
                  ),
                ],
              ),
          ],
        ),
      ),
    );
  }
}
