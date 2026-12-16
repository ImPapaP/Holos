import 'dart:async';
import 'dart:math';

import 'package:flutter/material.dart';
import 'package:geolocator/geolocator.dart';
import 'package:sensors_plus/sensors_plus.dart';
import 'package:speech_to_text/speech_to_text.dart' as stt;
import 'package:url_launcher/url_launcher.dart';

import '../core/app_state.dart';
import '../core/haptics.dart';
import '../core/l10n.dart';
import '../core/output.dart';
import '../core/profiles.dart';
import '../core/router.dart';
import '../core/strings.dart';
import '../core/theme.dart';
import '../screens/practice_screen.dart';
import '../screens/settings_screen.dart';
import '../screens/tutorial_screen.dart';
import '../services/fall_detector.dart';
import 'intents.dart';

enum AState { idle, listening, thinking, speaking }

/// Gabay's personal voice assistant.
/// Open it from the big mic on Home or by shaking the phone twice on any screen,
/// then just say what you need: "Lakad", "basahin mo ito", "take me home", "what time is it", "tulong".
/// It answers out loud (and on screen, large), asks a follow-up question when it needs one,
/// and remembers the user's name. Everything runs on the phone.
class Assistant extends ChangeNotifier {
  Assistant._();
  static final Assistant I = Assistant._();

  final _speech = stt.SpeechToText();
  bool _speechReady = false;
  AState state = AState.idle;
  String heard = '';
  String reply = '';
  bool get isOpen => _route?.isActive ?? false;
  Route? _route;
  Act? _expecting; // the assistant asked a question and waits for this kind of answer
  Timer? _autoClose;
  int _session = 0;

  bool get _fil => S.lang == Lang.fil;
  String get _name => AppState.I.userName;

  // ───────────────────────── open / close

  Future<void> open() async {
    final nav = navKey.currentState;
    if (nav == null) return;
    _autoClose?.cancel();
    if (isOpen) {
      _listen();
      return;
    }
    heard = '';
    reply = '';
    _expecting = null;
    final route = PageRouteBuilder(
      opaque: true,
      transitionDuration: const Duration(milliseconds: 150),
      pageBuilder: (_, __, ___) => const AssistantScreen(),
    );
    _route = route;
    nav.push(route).whenComplete(() {
      if (_route == route) _route = null;
      _stopAll();
    });
    Haptics.play(Haptics.start);
    final greet = _name.isEmpty ? (_fil ? 'Ano ang kailangan mo?' : 'How can I help?') : (_fil ? 'Ano iyon, $_name?' : 'Yes, $_name?');
    await _say(greet);
    _listen();
  }

  void close() {
    _autoClose?.cancel();
    final r = _route;
    if (r != null && r.isActive) navKey.currentState?.removeRoute(r);
    _route = null;
    _stopAll();
  }

  void _stopAll() {
    _session++;
    _autoClose?.cancel();
    try {
      _speech.stop();
    } catch (_) {}
    _set(AState.idle);
  }

  void _set(AState s) {
    state = s;
    notifyListeners();
  }

  Future<void> _say(String text) async {
    reply = text;
    _set(AState.speaking);
    if (AppState.I.out.voice || AppState.I.profile == Profile.deafblind || AppState.I.profile == Profile.blind) {
      await Output.say(text);
    } else {
      Output.lastSpoken = text;
    }
    if (state == AState.speaking) _set(AState.idle);
  }

  // ───────────────────────── listening

  Future<void> _listen() async {
    if (!isOpen) return;
    final session = ++_session;
    if (!_speechReady) {
      _speechReady = await _speech.initialize(onError: (_) {}, onStatus: (_) {});
      if (!_speechReady) {
        await _say(_fil ? 'Hindi available ang voice recognition sa teleponong ito.' : 'Voice recognition is not available on this phone.');
        return;
      }
    }
    heard = '';
    _set(AState.listening);
    Haptics.play(const [60]);
    final done = Completer<String>();
    try {
      await _speech.listen(
        onResult: (r) {
          if (session != _session) return;
          heard = r.recognizedWords;
          notifyListeners();
          if (r.finalResult && !done.isCompleted) done.complete(heard);
        },
        localeId: S.sttLocale,
        listenFor: const Duration(seconds: 8),
        pauseFor: const Duration(milliseconds: 1800),
        listenOptions: stt.SpeechListenOptions(partialResults: true, onDevice: AppState.I.offlineCaptions, cancelOnError: true),
      );
    } catch (_) {
      if (!done.isCompleted) done.complete('');
    }
    final text = await done.future.timeout(const Duration(seconds: 10), onTimeout: () => heard);
    if (session != _session || !isOpen) return;
    try {
      await _speech.stop();
    } catch (_) {}
    if (text.trim().isEmpty) {
      Haptics.play(Haptics.clear);
      await _say(_fil ? 'Wala akong narinig. I-tap ang screen para magsalita ulit.' : 'I didn\'t hear anything. Tap the screen to talk again.');
      _closeLater();
      return;
    }
    _set(AState.thinking);
    await _handle(IntentParser.parse(text, expecting: _expecting));
  }

