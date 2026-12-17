import 'dart:typed_data';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_web_plugins/url_strategy.dart';
import 'package:go_router/go_router.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:screen_protector/screen_protector.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:path_provider/path_provider.dart';

import 'common/app_globals.dart';
import 'common/orientation_lock.dart';
import 'common/route_observer.dart';
import 'common/theme.dart';
import 'di/injection.dart';
import 'l10n/app_localizations.dart';
import 'home/home_cubit.dart';
import 'create_avatar/create_avatar_page.dart';
import 'create_avatar/camera_capture_page.dart';
import 'onboarding/onboarding_page.dart';
import 'loading/loading_page.dart';

void main() async {
  WidgetsFlutterBinding.ensureInitialized();

  // Portrait is the app's normal state; only the fight leaves it.
  //
  // Setting it explicitly at startup matters twice over. `SystemChrome` alone
  // is not enough once Unity is embedded: UnityFramework's view controller
  // answers the orientation question itself and overrides Flutter, so the lock
  // goes through AppDelegate (see common/orientation_lock.dart). And the app
  // can be left holding a landscape lock from a battle that never ran its own
  // dispose() — killed outright mid-fight rather than navigated away from —
  // which is what made a fresh launch open sideways.
  await OrientationLock.portrait();

  configureDependencies();
  usePathUrlStrategy();
  GoRouter.optionURLReflectsImperativeAPIs = true;

  // On a fresh install, wipe any stale secure-storage credentials. iOS Keychain
  // survives an app uninstall, so a leftover access_token would make a brand-new
  // install look "signed in" and skip onboarding. Detected via a marker file in
  // the app sandbox (which IS cleared on uninstall).
  await _clearStaleCredentialsOnFreshInstall();

  // Block screenshots / screen recording of generated avatars (Android
  // FLAG_SECURE; iOS secure-screen + app-switcher blanking). Non-fatal if it
  // fails on an unsupported platform.
  try {
    await ScreenProtector.preventScreenshotOn();
    await ScreenProtector.protectDataLeakageOn();
  } catch (_) {}

  appRouter = _buildRouter();

  runApp(const Application());
}

class Application extends StatelessWidget {
  const Application({super.key});

  @override
  Widget build(BuildContext context) => BlocProvider(
    // Provide HomeCubit at app level so it persists
    create: (context) => getIt<HomeCubit>(),
    child: MaterialApp.router(
      debugShowCheckedModeBanner: false,
      onGenerateTitle: (context) => AppLocalizations.of(context)!.appName,
      theme: appTheme,
      scaffoldMessengerKey: scaffoldMessengerKey,
      localizationsDelegates: const [
        AppLocalizations.delegate,
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      supportedLocales: const [Locale('en'), Locale('tr')],
      routerConfig: appRouter,
    ),
  );
}

GoRouter _buildRouter() => GoRouter(
  navigatorKey: navigatorKey,
  initialLocation: LoadingPage.path,
  observers: [routeObserver],
  routes: [
    // Splash / launch decision: returning user -> camera, new user ->
    // onboarding.
    GoRoute(
      path: LoadingPage.path,
      name: LoadingPage.name,
      builder: (context, state) => const LoadingPage(),
    ),

    GoRoute(
      path: '/',
      name: 'home',
      redirect: (context, state) => CameraCapturePage.path,
    ),
    GoRoute(
      path: CameraCapturePage.path,
      name: CameraCapturePage.name,
      builder: (context, state) => const CameraCapturePage(),
    ),
    GoRoute(
      path: '/create-avatar',
      name: CreateAvatarPage.name,
      builder: (context, state) => CreateAvatarPage(
        savedAvatars: state.extra is Map<String, Uint8List>
            ? state.extra as Map<String, Uint8List>
            : const {},
      ),
    ),
    GoRoute(
      path: OnboardingPage.path,
      name: OnboardingPage.name,
      builder: (context, state) => const OnboardingPage(),
    ),
  ],
);

/// Clears leftover secure-storage credentials the first time the app runs after
/// an install. On iOS the Keychain persists across uninstalls, so a previously
/// signed-in device would keep its `access_token` and be wrongly treated as a
/// registered user (skipping onboarding). A marker file in the app sandbox -
/// which is removed on uninstall - lets us detect a genuine fresh install.
Future<void> _clearStaleCredentialsOnFreshInstall() async {
  try {
    final dir = await getApplicationSupportDirectory();
    final marker = File('${dir.path}/.installed');
    if (await marker.exists()) return;
    final storage = getIt<FlutterSecureStorage>();
    // Reset install credentials while retaining the local recovery checkpoints.
    const progressKeys = {
      'endless_world_v1',
      'character_mastery_v1',
      'battle_level',
      'battle_stars_v1',
      'battle_preferences_v1',
    };
    for (final key in (await storage.readAll()).keys) {
      if (!progressKeys.contains(key)) await storage.delete(key: key);
    }
    await marker.create(recursive: true);
  } catch (_) {
    // Best-effort - never block startup.
  }
}
