import 'dart:async';

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';

import '../core/app_state.dart';
import '../core/haptics.dart';
import '../core/l10n.dart';
import '../core/output.dart';
import '../core/profiles.dart';
import '../core/theme.dart';
import '../widgets/back_pill.dart';
import '../widgets/big_tile.dart';
import '../widgets/lang_toggle.dart';
import 'onboarding_screen.dart';
import 'setup_screen.dart';
import 'tutorial_screen.dart';

/// First screen. It asks "who are you?" through every sense at the same time,
/// so nobody needs to see or hear to get started:
///  - the voice says "If you can hear me, tap twice anywhere"  → Blind profile
///  - the big text says "Can you read this? Tap the yellow half" → visual chooser (Deaf / low vision)
///  - a slow repeating vibration means "press and hold"          → Deafblind profile
/// If Android's TalkBack screen reader is on, it shows plain labeled buttons instead,
/// because TalkBack takes over taps and holds.
class WelcomeScreen extends StatefulWidget {
  const WelcomeScreen({super.key});

  @override
  State<WelcomeScreen> createState() => _WelcomeScreenState();
}

class _WelcomeScreenState extends State<WelcomeScreen> with SingleTickerProviderStateMixin {
  Timer? _voice;
  Timer? _buzz;
  late final AnimationController _hold = AnimationController(vsync: this, duration: const Duration(milliseconds: 1500));
  bool _talkBack = false;
  bool _done = false;

  static const holdPattern = [900, 500, 900];

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _talkBack = MediaQuery.of(context).accessibleNavigation;
      if (_talkBack) {
        // TalkBack reads the buttons itself; we only say which mode we are in.
        Output.speak(L('TalkBack is on. Choose your profile from the buttons.'), force: true);
        setState(() {});
        return;
      }
      _intro();
      _voice = Timer.periodic(const Duration(seconds: 12), (_) => _intro());
      Haptics.play(holdPattern);
      _buzz = Timer.periodic(const Duration(seconds: 4), (_) => Haptics.play(holdPattern));
    });
  }

  void _intro() => Output.speak(
      L('Welcome to Gabay. If you can hear me, tap the screen twice. If you can read the screen, tap the yellow top half.'),
      force: true);

  void _stopPrompts() {
    _voice?.cancel();
    _buzz?.cancel();
    Haptics.cancel();
  }

  @override
  void dispose() {
    _stopPrompts();
    _hold.dispose();
    super.dispose();
  }

  Future<void> _pick(Profile p) async {
    if (_done) return;
    _done = true;
    _stopPrompts();
    await AppState.I.setProfile(p);
    if (!mounted) return;
    if (p == Profile.deafblind) {
      Haptics.play(Haptics.logo);
      await Navigator.of(context).push(MaterialPageRoute(builder: (_) => const TutorialScreen(firstTime: true)));
    } else {
      if (p == Profile.blind) Output.speak(L('Blind profile.'), force: true);
      await Navigator.of(context).push(MaterialPageRoute(builder: (_) => const ConsentScreen()));
    }
    _done = false;
  }

  void _openChooser() {
    _stopPrompts();
    Output.stopSpeech();
    Navigator.of(context).push(MaterialPageRoute(builder: (_) => const OnboardingScreen()));
  }

  void _openSetup() {
    _stopPrompts();
    Navigator.of(context).push(MaterialPageRoute(builder: (_) => const SetupScreen()));
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: AppState.I,
      builder: (context, _) => Scaffold(body: _talkBack ? _talkBackLayout() : _gestureLayout()),
    );
  }

  Widget _talkBackLayout() {
    return SafeArea(
      child: ListView(padding: const EdgeInsets.all(20), children: [
        Row(children: [const GabayLogo(size: 64), const SizedBox(width: 14), Expanded(child: Text('Gabay', style: TextStyle(fontSize: 44, fontWeight: FontWeight.w900, color: GabayColors.accent))), const LangToggle()]),
        const SizedBox(height: 16),
        Text(L('Choose your profile'), style: const TextStyle(fontSize: 24, fontWeight: FontWeight.w800)),
        const SizedBox(height: 12),
        BigTile(title: 'Blind / low vision', subtitle: 'Voice and vibration', icon: Icons.visibility_off, onTap: () => _pick(Profile.blind)),
        const SizedBox(height: 10),
        BigTile(title: 'Deaf / hard of hearing', subtitle: 'Visual alerts and vibration', icon: Icons.hearing_disabled, onTap: () => _pick(Profile.deaf)),
        const SizedBox(height: 10),
        BigTile(title: 'Deafblind', subtitle: 'Vibration only', icon: Icons.back_hand, onTap: () => _pick(Profile.deafblind)),
        const SizedBox(height: 10),
        BigTile(title: 'Set up with a PDAO code', subtitle: 'For family or PDAO staff', icon: Icons.qr_code_scanner, onTap: _openSetup),
      ]),
    );
  }

  Widget _gestureLayout() {
    return RawGestureDetector(
      behavior: HitTestBehavior.opaque,
      gestures: {
        DoubleTapGestureRecognizer: GestureRecognizerFactoryWithHandlers<DoubleTapGestureRecognizer>(
          () => DoubleTapGestureRecognizer(),
          (r) => r.onDoubleTap = () => _pick(Profile.blind),
        ),
        LongPressGestureRecognizer: GestureRecognizerFactoryWithHandlers<LongPressGestureRecognizer>(
          () => LongPressGestureRecognizer(duration: const Duration(milliseconds: 1500)),
          (r) => r.onLongPress = () => _pick(Profile.deafblind),
        ),
        TapGestureRecognizer: GestureRecognizerFactoryWithHandlers<TapGestureRecognizer>(
          () => TapGestureRecognizer(),
          (r) => r.onTapUp = (d) {
            final h = MediaQuery.of(context).size.height;
            if (d.globalPosition.dy < h / 2) {
              _openChooser();
            } else {
              _intro();
            }
          },
        ),
      },
      child: Listener(
        onPointerDown: (_) {
          _hold.forward(from: 0);
          Haptics.play(const [40]);
        },
        onPointerUp: (_) => _hold.reset(),
        onPointerCancel: (_) => _hold.reset(),
        child: Column(children: [
          Expanded(
            child: Container(
              width: double.infinity,
              color: GabayColors.accent,
              padding: const EdgeInsets.all(20),
              child: SafeArea(
                bottom: false,
                child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
                  const GabayLogo(size: 84),
                  const SizedBox(height: 12),
                  Text(L('Can you read this?'), textAlign: TextAlign.center, style: TextStyle(fontSize: 34, height: 1.05, fontWeight: FontWeight.w900, color: GabayColors.onAccent)),
                  const SizedBox(height: 6),
                  Text(L('Tap this yellow half.'), textAlign: TextAlign.center, style: TextStyle(fontSize: 20, fontWeight: FontWeight.w700, color: GabayColors.onAccent)),
                ]),
              ),
            ),
          ),
          Expanded(
            child: SafeArea(
              top: false,
              child: Padding(
                padding: const EdgeInsets.all(20),
                child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
                  Text(L('If you can hear me, tap twice anywhere.'), textAlign: TextAlign.center, style: const TextStyle(fontSize: 21, fontWeight: FontWeight.w700)),
                  const SizedBox(height: 12),
                  Text(L('If you can\'t see or hear, press and hold anywhere.'), textAlign: TextAlign.center, style: const TextStyle(fontSize: 21, fontWeight: FontWeight.w700)),
                  const SizedBox(height: 14),
                  // How long the press has been held (fills in 1.5 seconds).
                  AnimatedBuilder(
                    animation: _hold,
                    builder: (_, __) => ClipRRect(
                      borderRadius: BorderRadius.circular(99),
                      child: LinearProgressIndicator(value: _hold.value, minHeight: 14, color: GabayColors.accent, backgroundColor: GabayColors.line),
                    ),
                  ),
                  const SizedBox(height: 18),
                  Wrap(spacing: 10, runSpacing: 10, alignment: WrapAlignment.center, crossAxisAlignment: WrapCrossAlignment.center, children: [
                    OutlinedButton.icon(onPressed: _openSetup, icon: const Icon(Icons.qr_code_scanner), label: Text(L('Set up with a PDAO code'))),
                    const LangToggle(),
                  ]),
                ]),
              ),
            ),
          ),
        ]),
      ),
    );
  }
}