  /// Closes the assistant after a short quiet time, unless the user taps to talk again.
  void _closeLater([int seconds = 7]) {
    _autoClose?.cancel();
    _autoClose = Timer(Duration(seconds: seconds), () {
      if (state == AState.idle) close();
    });
  }

  Future<void> _ask(String question, Act expecting) async {
    _expecting = expecting;
    await _say(question);
    _listen();
  }

  /// Says a short confirmation, closes, then opens the module.
  Future<void> _go(String confirm, VoidCallback action) async {
    _expecting = null;
    Haptics.play(Haptics.gentle);
    reply = confirm;
    notifyListeners();
    close();
    action();
    await Output.say(confirm);
  }

  // ───────────────────────── doing things

  Future<void> _handle(VoiceIntent it) async {
    final fil = _fil;
    final expected = _expecting;
    _expecting = null;
    switch (it.act) {
      case Act.open:
        final m = it.module!;
        final title = L(modules[m]!.title);
        await _go(fil ? 'Binubuksan ang $title.' : 'Opening $title.', () => AppRouter.open(m));
      case Act.sos:
        await _go(fil ? 'Magpapadala ng SOS. Pindutin nang matagal para kanselahin.' : 'Starting SOS. Press and hold to cancel.', () => AppRouter.open(Module.sos, countdownSos: true));
      case Act.callCaregiver:
        final phone = AppState.I.caregiverPhone;
        if (phone.isEmpty) {
          await _say(fil ? 'Wala pang naka-save na caregiver. Idagdag sila sa Settings.' : 'No caregiver is saved yet. Add one in Settings.');
          _closeLater();
        } else {
          final who = AppState.I.caregiverName.isEmpty ? (fil ? 'ang caregiver mo' : 'your caregiver') : AppState.I.caregiverName;
          await _go(fil ? 'Tinatawagan si $who.' : 'Calling $who.', () => launchUrl(Uri(scheme: 'tel', path: phone)));
        }
      case Act.back:
        await _go(fil ? 'Bumabalik.' : 'Going back.', AppRouter.back);
      case Act.home:
        await _go(fil ? 'Home.' : 'Home.', AppRouter.home);
      case Act.settings:
        await _go('Settings.', () => AppRouter.push(const SettingsScreen()));
      case Act.practice:
        await _go(fil ? 'Pagsasanay ng mga vibration.' : 'Practice vibration patterns.', () => AppRouter.push(const PracticeScreen()));
      case Act.tutorial:
        await _go(fil ? 'Tutorial.' : 'Starting the tutorial.', () => AppRouter.push(const TutorialScreen()));
      case Act.stop:
        await Output.stopSpeech();
        Haptics.cancel();
        close();
      case Act.cancel:
        await _say(fil ? 'Sige, kinansela.' : 'Okay, cancelled.');
        _closeLater(3);
      case Act.repeat:
        final last = Output.lastSpoken;
        await _say(last.isEmpty ? (fil ? 'Wala pa akong nasabi.' : 'I haven\'t said anything yet.') : last);
        _closeLater();
      case Act.help:
        await _say(fil
            ? 'Puwede mong sabihin: Lakad, Basahin, Ilarawan, Pera, o Tunog para magbukas ng module. Dalhin mo ako sa bahay. Nasaan ako. Anong oras na. I-save ito bilang palengke. Tawagan ang caregiver. Tulungan mo ako, para sa SOS. Tagalog o English. Lakihan ang letra. Bumalik. Ulitin. Para kausapin ako kahit saan, alugin ang telepono nang dalawang beses.'
            : 'You can say: Lakad, Read, Describe, Money, or Sound to open a module. Take me home. Where am I. What time is it. Save this place as market. Call my caregiver. Help me, for SOS. English or Tagalog. Bigger text. Go back. Repeat. To talk to me from any screen, shake the phone twice.');
        _closeLater(10);
      case Act.time:
        final n = DateTime.now();
        final h12 = n.hour % 12 == 0 ? 12 : n.hour % 12;
        final mm = n.minute.toString().padLeft(2, '0');
        final part = fil ? (n.hour < 12 ? 'ng umaga' : (n.hour < 18 ? 'ng hapon' : 'ng gabi')) : (n.hour < 12 ? 'AM' : 'PM');
        await _say(fil ? 'Alas $h12:$mm $part.' : 'It is $h12:$mm $part.');
        _closeLater();
      case Act.date:
        final n = DateTime.now();
        const en = ['Monday', 'Tuesday', 'Wednesday', 'Thursday', 'Friday', 'Saturday', 'Sunday'];
        const tl = ['Lunes', 'Martes', 'Miyerkules', 'Huwebes', 'Biyernes', 'Sabado', 'Linggo'];
        const mEn = ['January', 'February', 'March', 'April', 'May', 'June', 'July', 'August', 'September', 'October', 'November', 'December'];
        const mTl = ['Enero', 'Pebrero', 'Marso', 'Abril', 'Mayo', 'Hunyo', 'Hulyo', 'Agosto', 'Setyembre', 'Oktubre', 'Nobyembre', 'Disyembre'];
        await _say(fil ? 'Ngayon ay ${tl[n.weekday - 1]}, ${n.day} ng ${mTl[n.month - 1]}.' : 'Today is ${en[n.weekday - 1]}, ${mEn[n.month - 1]} ${n.day}.');
        _closeLater();
      case Act.where:
        await _where();
        _closeLater(9);
      case Act.listPlaces:
        final ps = AppState.I.places;
        await _say(ps.isEmpty
            ? (fil ? 'Wala ka pang naka-save na lugar. Sabihin: i-save ito bilang bahay.' : 'You have no saved places yet. Say: save this place as home.')
            : (fil ? 'Ang mga lugar mo: ${ps.map((p) => p.name).join(', ')}.' : 'Your places are: ${ps.map((p) => p.name).join(', ')}.'));
        _closeLater();
      case Act.goTo:
        final p = it.place;
        if (p != null) {
          await _go(fil ? 'Gagabayan kita papunta sa ${p.name}.' : 'Guiding you to ${p.name}.', () => AppRouter.open(Module.nav, place: p));
        } else if (AppState.I.places.isEmpty) {
          await _say(fil
              ? 'Wala ka pang naka-save na lugar. Kapag nandoon ka na, sabihin: i-save ito bilang ${it.text ?? 'bahay'}.'
              : 'You have no saved places yet. When you are there, say: save this place as ${it.text ?? 'home'}.');
          _closeLater(9);
        } else {
          final names = AppState.I.places.map((p) => p.name).join(', ');
          await _ask(fil ? 'Saan ka pupunta? Ang mga lugar mo: $names.' : 'Where to? Your places are: $names.', Act.goTo);
        }
      case Act.savePlace:
        final name = it.text;
        if (name == null || name.isEmpty) {
          await _ask(fil ? 'Anong pangalan ng lugar na ito?' : 'What should I call this place?', Act.savePlace);
        } else {
          await _savePlace(name);
          _closeLater();
        }
      case Act.langFil:
        await AppState.I.setLang(Lang.fil);
        await _say('Sige, Tagalog na tayo.');
        _closeLater();
      case Act.langEn:
        await AppState.I.setLang(Lang.en);
        await _say('Okay, English it is.');
        _closeLater();
      case Act.biggerText:
        const steps = [1.0, 1.15, 1.35, 1.6];
        final next = steps.firstWhere((s) => s > AppState.I.textScale + 0.01, orElse: () => steps.last);
        await AppState.I.setTextScale(next);
        await _say(next == steps.last && AppState.I.textScale == steps.last ? (fil ? 'Pinakamalaki na ang letra.' : 'Text is now at the largest size.') : (fil ? 'Nilakihan ang letra.' : 'Text is bigger now.'));
        _closeLater();
      case Act.smallerText:
        const steps = [1.0, 1.15, 1.35, 1.6];
        final next = steps.lastWhere((s) => s < AppState.I.textScale - 0.01, orElse: () => steps.first);
        await AppState.I.setTextScale(next);
        await _say(fil ? 'Pinaliit ang letra.' : 'Text is smaller now.');
        _closeLater();
      case Act.themeDark:
        // Changing the theme rebuilds the app, so close the assistant first.
        await _go(fil ? 'Madilim na tema.' : 'Dark theme on.', () => AppState.I.setTheme('night'));
      case Act.themeLight:
        // Changing the theme rebuilds the app, so close the assistant first.
        await _go(fil ? 'Maliwanag na tema.' : 'Light theme on.', () => AppState.I.setTheme('day'));
      case Act.themeContrast:
        // Changing the theme rebuilds the app, so close the assistant first.
        await _go(fil ? 'High contrast na tema: dilaw sa itim.' : 'High contrast theme on: yellow on black.', () => AppState.I.setTheme('contrast'));
      case Act.speakTapsOn:
        await AppState.I.setFlag('speakTaps', true);
        await _say(fil ? 'Babasahin ko ang bawat button na pipindutin mo.' : 'I will read each button you tap.');
        _closeLater();
      case Act.speakTapsOff:
        await AppState.I.setFlag('speakTaps', false);
        await _say(fil ? 'Hindi ko na babasahin ang mga button.' : 'I will stop reading buttons.');
        _closeLater();
      case Act.setName:
        final n = it.text?.trim() ?? '';
        if (n.isEmpty) {
          await _ask(fil ? 'Ano ang pangalan mo?' : 'What is your name?', Act.setName);
        } else {
          final nice = n.split(' ').map((w) => w.isEmpty ? w : w[0].toUpperCase() + w.substring(1)).join(' ');
          await AppState.I.setUserName(nice);
          await _say(fil ? 'Ikinagagalak kitang makilala, $nice. Tatandaan ko iyan.' : 'Nice to meet you, $nice. I\'ll remember that.');
          _closeLater();
        }
      case Act.whoAreYou:
        await _say(fil
            ? 'Ako si Gabay, ang iyong personal na assistant. Tutulungan kitang gamitin ang app gamit ang boses mo.${_name.isEmpty ? ' Ano ang pangalan mo?' : ''}'
            : 'I\'m Gabay, your personal assistant. I help you use the app with your voice.${_name.isEmpty ? ' What is your name?' : ''}');
        if (_name.isEmpty) {
          _expecting = Act.setName;
          _listen();
        } else {
          _closeLater();
        }
      case Act.greeting:
        await _say(fil ? 'Kumusta${_name.isEmpty ? '' : ', $_name'}! Ano ang maitutulong ko?' : 'Hello${_name.isEmpty ? '' : ', $_name'}! What can I do for you?');
        _listen();
      case Act.thanks:
        await _say(fil ? 'Walang anuman${_name.isEmpty ? '' : ', $_name'}.' : 'You\'re welcome${_name.isEmpty ? '' : ', $_name'}.');
        _closeLater(3);
      case Act.yes:
        await _say(fil ? 'Ano ang gusto mong gawin?' : 'What would you like to do?');
        _listen();
      case Act.unknown:
        if (expected == Act.goTo) {
          await _ask(fil ? 'Hindi ko nakita ang lugar na iyon. Sabihin ulit ang pangalan, o sabihing kanselahin.' : 'I couldn\'t find that place. Say the name again, or say cancel.', Act.goTo);
        } else {
          Haptics.play(Haptics.clear);
          await _say(fil ? 'Pasensya, hindi ko naintindihan. Sabihin ang "tulong" para malaman ang mga puwede mong sabihin.' : 'Sorry, I didn\'t get that. Say "help" to hear what you can say.');
          _closeLater();
        }
    }
  }

