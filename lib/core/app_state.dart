import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'profiles.dart';
import 'strings.dart';
import 'theme.dart';

/// App-wide settings, saved on the phone.
class AppState extends ChangeNotifier {
  AppState._();
  static final AppState I = AppState._();

  late SharedPreferences _prefs;

  Profile? profile;
  Lang lang = Lang.en;
  String caregiverName = '';
  String userName = '';

  /// True once first-time setup (profile, consent, tutorial) is finished.
  bool onboarded = false;

  /// Set when a PDAO (or caregiver) set this phone up with a setup QR code.
  String managedBy = '';
  String managedName = '';
  String managedAt = '';
  bool shakeToTalk = true;
  String caregiverPhone = '';
  bool fallDetection = false;
  double soundSensitivity = 0; // -15 (less sensitive) .. +15 (more sensitive)

  bool testMode = false;
  double textScale = 1.15; // 1.0 normal, 1.15 large, 1.35 larger, 1.6 largest
  bool simpleHome = true;
  bool speakTaps = false;
  bool speedBoost = false;
  bool offlineCaptions = false;
  String geminiKey = '';
  String geminiModel = 'gemini-2.5-flash';
  List<SavedPlace> places = [];

  /// 'auto' or a palette id (night, contrast, day, cb, calm).
  String themeChoice = 'auto';

  /// Palette Auto mode picked from the light sensor at launch.
  String autoPick = 'night';

  GabayPalette get palette => GabayThemes.byId(themeChoice == 'auto' ? autoPick : themeChoice);

  Outputs get out => profiles[profile ?? Profile.loss]!.out;

  Future<void> load() async {
    _prefs = await SharedPreferences.getInstance();
    final p = _prefs.getInt('profile');
    profile = (p == null || p >= Profile.values.length) ? null : Profile.values[p];
    lang = Lang.values[(_prefs.getInt('lang') ?? 0).clamp(0, Lang.values.length - 1)];
    S.lang = lang;
    caregiverName = _prefs.getString('cgName') ?? '';
    userName = _prefs.getString('userName') ?? '';
    onboarded = _prefs.getBool('onboarded') ?? (profile != null); // older installs are already set up
    managedBy = _prefs.getString('managedBy') ?? '';
    managedName = _prefs.getString('managedName') ?? '';
    managedAt = _prefs.getString('managedAt') ?? '';
    shakeToTalk = _prefs.getBool('shakeToTalk') ?? true;
    caregiverPhone = _prefs.getString('cgPhone') ?? '';
    fallDetection = _prefs.getBool('fall') ?? false;
    soundSensitivity = _prefs.getDouble('sens') ?? 0;
    themeChoice = _prefs.getString('theme') ?? 'auto';
    testMode = _prefs.getBool('testMode') ?? false;
    textScale = _prefs.getDouble('textScale') ?? 1.15;
    simpleHome = _prefs.getBool('simpleHome') ?? true;
    speakTaps = _prefs.getBool('speakTaps') ?? (profile == Profile.blind);
    speedBoost = _prefs.getBool('speedBoost') ?? false;
    offlineCaptions = _prefs.getBool('offlineCaptions') ?? false;
    geminiKey = _prefs.getString('geminiKey') ?? '';
    geminiModel = _prefs.getString('geminiModel') ?? 'gemini-2.5-flash';
    try {
      places = (jsonDecode(_prefs.getString('places') ?? '[]') as List).map((e) => SavedPlace.fromJson(e as Map<String, dynamic>)).toList();
    } catch (_) {
      places = [];
    }
    GabayThemes.current = palette;
  }

  void setAutoPick(String id) {
    autoPick = id;
    GabayThemes.current = palette;
    notifyListeners();
  }

  Future<void> setTheme(String choice) async {
    themeChoice = choice;
    GabayThemes.current = palette;
    await _prefs.setString('theme', choice);
    notifyListeners();
  }

  Future<void> setProfile(Profile? p) async {
    profile = p;
    if (p == null) {
      await _prefs.remove('profile');
    } else {
      await _prefs.setInt('profile', p.index);
    }
    notifyListeners();
  }

  Future<void> setLang(Lang l) async {
    lang = l;
    S.lang = l;
    await _prefs.setInt('lang', l.index);
    notifyListeners();
  }

  Future<void> setOnboarded(bool v) async {
    onboarded = v;
    await _prefs.setBool('onboarded', v);
    notifyListeners();
  }

