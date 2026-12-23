import 'package:shared_preferences/shared_preferences.dart';

abstract interface class OnboardingStorage {
  Future<bool> hasSeenOnboarding();
  Future<void> markOnboardingSeen();
}

class SharedPreferencesOnboardingStorage implements OnboardingStorage {
  const SharedPreferencesOnboardingStorage({
    this.key = customerKey,
  });

  static const String customerKey = 'seen_onboarding_v2';
  static const String partnerKey = 'seen_onboarding_partner_v1';

  final String key;

  @override
  Future<bool> hasSeenOnboarding() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getBool(key) ?? false;
  }

  @override
  Future<void> markOnboardingSeen() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(key, true);
  }
}