  Future<Position?> _position() async {
    try {
      var perm = await Geolocator.checkPermission();
      if (perm == LocationPermission.denied) perm = await Geolocator.requestPermission();
      if (perm == LocationPermission.denied || perm == LocationPermission.deniedForever) return null;
      return await Geolocator.getCurrentPosition(locationSettings: const LocationSettings(accuracy: LocationAccuracy.high)).timeout(const Duration(seconds: 12));
    } catch (_) {
      return null;
    }
  }

  Future<void> _savePlace(String name) async {
    final fil = _fil;
    reply = fil ? 'Kinukuha ang lokasyon…' : 'Getting your location…';
    notifyListeners();
    final p = await _position();
    if (p == null) {
      await _say(fil ? 'Hindi ko makuha ang lokasyon mo. Buksan ang location at subukan ulit.' : 'I couldn\'t get your location. Turn on location and try again.');
      return;
    }
    final places = [...AppState.I.places.where((x) => x.name.toLowerCase() != name.toLowerCase()), SavedPlace(name, p.latitude, p.longitude)];
    await AppState.I.savePlaces(places);
    Haptics.play(Haptics.logo);
    await _say(fil ? 'Na-save ko ang lugar na ito bilang $name. Sabihin "dalhin mo ako sa $name" para bumalik dito.' : 'Saved this place as $name. Say "take me to $name" to come back here.');
  }

