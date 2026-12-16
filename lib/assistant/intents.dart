import '../core/app_state.dart';
import '../core/profiles.dart';

/// Everything the assistant can do.
enum Act {
  open, // open a module
  back,
  home,
  stop,
  help,
  time,
  date,
  where,
  goTo, // guide to a saved place
  savePlace,
  listPlaces,
  callCaregiver,
  sos,
  langFil,
  langEn,
  biggerText,
  smallerText,
  themeDark,
  themeLight,
  themeContrast,
  speakTapsOn,
  speakTapsOff,
  setName,
  whoAreYou,
  greeting,
  thanks,
  repeat,
  settings,
  practice,
  tutorial,
  cancel,
  yes,
  unknown,
}

class VoiceIntent {
  final Act act;
  final Module? module;
  final SavedPlace? place;
  final String? text; // a name or place name the user said
  const VoiceIntent(this.act, {this.module, this.place, this.text});
  @override
  String toString() => 'VoiceIntent($act, $module, ${place?.name}, $text)';
}

/// Understands what the user said. Works offline, in English, Tagalog or Taglish,
/// and forgives small speech-recognition mistakes ("basahim" still means "basahin").
class IntentParser {
  static String normalize(String s) => s
      .toLowerCase()
      .replaceAll(RegExp(r"[^a-z0-9ñ\s']"), ' ')
      .replaceAll('ñ', 'n')
      .replaceAll(RegExp(r'\s+'), ' ')
      .trim();

  static const moduleWords = <Module, List<String>>{
    Module.sight: ['lakad', 'maglakad', 'walk', 'walking', 'sight', 'obstacle', 'obstacles', 'harang', 'mata'],
    Module.sweep: ['sweep', 'scan', 'hanapin', 'hanap', 'search'],
    Module.touch: ['touch', 'kapa', 'kapain', 'hawak', 'explore', 'feel'],
    Module.read: ['basa', 'basahin', 'read', 'reading', 'text', 'sulat', 'nakasulat', 'label', 'sign', 'karatula'],
    Module.scene: ['ilarawan', 'describe', 'description', 'scene', 'paligid', 'surroundings', 'around', 'harap', 'front'],
    Module.color: ['kulay', 'color', 'colour', 'liwanag', 'light', 'dark', 'madilim'],
    Module.peso: ['pera', 'peso', 'pesos', 'money', 'piso', 'bill', 'bills', 'cash', 'magkano'],
    Module.nav: ['daan', 'navigate', 'navigation', 'direksyon', 'direction', 'directions', 'compass', 'route'],
    Module.sound: ['tunog', 'sound', 'sounds', 'caption', 'captions', 'pakinig', 'marinig', 'listen', 'hear'],
    Module.talk: ['morse', 'mensahe', 'message', 'talk', 'usap', 'kausap'],
    Module.calm: ['kalma', 'calm', 'breathe', 'breathing', 'hinga', 'relax', 'anxious', 'kabado'],
    Module.sensor: ['sensor', 'gas', 'usok', 'smoke', 'init', 'temperature'],
  };

