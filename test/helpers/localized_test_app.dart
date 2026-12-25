import 'package:flutter/material.dart';
import 'package:novelai_harness/l10n/app_localizations.dart';

/// Shared localized [MaterialApp] wrapper for widget tests.
///
/// Centralizes [AppLocalizations.localizationsDelegates] and
/// [AppLocalizations.supportedLocales] so individual test suites do not repeat
/// localization wiring.
MaterialApp buildLocalizedTestApp({
  required Widget home,
  Locale? locale,
  ThemeData? theme,
  ThemeData? darkTheme,
  ThemeMode? themeMode,
  GlobalKey<NavigatorState>? navigatorKey,
  TransitionBuilder? builder,
  bool debugShowCheckedModeBanner = true,
}) {
  return MaterialApp(
    locale: locale,
    theme: theme,
    darkTheme: darkTheme,
    themeMode: themeMode,
    navigatorKey: navigatorKey,
    builder: builder,
    debugShowCheckedModeBanner: debugShowCheckedModeBanner,
    localizationsDelegates: AppLocalizations.localizationsDelegates,
    supportedLocales: AppLocalizations.supportedLocales,
    home: home,
  );
}