  Future<void> _where() async {
    final fil = _fil;
    reply = fil ? 'Hinahanap ka…' : 'Finding you…';
    notifyListeners();
    final p = await _position();
    if (p == null) {
      await _say(fil ? 'Hindi ko makuha ang lokasyon mo ngayon.' : 'I can\'t get your location right now.');
      return;
    }
    final places = AppState.I.places;
    if (places.isEmpty) {
      await _say(fil
          ? 'Nakuha ko ang lokasyon mo, pero wala ka pang naka-save na lugar para ihambing. Sabihin: i-save ito bilang bahay.'
          : 'I have your location, but there are no saved places to compare it with yet. Say: save this place as home.');
      return;
    }
    SavedPlace? near;
    var best = double.infinity;
    for (final pl in places) {
      final d = Geolocator.distanceBetween(p.latitude, p.longitude, pl.lat, pl.lon);
      if (d < best) {
        best = d;
        near = pl;
      }
    }
    final dist = best < 1000 ? '${(best / 10).round() * 10} ${fil ? 'metro' : 'meters'}' : '${(best / 1000).toStringAsFixed(1)} ${fil ? 'kilometro' : 'kilometers'}';
    final n = near!;
    if (best < 25) {
      await _say(fil ? 'Nandito ka sa ${n.name}.' : 'You are at ${n.name}.');
      return;
    }
    final dir = _compass(Geolocator.bearingBetween(p.latitude, p.longitude, n.lat, n.lon));
    await _say(fil
        ? 'Ang pinakamalapit mong lugar ay ${n.name}, mga $dist sa $dir. Sabihin "dalhin mo ako sa ${n.name}" para magabayan.'
        : 'Your nearest saved place is ${n.name}, about $dist to the $dir. Say "take me to ${n.name}" to be guided.');
  }