  static VoiceIntent parse(String raw, {Act? expecting}) {
    final t = normalize(raw);
    final words = t.split(' ').where((w) => w.isNotEmpty).toList();
    bool has(List<String> keys) => keys.any((k) => k.contains(' ') ? t.contains(k) : words.any((w) => w == k || _close(w, k)));

    if (t.isEmpty) return const VoiceIntent(Act.unknown);

    // Answers to a question the assistant just asked.
    if (expecting == Act.goTo) {
      final p = findPlace(t);
      if (p != null) return VoiceIntent(Act.goTo, place: p);
    }
    if (expecting == Act.savePlace && !has(_cancelW)) return VoiceIntent(Act.savePlace, text: _clean(raw));
    if (expecting == Act.setName && !has(_cancelW)) return VoiceIntent(Act.setName, text: _clean(raw));

    // Safety first.
    if (has(['sos', 'saklolo', 'emergency', 'emerhensya', 'help me', 'tulungan mo ako', 'tulungan niyo ako', 'tulong tulong'])) return const VoiceIntent(Act.sos);
    if (has(_cancelW)) return const VoiceIntent(Act.cancel);
    if (has(['call', 'tawagan', 'tumawag', 'tawag']) && (has(['caregiver', 'tagapag alaga', 'bantay', 'family', 'pamilya', 'nanay', 'tatay', 'mama', 'papa']) || words.length <= 2)) {
      return const VoiceIntent(Act.callCaregiver);
    }

    // Personal.
    final name = _after(t, ['my name is', 'call me', 'ako si', 'pangalan ko ay', 'pangalan ko', 'tawagin mo akong', 'tawagin mo ako']);
    if (name != null) return VoiceIntent(Act.setName, text: name);
    if (has(['who are you', 'what are you', 'sino ka', 'ano ka', 'your name', 'pangalan mo'])) return const VoiceIntent(Act.whoAreYou);
    if (has(['thank you', 'thanks', 'salamat', 'maraming salamat'])) return const VoiceIntent(Act.thanks);

    // Places.
    final saveName = _after(t, ['save this place as', 'save this as', 'remember this place as', 'save location as', 'i save ito bilang', 'isave ito bilang', 'itago ito bilang', 'save ito bilang']);
    if (saveName != null) return VoiceIntent(Act.savePlace, text: saveName);
    if (has(['save this place', 'save location', 'save my location', 'remember this place', 'i save ang lugar', 'itago ang lugar', 'save place'])) return const VoiceIntent(Act.savePlace);
    if (has(['my places', 'saved places', 'list places', 'mga lugar', 'listahan ng lugar', 'anong mga lugar'])) return const VoiceIntent(Act.listPlaces);
    if (has(['where am i', 'nasaan ako', 'saan ako', 'asan ako', 'my location', 'lokasyon ko'])) return const VoiceIntent(Act.where);
    final dest = _after(t, ['take me to', 'guide me to', 'bring me to', 'go to', 'navigate to', 'directions to', 'way to', 'dalhin mo ako sa', 'dalhin mo ako', 'samahan mo ako sa', 'pumunta sa', 'punta sa', 'papunta sa', 'gabayan mo ako sa', 'gabayan mo ako papunta sa']);
    if (dest != null) {
      final p = findPlace(dest);
      return VoiceIntent(Act.goTo, place: p, text: dest);
    }
    final named = findPlace(t);
    if (named != null && has(['go', 'punta', 'uwi', 'home', 'guide', 'gabay', 'take', 'dalhin', 'way', 'papunta'])) return VoiceIntent(Act.goTo, place: named);

    // Time.
    if (has(['what time', 'anong oras', 'oras na', 'time is it', 'the time', 'oras'])) return const VoiceIntent(Act.time);
    if (has(['what day', 'date', 'anong araw', 'petsa', 'today', 'ngayon araw', 'anong petsa'])) return const VoiceIntent(Act.date);

    // Settings by voice.
    if (has(['tagalog', 'filipino', 'pilipino', 'magtagalog'])) return const VoiceIntent(Act.langFil);
    if (has(['english', 'ingles', 'inglis'])) return const VoiceIntent(Act.langEn);
    if (has(['bigger', 'larger', 'lakihan', 'palakihin', 'mas malaki', 'zoom in']) && !has(['volume'])) return const VoiceIntent(Act.biggerText);
    if (has(['smaller', 'liitan', 'paliitin', 'mas maliit', 'zoom out'])) return const VoiceIntent(Act.smallerText);
    if (has(['high contrast', 'contrast', 'black and yellow'])) return const VoiceIntent(Act.themeContrast);
    if (has(['dark mode', 'night mode', 'dark theme', 'madilim na tema'])) return const VoiceIntent(Act.themeDark);
    if (has(['light mode', 'day mode', 'light theme', 'maliwanag na tema'])) return const VoiceIntent(Act.themeLight);
    if (has(['stop reading buttons', 'stop speaking buttons', 'huwag basahin ang button', 'speak taps off'])) return const VoiceIntent(Act.speakTapsOff);
    if (has(['read buttons', 'speak buttons', 'basahin ang button', 'speak taps on'])) return const VoiceIntent(Act.speakTapsOn);

    // Moving around the app.
    if (has(['go back', 'back', 'bumalik', 'balik', 'return', 'previous'])) return const VoiceIntent(Act.back);
    if (has(['go home', 'home screen', 'main menu', 'menu', 'home', 'umuwi sa home', 'simula'])) return const VoiceIntent(Act.home);
    if (has(['settings', 'setting', 'ayos', 'pagsasaayos', 'options'])) return const VoiceIntent(Act.settings);
    if (has(['tutorial', 'teach me', 'turuan mo ako', 'turuan', 'practice again'])) return const VoiceIntent(Act.tutorial);
    if (has(['practice', 'learn', 'pagsasanay', 'matuto', 'vibration patterns'])) return const VoiceIntent(Act.practice);
    if (has(['repeat', 'again', 'ulitin', 'ulit', 'pakiulit', 'say that again', 'ano ulit'])) return const VoiceIntent(Act.repeat);
    if (has(['what can you do', 'what can i say', 'help', 'tulong', 'commands', 'anong kaya mo', 'paano', 'how to use', 'how do i'])) return const VoiceIntent(Act.help);
    if (has(['stop', 'quiet', 'shut up', 'tumahimik', 'tahimik', 'tama na', 'hinto', 'tigil'])) return const VoiceIntent(Act.stop);
    if (has(['yes', 'oo', 'opo', 'sige', 'okay', 'ok', 'tama'])) return const VoiceIntent(Act.yes);
    if (has(['hello', 'hi', 'hey', 'kumusta', 'kamusta', 'good morning', 'magandang umaga', 'magandang hapon', 'magandang gabi'])) return const VoiceIntent(Act.greeting);

    // A module name anywhere in the sentence ("open lakad", "buksan ang basa", "I want to read this").
    Module? best;
    var bestScore = 0;
    for (final e in moduleWords.entries) {
      for (final k in e.value) {
        final score = words.contains(k) ? 3 : (words.any((w) => _close(w, k)) ? 2 : 0);
        if (score > bestScore) {
          bestScore = score;
          best = e.key;
        }
      }
    }
    // Module titles too (Lakad, Basa, Tunog...).
    for (final e in modules.entries) {
      if (e.key == Module.sos) continue;
      if (t.contains(e.value.title.toLowerCase())) return VoiceIntent(Act.open, module: e.key);
    }
    if (best != null) return VoiceIntent(Act.open, module: best);

    return const VoiceIntent(Act.unknown);
  }

