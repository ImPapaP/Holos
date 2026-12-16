import 'dart:async';

import 'package:flutter/material.dart';

import '../core/app_state.dart';
import '../core/haptics.dart';
import '../core/l10n.dart';
import '../core/output.dart';
import '../core/profiles.dart';
import '../core/theme.dart';
import '../widgets/back_pill.dart';
import '../widgets/lang_toggle.dart';
import 'home_screen.dart';

class _Step {
  final String title;
  final String desc;
  final List<int> pattern;
  const _Step(this.title, this.desc, this.pattern);
}

/// Guided first-time tutorial. The same lessons, taught through each person's senses:
///  - Blind: Gabay says each meaning, then plays the vibration. Tap once = feel again, tap twice = next.
///  - Deaf: an animated picture of the pattern with text, and Next / Repeat buttons.
///  - Deafblind: vibration only. Tap once = feel again, tap twice = next.
class TutorialScreen extends StatefulWidget {
  final bool firstTime; // true during first setup: finishing goes to Home
  const TutorialScreen({super.key, this.firstTime = false});

  @override
  State<TutorialScreen> createState() => _TutorialScreenState();
}

class _TutorialScreenState extends State<TutorialScreen> {
  int _i = 0;
  int _lit = -1; // which pulse of the picture is lit right now
  final List<Timer> _timers = [];

  static const _closer = [60, 450, 60, 300, 60, 180, 60, 100, 60, 60, 60];

  List<_Step> get _steps {
    final p = AppState.I.profile;
    return [
      const _Step('Something on your left', 'Two short pulses.', Haptics.left),
      const _Step('Something ahead', 'One long pulse.', Haptics.center),
      const _Step('Something on your right', 'Three short pulses.', Haptics.right),
      const _Step('Getting closer', 'Pulses get faster as it gets closer.', _closer),
      const _Step('Danger: vehicle very close', 'A fast burst. Stop and wait.', Haptics.danger),
      if (p != Profile.blind) ...[
        const _Step('Sudden loud sound, like a horn', 'Three long pulses.', Haptics.sudden),
        const _Step('Alarm or siren', 'Five medium pulses.', Haptics.continuous),
      ],
      const _Step('You\'re ready', 'This pattern means Gabay is open and working.', Haptics.logo),
    ];
  }

  bool get _voice => AppState.I.profile == Profile.blind;
  bool get _gestures => AppState.I.profile != Profile.deaf;

  @override
  void initState() {
    super.initState();
    Future.delayed(const Duration(milliseconds: 600), _play);
  }

  void _clear() {
    for (final t in _timers) {
      t.cancel();
    }
    _timers.clear();
  }

  void _play() {
    if (!mounted) return;
    _clear();
    final s = _steps[_i];
    Haptics.play(s.pattern);
    // Light each pulse of the picture in time with the vibration.
    var at = 0;
    for (var k = 0; k < s.pattern.length; k++) {
      final d = s.pattern[k];
      if (k.isEven) {
        final idx = k ~/ 2;
        _timers.add(Timer(Duration(milliseconds: at), () {
          if (mounted) setState(() => _lit = idx);
        }));
        _timers.add(Timer(Duration(milliseconds: at + d), () {
          if (mounted) setState(() => _lit = -1);
        }));
      }
      at += d;
    }
    if (_voice) {
      Output.speak('${L(s.title)}. ${L(s.desc)}${_i == 0 ? ' ${L('Tap once to feel it again. Tap twice for the next one.')}' : ''}', force: true);
    }
  }

  Future<void> _next() async {
    if (_i < _steps.length - 1) {
      setState(() => _i++);
      _play();
      return;
    }
    await _finish();
  }

  Future<void> _finish() async {
    _clear();
    if (widget.firstTime) {
      await AppState.I.setOnboarded(true);
      if (!mounted) return;
      Navigator.of(context).pushAndRemoveUntil(MaterialPageRoute(builder: (_) => const HomeScreen()), (_) => false);
      if (_voice) Output.speak(L('You are ready. This is Home.'), force: true);
    } else {
      Navigator.of(context).maybePop();
    }
  }

  @override
  void dispose() {
    _clear();
    Haptics.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: AppState.I,
      builder: (context, _) {
        final steps = _steps;
        if (_i >= steps.length) _i = steps.length - 1;
        final s = steps[_i];
        final last = _i == steps.length - 1;
        return Scaffold(
          appBar: AppBar(leading: const BackPill(), leadingWidth: 132, actions: const [LangToggle()], title: Text(L('Tutorial'))),
          body: ListView(padding: const EdgeInsets.all(20), children: [
            // Progress dots
            Semantics(
              label: '${L('Step')} ${_i + 1} / ${steps.length}',
              excludeSemantics: true,
              child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                for (var k = 0; k < steps.length; k++)
                  Container(width: 12, height: 12, margin: const EdgeInsets.all(4), decoration: BoxDecoration(shape: BoxShape.circle, color: k == _i ? GabayColors.accent : GabayColors.line)),
              ]),
            ),
            const SizedBox(height: 14),
            GestureDetector(
              onTap: _gestures ? _play : null,
              onDoubleTap: _gestures ? _next : null,
              child: Container(
                padding: const EdgeInsets.fromLTRB(18, 26, 18, 22),
                decoration: BoxDecoration(color: GabayColors.card, borderRadius: BorderRadius.circular(24), border: Border.all(color: GabayColors.line, width: 2)),
                child: Column(children: [
                  Icon(Icons.vibration, size: 84, color: GabayColors.accent),
                  const SizedBox(height: 10),
                  Semantics(liveRegion: true, child: Text(L(s.title), textAlign: TextAlign.center, style: const TextStyle(fontSize: 28, height: 1.15, fontWeight: FontWeight.w800))),
                  const SizedBox(height: 6),
                  Text(L(s.desc), textAlign: TextAlign.center, style: TextStyle(fontSize: 18, color: GabayColors.mute)),
                  const SizedBox(height: 16),
                  // A picture of the pattern: each bar is one pulse, its width is how long it lasts.
                  SizedBox(
                    height: 28,
                    child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                      for (var k = 0; k < s.pattern.length; k++)
                        if (k.isEven)
                          Container(
                            width: (s.pattern[k] / 7).clamp(8, 120).toDouble(),
                            height: 16,
                            decoration: BoxDecoration(borderRadius: BorderRadius.circular(8), color: _lit == k ~/ 2 ? GabayColors.accent : GabayColors.line),
                          )
                        else
                          SizedBox(width: (s.pattern[k] / 14).clamp(3, 40).toDouble()),
                    ]),
                  ),
                ]),
              ),
            ),
            if (_gestures) ...[
              const SizedBox(height: 12),
              Text(L('Tap once to feel it again. Tap twice for the next one.'), textAlign: TextAlign.center, style: TextStyle(fontSize: 17, color: GabayColors.mute)),
            ],
            const SizedBox(height: 16),
            Row(children: [
              Expanded(child: OutlinedButton.icon(onPressed: _play, icon: const Icon(Icons.replay), label: Text(L('Repeat')))),
              const SizedBox(width: 12),
              Expanded(child: FilledButton(onPressed: _next, child: Text(last ? L('Done') : L('Next')))),
            ]),
            const SizedBox(height: 10),
            OutlinedButton(onPressed: _finish, child: Text(L('Skip'))),
          ]),
        );
      },
    );
  }
}
