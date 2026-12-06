import 'package:flutter/material.dart';

import '../modules/calm_screen.dart';
import '../modules/color_screen.dart';
import '../modules/nav_screen.dart';
import '../modules/peso_screen.dart';
import '../modules/read_screen.dart';
import '../modules/scene_screen.dart';
import '../modules/sensor_screen.dart';
import '../modules/sight_screen.dart';
import '../modules/sos_screen.dart';
import '../modules/sound_screen.dart';
import '../modules/sweep_screen.dart';
import '../modules/talk_screen.dart';
import '../modules/touch_screen.dart';
import 'app_state.dart';
import 'l10n.dart';
import 'output.dart';
import 'profiles.dart';

/// One place that knows how to open each module, used by the home screen and the voice assistant.
class AppRouter {
  static Widget screenFor(Module m, {SavedPlace? place}) => switch (m) {
        Module.sight => const SightScreen(),
        Module.sweep => const SweepScreen(),
        Module.touch => const TouchScreen(),
        Module.read => const ReadScreen(),
        Module.scene => const SceneScreen(),
        Module.color => const ColorScreen(),
        Module.peso => const PesoScreen(),
        Module.nav => NavScreen(initialPlace: place),
        Module.sound => const SoundScreen(),
        Module.talk => const TalkScreen(),
        Module.calm => const CalmScreen(),
        Module.sensor => const SensorScreen(),
        Module.sos => const SizedBox.shrink(),
      };

  /// Opens a module from anywhere. If another module is open, it is closed first.
  static void open(Module m, {SavedPlace? place, bool countdownSos = false}) {
    final nav = navKey.currentState;
    if (nav == null) return;
    if (m == Module.sos) {
      SosScreen.trigger(reason: L('Voice SOS'), countdown: countdownSos);
      return;
    }
    nav.popUntil((r) => r.isFirst);
    nav.push(MaterialPageRoute(builder: (_) => screenFor(m, place: place)));
  }

  static void push(Widget w) => navKey.currentState?.push(MaterialPageRoute(builder: (_) => w));
  static void back() => navKey.currentState?.maybePop();
  static void home() => navKey.currentState?.popUntil((r) => r.isFirst);
}
