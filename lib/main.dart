import 'package:ecolearn/screens/splash_page.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:provider/provider.dart';

import 'config/eco_config.dart';
import 'firebase_options.dart';
import 'provider/app_settings.dart';
import 'services/database_service.dart';
import 'services/sync_service.dart';

void main() async {
  WidgetsFlutterBinding.ensureInitialized();

  // Logging costs CPU time. In profile/release builds
  // (the builds used for measurements) debugPrint is switched off.
  if (!kDebugMode) {
    debugPrint = (String? message, {int? wrapWidth}) {};
  }

  await DatabaseService.instance.database;

  await Firebase.initializeApp(
    options: DefaultFirebaseOptions.currentPlatform,
  );

  // Which green techniques are active must be known BEFORE the
  // first sync and the first frame. An experiment can force a
  // configuration (see EXPERIMENT.md); otherwise the Eco Mode
  // switch decides (all techniques on or all off).
  final experiment = await AppSettings.readExperimentConfig();
  final settings = AppSettings(experiment: experiment);
  await settings.loadSettings();
  debugPrint('Eco config: ${settings.modeLabel} ${settings.config.code}');

  // Single listener that uploads unsynced quiz results
  // when the device is online.
  SyncService.instance.start();

  runApp(
    ChangeNotifierProvider<AppSettings>.value(
      value: settings,
      child: const EcoLearnApp(),
    ),
  );
}

// Page transition with no animation (noAnimations technique)
class _NoTransition extends PageTransitionsBuilder {
  const _NoTransition();

  @override
  Widget buildTransitions<T>(
      PageRoute<T> route,
      BuildContext context,
      Animation<double> animation,
      Animation<double> secondaryAnimation,
      Widget child,
      ) {
    return child;
  }
}

class EcoLearnApp extends StatelessWidget {
  const EcoLearnApp({super.key});

  @override
  Widget build(BuildContext context) {
    return Consumer<AppSettings>(
      builder: (context, settings, child) {
        // darkTheme technique on = dark; off = phone setting.
        final useDark = settings.darkTheme;

        return MaterialApp(
          debugShowCheckedModeBanner: false,

          // Touch logger only runs in debug builds.
          // You still get coordinates for your test script while
          // developing, but release builds (used for measurement)
          // have no extra overhead.
          builder: (context, child) {
            if (!kDebugMode) return child!;
            return Listener(
              onPointerDown: (event) {
                debugPrint(
                  'TOUCH X=${event.position.dx} '
                      'Y=${event.position.dy}',
                );
              },
              child: child!,
            );
          },

          theme: ThemeData(
            brightness: useDark ? Brightness.dark : Brightness.light,

            // No page-transition animations (noAnimations technique)
            pageTransitionsTheme:
                settings.config.has(EcoTechnique.noAnimations)
                ? const PageTransitionsTheme(
              builders: {
                TargetPlatform.android: _NoTransition(),
                TargetPlatform.iOS: _NoTransition(),
              },
            )
                : const PageTransitionsTheme(),
          ),

          home: SplashPage(),
        );
      },
    );
  }
}