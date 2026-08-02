import 'package:flutter/material.dart';
import 'package:hive_flutter/hive_flutter.dart';

class ProfileService {
  static const String _boxName = 'settings';
  static const String _usernameKey = 'username';
  static const String _onboardingKey = 'hasCompletedOnboarding';
  static const String _avatarKey = 'avatarId';

  static String? get username {
    final box = Hive.box(_boxName);
    return box.get(_usernameKey) as String?;
  }

  static Future<void> setUsername(String name) async {
    final box = Hive.box(_boxName);
    await box.put(_usernameKey, name);
  }

  static bool get hasCompletedOnboarding {
    final box = Hive.box(_boxName);
    return box.get(_onboardingKey, defaultValue: false) as bool;
  }

  static Future<void> completeOnboarding() async {
    final box = Hive.box(_boxName);
    await box.put(_onboardingKey, true);
  }

  static int get avatarId {
    final box = Hive.box(_boxName);
    return box.get(_avatarKey, defaultValue: 0) as int;
  }

  static Future<void> setAvatarId(int id) async {
    final box = Hive.box(_boxName);
    await box.put(_avatarKey, id);
  }

  static const List<IconData> avatars = [
    Icons.sentiment_satisfied_alt,
    Icons.face_retouching_natural,
    Icons.smart_toy_outlined,
    Icons.pets,
    Icons.cruelty_free,
    Icons.rocket_launch,
    Icons.local_florist,
    Icons.sports_esports,
  ];

  static IconData get currentAvatar {
    final id = avatarId;
    if (id >= 0 && id < avatars.length) {
      return avatars[id];
    }
    return Icons.person_rounded;
  }
}
