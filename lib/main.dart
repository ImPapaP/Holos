import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'assistant/assistant.dart';
import 'core/app_state.dart';
import 'core/haptics.dart';
import 'core/output.dart';
import 'core/theme.dart';
import 'screens/home_screen.dart';
import 'screens/welcome_screen.dart';
import 'services/auto_theme.dart';
import 'services/fall_detector.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await SystemChrome.setPreferredOrientations([DeviceOrientation.portraitUp]);
  await AppState.I.load();
  await Output.init();
  FallDetector.I.sync();
  AppState.I.addListener(FallDetector.I.sync);
  Assistant.I.syncShake();
  AppState.I.addListener(Assistant.I.syncShake);
  runApp(const GabayApp());

  // Haptic logo: the braille "g" (four dots) as four pulses, so blind users feel that Gabay opened.
  Haptics.play(Haptics.logo);
  Output.speak('Gabay');
  AutoTheme.pick();
}

class GabayApp extends StatelessWidget {
  const GabayApp({super.key});

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: AppState.I,
      builder: (context, _) {
        final p = AppState.I.palette;
        GabayThemes.current = p;
        return MaterialApp(
          // A new key rebuilds every screen with the new colors when the theme changes.
          key: ValueKey(p.id),
          title: 'Gabay',
          debugShowCheckedModeBanner: false,
          navigatorKey: navKey,
          theme: gabayTheme(p),
          // Calm theme: turn off animations across the app.
          // Calm theme turns off animations; the text-size setting scales all text
          // (on top of the phone's own font size, capped so layouts stay usable).
          builder: (context, child) {
            final mq = MediaQuery.of(context);
            final scale = (mq.textScaler.scale(1) * AppState.I.textScale).clamp(1.0, 2.2);
            return MediaQuery(
              data: mq.copyWith(disableAnimations: p.still || mq.disableAnimations, textScaler: TextScaler.linear(scale)),
              child: child!,
            );
          },
          home: (AppState.I.profile == null || !AppState.I.onboarded) ? const WelcomeScreen() : const HomeScreen(),
        );
      },
    );
  }
}
