import 'package:shared_preferences/shared_preferences.dart';

abstract interface class OnboardingStorage {
  Future<bool> hasSeenOnboarding();
  Future<void> markOnboardingSeen();
}

class SharedPreferencesOnboardingStorage implements OnboardingStorage {
  const SharedPreferencesOnboardingStorage();

  static const String _key = 'seen_onboarding_v2';

  @override
  Future<bool> hasSeenOnboarding() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getBool(_key) ?? false;
  }

  @override
  Future<void> markOnboardingSeen() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_key, true);
  }
}
