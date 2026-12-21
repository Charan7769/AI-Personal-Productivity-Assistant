// ignore: unused_import
import 'package:intl/intl.dart' as intl;
import 'app_localizations.dart';

// ignore_for_file: type=lint

/// The translations for English (`en`).
class AppLocalizationsEn extends AppLocalizations {
  AppLocalizationsEn([String locale = 'en']) : super(locale);

  @override
  String get appTitle => 'AI Personal Productivity Assistant';

  @override
  String get splashTagline => 'Your intelligent productivity companion';

  @override
  String get onboardingTitle1 => 'Welcome to Your AI Assistant';

  @override
  String get onboardingDescription1 =>
      'Boost your productivity with intelligent tools designed to help you work smarter every day.';

  @override
  String get onboardingTitle2 => 'Stay Organized Effortlessly';

  @override
  String get onboardingDescription2 =>
      'Manage tasks, calendar, documents, and email summaries from one unified dashboard.';

  @override
  String get onboardingTitle3 => 'Chat and Voice Powered';

  @override
  String get onboardingDescription3 =>
      'Interact naturally using AI chat and voice commands to get things done faster.';

  @override
  String get skip => 'Skip';

  @override
  String get next => 'Next';

  @override
  String get getStarted => 'Get Started';

  @override
  String get loginTitle => 'Sign In';

  @override
  String get loginSubtitle =>
      'Sign in to access your personalized productivity dashboard.';

  @override
  String get emailLabel => 'Email';

  @override
  String get emailHint => 'Enter your email address';

  @override
  String get passwordLabel => 'Password';

  @override
  String get passwordHint => 'Enter your password';

  @override
  String get signIn => 'Sign In';

  @override
  String get forgotPassword => 'Forgot password?';

  @override
  String get dashboardTitle => 'Dashboard';

  @override
  String dashboardGreeting(String name) {
    return 'Hello, $name!';
  }

  @override
  String get dashboardSubtitle => 'What would you like to do today?';

  @override
  String get featureAiChat => 'AI Chat';

  @override
  String get featureAiChatDescription => 'Chat with your AI assistant';

  @override
  String get featureVoiceAssistant => 'Voice Assistant';

  @override
  String get featureVoiceAssistantDescription =>
      'Control tasks with your voice';

  @override
  String get featureEmailSummary => 'Email Summary';

  @override
  String get featureEmailSummaryDescription =>
      'Review important emails quickly';

  @override
  String get featureCalendar => 'Calendar';

  @override
  String get featureCalendarDescription => 'View and manage your schedule';

  @override
  String get featureDocuments => 'Documents';

  @override
  String get featureDocumentsDescription => 'Access and organize your files';

  @override
  String get featureTasks => 'Tasks';

  @override
  String get featureTasksDescription => 'Track and complete your to-dos';

  @override
  String get featureSettings => 'Settings';

  @override
  String get featureSettingsDescription => 'Customize your experience';

  @override
  String get settingsTitle => 'Settings';

  @override
  String get settingsTheme => 'Theme';

  @override
  String get settingsThemeLight => 'Light';

  @override
  String get settingsThemeDark => 'Dark';

  @override
  String get settingsThemeSystem => 'System';

  @override
  String get settingsLanguage => 'Language';

  @override
  String get settingsLanguageEnglish => 'English';

  @override
  String get settingsAbout => 'About';

  @override
  String settingsVersion(String version) {
    return 'Version $version';
  }

  @override
  String get comingSoonTitle => 'Coming Soon';

  @override
  String comingSoonMessage(String feature) {
    return '$feature will be available in a future update.';
  }

  @override
  String get backToDashboard => 'Back to Dashboard';

  @override
  String get emailRequired => 'Email is required';

  @override
  String get emailInvalid => 'Enter a valid email address';

  @override
  String get passwordRequired => 'Password is required';

  @override
  String get passwordTooShort => 'Password must be at least 6 characters';
}