  /// Applies settings from a PDAO setup QR code. Returns false if the code is not a Gabay setup code.
  /// Format: "GABAY1:" + base64url(JSON) with any of
  /// {org, name, profile, theme, textScale, lang, sensitivity, speakTaps, caregiverName, caregiverPhone}.
  Future<bool> applySetupCode(String raw) async {
    final text = raw.trim();
    if (!text.startsWith('GABAY1:')) return false;
    Map<String, dynamic> m;
    try {
      m = jsonDecode(utf8.decode(base64Url.decode(base64Url.normalize(text.substring(7))))) as Map<String, dynamic>;
    } catch (_) {
      return false;
    }
    final p = Profile.values.where((x) => x.name == m['profile']).firstOrNull;
    if (p == null) return false;
    profile = p;
    await _prefs.setInt('profile', p.index);
    if (m['theme'] is String && ['auto', 'night', 'contrast', 'day', 'cb', 'calm'].contains(m['theme'])) {
      themeChoice = m['theme'];
      await _prefs.setString('theme', themeChoice);
    }
    if (m['textScale'] is num) {
      textScale = (m['textScale'] as num).toDouble().clamp(1.0, 1.6);
      await _prefs.setDouble('textScale', textScale);
    }
    if (m['lang'] == 'tl' || m['lang'] == 'fil') {
      lang = Lang.fil;
    } else if (m['lang'] == 'en') {
      lang = Lang.en;
    }
    S.lang = lang;
    await _prefs.setInt('lang', lang.index);
    if (m['sensitivity'] is num) {
      soundSensitivity = (m['sensitivity'] as num).toDouble().clamp(-15, 15);
      await _prefs.setDouble('sens', soundSensitivity);
    }
    speakTaps = m['speakTaps'] is bool ? m['speakTaps'] as bool : p == Profile.blind;
    await _prefs.setBool('speakTaps', speakTaps);
    if (m['caregiverPhone'] is String) {
      caregiverName = (m['caregiverName'] ?? '').toString();
      caregiverPhone = m['caregiverPhone'];
      await _prefs.setString('cgName', caregiverName);
      await _prefs.setString('cgPhone', caregiverPhone);
    }
    final name = (m['name'] ?? '').toString().trim();
    if (name.isNotEmpty) {
      userName = name.split(' ').first;
      await _prefs.setString('userName', userName);
    }
    managedBy = (m['org'] ?? 'PDAO').toString();
    managedName = name;
    final n = DateTime.now();
    managedAt = '${n.year}-${n.month.toString().padLeft(2, '0')}-${n.day.toString().padLeft(2, '0')} ${n.hour.toString().padLeft(2, '0')}:${n.minute.toString().padLeft(2, '0')}';
    await _prefs.setString('managedBy', managedBy);
    await _prefs.setString('managedName', managedName);
    await _prefs.setString('managedAt', managedAt);
    GabayThemes.current = palette;
    notifyListeners();
    return true;
  }

  Future<void> setUserName(String name) async {
    userName = name.trim();
    await _prefs.setString('userName', userName);
    notifyListeners();
  }

  Future<void> setCaregiver(String name, String phone) async {
    caregiverName = name.trim();
    caregiverPhone = phone.trim();
    await _prefs.setString('cgName', caregiverName);
    await _prefs.setString('cgPhone', caregiverPhone);
    notifyListeners();
  }

  Future<void> setFallDetection(bool on) async {
    fallDetection = on;
    await _prefs.setBool('fall', on);
    notifyListeners();
  }

  Future<void> setSoundSensitivity(double v) async {
    soundSensitivity = v;
    await _prefs.setDouble('sens', v);
    notifyListeners();
  }

  Future<void> setFlag(String key, bool v) async {
    switch (key) {
      case 'testMode':
        testMode = v;
      case 'speedBoost':
        speedBoost = v;
      case 'offlineCaptions':
        offlineCaptions = v;
      case 'simpleHome':
        simpleHome = v;
      case 'speakTaps':
        speakTaps = v;
      case 'shakeToTalk':
        shakeToTalk = v;
    }
    await _prefs.setBool(key, v);
    notifyListeners();
  }

  Future<void> setTextScale(double v) async {
    textScale = v;
    await _prefs.setDouble('textScale', v);
    notifyListeners();
  }

  Future<void> setGemini(String key, String model) async {
    geminiKey = key.trim();
    geminiModel = model.trim().isEmpty ? 'gemini-2.5-flash' : model.trim();
    await _prefs.setString('geminiKey', geminiKey);
    await _prefs.setString('geminiModel', geminiModel);
    notifyListeners();
  }

  Future<void> savePlaces(List<SavedPlace> list) async {
    places = list;
    await _prefs.setString('places', jsonEncode(list.map((p) => p.toJson()).toList()));
    notifyListeners();
  }
}

class SavedPlace {
  final String name;
  final double lat, lon;
  const SavedPlace(this.name, this.lat, this.lon);
  Map<String, dynamic> toJson() => {'name': name, 'lat': lat, 'lon': lon};
  factory SavedPlace.fromJson(Map<String, dynamic> j) => SavedPlace(j['name'] as String, (j['lat'] as num).toDouble(), (j['lon'] as num).toDouble());
}
