import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'core/constants/app_constants.dart';
import 'presentation/bloc/transfer_cubit.dart';
import 'presentation/screens/home_screen.dart';
import 'presentation/screens/permission_setup_screen.dart';
import 'presentation/screens/onboarding_screen.dart';
import 'platform/permissions/permission_manager.dart';
import 'data/services/profile_service.dart';
import 'main.dart';

import 'package:flutter_foreground_task/flutter_foreground_task.dart';

/// Main application widget for TapShare with rich Material 3 Dark Theme.
class TapShareApp extends StatelessWidget {
  final TransferCubit transferCubit;
  const TapShareApp({super.key, required this.transferCubit});

  @override
  Widget build(BuildContext context) {
    return BlocProvider.value(
      value: transferCubit,
      child: WithForegroundTask(
        child: MaterialApp(
          title: AppConstants.appName,
          debugShowCheckedModeBanner: false,
          themeMode: ThemeMode.dark,
          darkTheme: ThemeData(
            useMaterial3: true,
            brightness: Brightness.dark,
            scaffoldBackgroundColor: const Color(0xFF0A0B10),
            colorScheme: const ColorScheme.dark(
              primary: Color(0xFF00F5D4),
              secondary: Color(0xFF6C63FF),
              surface: Color(0xFF141620),
              error: Color(0xFFFF5C5C),
              onPrimary: Color(0xFF0A0B10),
              onSecondary: Colors.white,
              onSurface: Colors.white,
            ),
          ),
          home: FutureBuilder<bool>(
            future: PermissionManager.arePermissionsGranted(),
            builder: (context, snapshot) {
              if (snapshot.connectionState == ConnectionState.waiting) {
                return const Scaffold(backgroundColor: Color(0xFF0A0B10));
              }

              if (!ProfileService.hasCompletedOnboarding) {
                return const OnboardingScreen();
              }

              if (snapshot.data == true) {
                return const HomeScreen();
              }
              return const PermissionSetupScreen();
            },
          ),
        ),
      ),
    );
  }
}