  String _compass(double bearing) {
    final b = (bearing + 360) % 360;
    final i = ((b + 22.5) ~/ 45) % 8;
    return (_fil
        ? const ['hilaga', 'hilagang-silangan', 'silangan', 'timog-silangan', 'timog', 'timog-kanluran', 'kanluran', 'hilagang-kanluran']
        : const ['north', 'northeast', 'east', 'southeast', 'south', 'southwest', 'west', 'northwest'])[i];
  }

  // ───────────────────────── shake to talk

  StreamSubscription<AccelerometerEvent>? _shakeSub;
  final List<DateTime> _shakes = [];
  DateTime _lastTrigger = DateTime.fromMillisecondsSinceEpoch(0);

  /// Two strong shakes within a second opens the assistant from any screen.
  void syncShake() {
    if (AppState.I.shakeToTalk && AppState.I.profile != null) {
      _shakeSub ??= accelerometerEventStream(samplingPeriod: SensorInterval.gameInterval).listen(_onAccel, onError: (_) {});
    } else {
      _shakeSub?.cancel();
      _shakeSub = null;
    }
  }

  void _onAccel(AccelerometerEvent e) {
    final g = sqrt(e.x * e.x + e.y * e.y + e.z * e.z) / 9.81;
    if (g < 2.6) return;
    final now = DateTime.now();
    FallDetector.I.suppressUntil = now.add(const Duration(seconds: 4));
    if (_shakes.isNotEmpty && now.difference(_shakes.last).inMilliseconds < 180) return; // same shake
    _shakes.add(now);
    _shakes.removeWhere((t) => now.difference(t).inMilliseconds > 1100);
    if (_shakes.length >= 2 && now.difference(_lastTrigger).inSeconds > 3) {
      _shakes.clear();
      _lastTrigger = now;
      open();
    }
  }
}