/// Short privacy and safety notice before first use (read aloud for blind users).
class ConsentScreen extends StatefulWidget {
  const ConsentScreen({super.key});

  @override
  State<ConsentScreen> createState() => _ConsentScreenState();
}

class _ConsentScreenState extends State<ConsentScreen> {
  @override
  void initState() {
    super.initState();
    if (AppState.I.profile == Profile.blind) {
      Future.delayed(const Duration(milliseconds: 900), () {
        Output.speak('${L('Gabay uses the camera and microphone on your phone. Nothing is uploaded: detection runs on the phone.')} ${L('Gabay supports your white cane. It does not replace it.')} ${L('The button to agree is at the bottom.')}', force: true);
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: AppState.I,
      builder: (context, _) => Scaffold(
        appBar: AppBar(leading: const BackPill(), leadingWidth: 132, actions: const [LangToggle()], title: Text(L('Before you start'))),
        body: ListView(padding: const EdgeInsets.all(20), children: [
          Container(
            padding: const EdgeInsets.all(20),
            decoration: BoxDecoration(color: GabayColors.card, borderRadius: BorderRadius.circular(22), border: Border.all(color: GabayColors.line, width: 2)),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(L('Gabay uses the camera and microphone on your phone. Nothing is uploaded: detection runs on the phone.'), style: const TextStyle(fontSize: 20, height: 1.35)),
              const SizedBox(height: 14),
              Text(L('Gabay supports your white cane. It does not replace it.'), style: const TextStyle(fontSize: 20, height: 1.35, fontWeight: FontWeight.w800)),
            ]),
          ),
          const SizedBox(height: 18),
          FilledButton(
            onPressed: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => const TutorialScreen(firstTime: true))),
            child: Text(L('I understand')),
          ),
        ]),
      ),
    );
  }
}
