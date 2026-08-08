import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter_overlay_window/flutter_overlay_window.dart';
import '../../platform/permissions/permission_manager.dart';
import 'home_screen.dart';

class PermissionSetupScreen extends StatefulWidget {
  const PermissionSetupScreen({super.key});

  @override
  State<PermissionSetupScreen> createState() => _PermissionSetupScreenState();
}

class _PermissionSetupScreenState extends State<PermissionSetupScreen> {
  bool _isPermanentlyDenied = false;

  Future<void> _requestPermissions() async {
    final (granted, permanentlyDenied) =
        await PermissionManager.requestAllPermissions();

    if (granted) {
      if (Platform.isAndroid) {
        final overlayGranted = await FlutterOverlayWindow.isPermissionGranted();
        if (!overlayGranted) {
          await FlutterOverlayWindow.requestPermission();
          // We don't block on this, if they don't grant it we fallback to notifications
        }
      }
      
      if (mounted) {
        Navigator.of(context).pushReplacement(
          MaterialPageRoute(builder: (_) => const HomeScreen()),
        );
      }
    } else {
      setState(() {
        _isPermanentlyDenied = permanentlyDenied;
      });
    }
  }

  Future<void> _openSettings() async {
    await PermissionManager.openSettings();
    // After returning from settings, we don't automatically know if they granted it.
    // The user can press the check button again.
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.black87,
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(24.0),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              const Icon(
                Icons.bluetooth_connected,
                size: 80,
                color: Colors.blueAccent,
              ),
              const SizedBox(height: 32),
              const Text(
                'Welcome to TapShare',
                style: TextStyle(
                  fontSize: 28,
                  fontWeight: FontWeight.bold,
                  color: Colors.white,
                ),
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 16),
              const Text(
                'To magically beam files across devices without internet, we need access to:',
                style: TextStyle(fontSize: 16, color: Colors.white70),
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 32),
              _buildFeatureItem(
                Icons.bluetooth,
                'Bluetooth & Location',
                'To discover nearby devices instantly when you tap them.',
              ),
              const SizedBox(height: 16),
              _buildFeatureItem(
                Icons.wifi,
                'Nearby Devices',
                'To establish high-speed direct transfers via Wi-Fi.',
              ),
              const SizedBox(height: 16),
              _buildFeatureItem(
                Icons.notifications,
                'Notifications',
                'To keep the service alive in the background.',
              ),
              const SizedBox(height: 16),
              _buildFeatureItem(
                Icons.layers_rounded,
                'Display Over Other Apps',
                'To show instant Fast Pair popups when a device taps you.',
              ),

              const Spacer(),

              if (_isPermanentlyDenied)
                Container(
                  padding: const EdgeInsets.all(16),
                  decoration: BoxDecoration(
                    color: Colors.redAccent.withValues(alpha: 0.1),
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: Colors.redAccent),
                  ),
                  child: const Column(
                    children: [
                      Text(
                        'Permissions Denied',
                        style: TextStyle(
                          color: Colors.redAccent,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                      SizedBox(height: 8),
                      Text(
                        'It looks like some permissions were permanently denied. Please open Settings, go to Permissions, and allow Location, Nearby Devices, and Bluetooth.',
                        style: TextStyle(color: Colors.white70, fontSize: 13),
                        textAlign: TextAlign.center,
                      ),
                    ],
                  ),
                ),

              const SizedBox(height: 16),

              ElevatedButton(
                onPressed: _isPermanentlyDenied
                    ? _openSettings
                    : _requestPermissions,
                style: ElevatedButton.styleFrom(
                  backgroundColor: _isPermanentlyDenied
                      ? Colors.orange
                      : Colors.blueAccent,
                  padding: const EdgeInsets.symmetric(vertical: 16),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12),
                  ),
                ),
                child: Text(
                  _isPermanentlyDenied ? 'Open Settings' : 'Grant Permissions',
                  style: const TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.bold,
                    color: Colors.white,
                  ),
                ),
              ),
              if (_isPermanentlyDenied)
                TextButton(
                  onPressed: _requestPermissions,
                  child: const Text(
                    'I have enabled them, continue',
                    style: TextStyle(color: Colors.blueAccent),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildFeatureItem(IconData icon, String title, String desc) {
    return Row(
      children: [
        Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: Colors.white.withValues(alpha: 0.1),
            borderRadius: BorderRadius.circular(12),
          ),
          child: Icon(icon, color: Colors.white),
        ),
        const SizedBox(width: 16),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                title,
                style: const TextStyle(
                  color: Colors.white,
                  fontWeight: FontWeight.bold,
                ),
              ),
              const SizedBox(height: 4),
              Text(
                desc,
                style: const TextStyle(color: Colors.white70, fontSize: 13),
              ),
            ],
          ),
        ),
      ],
    );
  }
}