/// Full-screen talk view: big and simple, with everything also spoken.
/// Tap anywhere to talk again. Back closes it.
class AssistantScreen extends StatelessWidget {
  const AssistantScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final a = Assistant.I;
    return ListenableBuilder(
      listenable: a,
      builder: (context, _) {
        final fil = S.lang == Lang.fil;
        final listening = a.state == AState.listening;
        final statusText = switch (a.state) {
          AState.listening => fil ? 'Nakikinig…' : 'Listening…',
          AState.thinking => fil ? 'Iniisip…' : 'Thinking…',
          AState.speaking => fil ? 'Nagsasalita…' : 'Speaking…',
          AState.idle => fil ? 'I-tap kahit saan para magsalita' : 'Tap anywhere to talk',
        };
        return Scaffold(
          backgroundColor: GabayColors.bg,
          body: SafeArea(
            child: Semantics(
              button: true,
              label: '$statusText. ${a.reply}',
              child: InkWell(
                onTap: () {
                  if (a.state != AState.listening) a.open();
                },
                child: Padding(
                  padding: const EdgeInsets.all(20),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Row(children: [
                        Semantics(
                          button: true,
                          label: L('Close'),
                          excludeSemantics: true,
                          child: OutlinedButton.icon(
                            style: OutlinedButton.styleFrom(minimumSize: const Size(130, 56)),
                            onPressed: a.close,
                            icon: const Icon(Icons.close_rounded, size: 30),
                            label: Text(L('Close')),
                          ),
                        ),
                        const Spacer(),
                        Text('Gabay', style: TextStyle(fontSize: 26, fontWeight: FontWeight.w900, color: GabayColors.accent)),
                      ]),
                      const Spacer(),
                      Center(child: _Mic(listening: listening, thinking: a.state == AState.thinking)),
                      const SizedBox(height: 22),
                      Text(statusText, textAlign: TextAlign.center, style: TextStyle(fontSize: 24, fontWeight: FontWeight.w800, color: listening ? GabayColors.accent : GabayColors.mute)),
                      const SizedBox(height: 18),
                      if (a.heard.isNotEmpty)
                        Text('“${a.heard}”', textAlign: TextAlign.center, style: TextStyle(fontSize: 22, fontStyle: FontStyle.italic, color: GabayColors.mute)),
                      const SizedBox(height: 14),
                      if (a.reply.isNotEmpty)
                        Container(
                          padding: const EdgeInsets.all(20),
                          decoration: BoxDecoration(color: GabayColors.card, borderRadius: BorderRadius.circular(22), border: Border.all(color: GabayColors.line, width: 2)),
                          child: Semantics(
                            liveRegion: true,
                            child: Text(a.reply, textAlign: TextAlign.center, style: TextStyle(fontSize: 26, height: 1.3, fontWeight: FontWeight.w700, color: GabayColors.ink)),
                          ),
                        ),
                      const Spacer(),
                      Text(fil ? 'Subukan: "Lakad", "Basahin", "Dalhin mo ako sa bahay", "Anong oras na", "Tulong"' : 'Try: "Lakad", "Read this", "Take me home", "What time is it", "Help"',
                          textAlign: TextAlign.center, style: TextStyle(fontSize: 16, color: GabayColors.mute)),
                    ],
                  ),
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}

class _Mic extends StatefulWidget {
  final bool listening;
  final bool thinking;
  const _Mic({required this.listening, required this.thinking});

  @override
  State<_Mic> createState() => _MicState();
}

class _MicState extends State<_Mic> with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(vsync: this, duration: const Duration(milliseconds: 900))..repeat(reverse: true);

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final still = GabayThemes.current.still || MediaQuery.of(context).disableAnimations;
    return AnimatedBuilder(
      animation: _c,
      builder: (context, _) {
        final grow = widget.listening && !still ? _c.value * 26 : 0.0;
        return Container(
          width: 170 + grow,
          height: 170 + grow,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            color: widget.listening ? GabayColors.accent : GabayColors.card,
            border: Border.all(color: GabayColors.accent, width: 6),
          ),
          child: widget.thinking
              ? Padding(padding: const EdgeInsets.all(50), child: CircularProgressIndicator(strokeWidth: 8, color: GabayColors.accent))
              : Icon(Icons.mic_rounded, size: 96, color: widget.listening ? GabayColors.onAccent : GabayColors.accent),
        );
      },
    );
  }
}