  static const _cancelW = ['cancel', 'never mind', 'nevermind', 'huwag na', 'wag na', 'kanselahin', 'ayoko', 'hindi na'];

  /// Finds a saved place whose name is in the text (or close to it).
  static SavedPlace? findPlace(String text) {
    final t = normalize(text);
    if (t.isEmpty) return null;
    final places = AppState.I.places;
    for (final p in places) {
      if (t.contains(normalize(p.name))) return p;
    }
    final words = t.split(' ');
    for (final p in places) {
      final pw = normalize(p.name).split(' ');
      if (pw.any((x) => x.length >= 3 && words.any((w) => _close(w, x)))) return p;
    }
    // Common synonyms: "bahay" for a place saved as "home", and the reverse.
    const syn = {'bahay': 'home', 'home': 'bahay', 'school': 'paaralan', 'paaralan': 'school', 'eskwela': 'school', 'trabaho': 'work', 'work': 'trabaho', 'simbahan': 'church', 'church': 'simbahan'};
    for (final w in words) {
      final s = syn[w];
      if (s == null) continue;
      for (final p in places) {
        if (normalize(p.name).contains(s)) return p;
      }
    }
    return null;
  }

  /// Text after the first matching phrase, e.g. "take me to *the market*".
  static String? _after(String t, List<String> phrases) {
    for (final ph in phrases) {
      final i = t.indexOf(ph);
      if (i >= 0) {
        final rest = t.substring(i + ph.length).replaceFirst(RegExp(r'^(the|ang|sa|si|ay)\s+'), '').trim();
        if (rest.isNotEmpty) return rest;
      }
    }
    return null;
  }

  static String _clean(String raw) {
    final n = normalize(raw).replaceFirst(RegExp(r'^(it is|its|call it|name it|ang|si|ako si)\s+'), '');
    return n.isEmpty ? n : n[0].toUpperCase() + n.substring(1);
  }

  /// True when two words are the same apart from one small speech-recognition slip.
  static bool _close(String a, String b) {
    if (a == b) return true;
    if (a.length < 4 || b.length < 4) return false;
    if ((a.length - b.length).abs() > 1) return false;
    return _lev(a, b) <= 1;
  }

  static int _lev(String a, String b) {
    var prev = List<int>.generate(b.length + 1, (i) => i);
    for (var i = 1; i <= a.length; i++) {
      final cur = List<int>.filled(b.length + 1, 0)..[0] = i;
      for (var j = 1; j <= b.length; j++) {
        final cost = a[i - 1] == b[j - 1] ? 0 : 1;
        cur[j] = [prev[j] + 1, cur[j - 1] + 1, prev[j - 1] + cost].reduce((x, y) => x < y ? x : y);
      }
      prev = cur;
    }
    return prev[b.length];
  }
}
