import 'dart:async';

import 'package:camera/camera.dart';
import 'package:flutter/material.dart';
import 'package:google_mlkit_barcode_scanning/google_mlkit_barcode_scanning.dart';
import 'package:permission_handler/permission_handler.dart';

import '../core/app_state.dart';
import '../core/haptics.dart';
import '../core/l10n.dart';
import '../core/output.dart';
import '../core/theme.dart';
import '../widgets/back_pill.dart';
import '../widgets/lang_toggle.dart';
import 'tutorial_screen.dart';

/// Assisted setup: family or PDAO staff scan the member's setup QR code from the Gabay website.
/// The QR code itself carries the settings (profile, theme, text size, language, sensitivity,
/// caregiver), so this works offline and nobody has to go through menus on the phone.
class SetupScreen extends StatefulWidget {
  const SetupScreen({super.key});

  @override
  State<SetupScreen> createState() => _SetupScreenState();
}

class _SetupScreenState extends State<SetupScreen> {
  CameraController? _cam;
  final _scanner = BarcodeScanner(formats: [BarcodeFormat.qrCode]);
  Timer? _loop;
  bool _busy = false;
  bool _done = false;
  String _status = '';

  @override
  void initState() {
    super.initState();
    _status = L('Point the camera at the setup QR code.');
    _start();
  }

  Future<void> _start() async {
    if (!(await Permission.camera.request()).isGranted) {
      setState(() => _status = L('Camera permission denied'));
      return;
    }
    final cams = await availableCameras();
    if (cams.isEmpty) return;
    final back = cams.firstWhere((c) => c.lensDirection == CameraLensDirection.back, orElse: () => cams.first);
    final cam = CameraController(back, ResolutionPreset.high, enableAudio: false);
    try {
      await cam.initialize();
      await cam.setFocusMode(FocusMode.auto);
      await cam.setFlashMode(FlashMode.off);
    } catch (_) {}
    if (!mounted) {
      await cam.dispose();
      return;
    }
    setState(() => _cam = cam);
    // Take a still about once a second and look for a QR code in it.
    _loop = Timer.periodic(const Duration(milliseconds: 1100), (_) => _scan());
  }

  Future<void> _scan() async {
    final cam = _cam;
    if (cam == null || _busy || _done || !cam.value.isInitialized) return;
    _busy = true;
    try {
      final shot = await cam.takePicture();
      final codes = await _scanner.processImage(InputImage.fromFilePath(shot.path));
      for (final c in codes) {
        final v = c.rawValue ?? '';
        if (v.isEmpty) continue;
        if (await AppState.I.applySetupCode(v)) {
          _done = true;
          _loop?.cancel();
          Haptics.play(Haptics.logo);
          Output.speak('${L('Settings loaded for')} ${AppState.I.managedName.isEmpty ? '' : AppState.I.managedName}.', force: true);
          if (mounted) setState(() {});
          return;
        } else {
          setState(() => _status = L('This QR code is not a Gabay setup code.'));
          Haptics.play(const [40, 80, 40]);
        }
      }
    } catch (_) {
    } finally {
      _busy = false;
    }
  }

  @override
  void dispose() {
    _loop?.cancel();
    _cam?.dispose();
    _scanner.close();
    super.dispose();
  }

  void _continue() {
    final first = !AppState.I.onboarded;
    if (first) {
      Navigator.of(context).pushReplacement(MaterialPageRoute(builder: (_) => const TutorialScreen(firstTime: true)));
    } else {
      Navigator.of(context).maybePop();
    }
  }

  @override
  Widget build(BuildContext context) {
    final cam = _cam;
    final s = AppState.I;
    return ListenableBuilder(
      listenable: s,
      builder: (context, _) => Scaffold(
        appBar: AppBar(leading: const BackPill(), leadingWidth: 132, actions: const [LangToggle()], title: Text(L('PDAO setup'))),
        body: ListView(padding: const EdgeInsets.all(20), children: [
          Text(L('For family or PDAO staff: scan the member\'s setup QR code from the Gabay website.'), style: TextStyle(fontSize: 17, color: GabayColors.mute)),
          const SizedBox(height: 14),
          if (!_done)
            AspectRatio(
              aspectRatio: 1,
              child: ClipRRect(
                borderRadius: BorderRadius.circular(20),
                child: Stack(fit: StackFit.expand, children: [
                  if (cam != null && cam.value.isInitialized)
                    FittedBox(fit: BoxFit.cover, child: SizedBox(width: cam.value.previewSize!.height, height: cam.value.previewSize!.width, child: CameraPreview(cam)))
                  else
                    const ColoredBox(color: Colors.black, child: Center(child: CircularProgressIndicator())),
                  // Target frame
                  Center(
                    child: FractionallySizedBox(
                      widthFactor: 0.7,
                      heightFactor: 0.7,
                      child: DecoratedBox(decoration: BoxDecoration(border: Border.all(color: GabayColors.accent, width: 5), borderRadius: BorderRadius.circular(16))),
                    ),
                  ),
                ]),
              ),
            ),
          if (!_done) ...[
            const SizedBox(height: 12),
            Semantics(liveRegion: true, child: Text(_status, style: const TextStyle(fontSize: 18))),
          ],
          if (_done) ...[
            Container(
              padding: const EdgeInsets.all(20),
              decoration: BoxDecoration(color: GabayColors.card, borderRadius: BorderRadius.circular(22), border: Border.all(color: GabayColors.accent, width: 3)),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Icon(Icons.check_circle, size: 56, color: GabayColors.accent),
                const SizedBox(height: 8),
                Text(s.managedBy, style: TextStyle(color: GabayColors.mute, fontSize: 16)),
                Text(s.managedName.isEmpty ? L('Settings loaded') : s.managedName, style: const TextStyle(fontSize: 26, fontWeight: FontWeight.w800)),
                const SizedBox(height: 6),
                Text('${L('Profile')}: ${L(s.profile == null ? '' : _profileName(s.profile!.name))}', style: const TextStyle(fontSize: 18)),
              ]),
            ),
            const SizedBox(height: 16),
            FilledButton(onPressed: _continue, child: Text(L('Continue'))),
          ],
        ]),
      ),
    );
  }

  String _profileName(String id) => switch (id) {
        'blind' => 'Blind / low vision',
        'deaf' => 'Deaf / hard of hearing',
        'deafblind' => 'Deafblind',
        'neuro' => 'Sensory-sensitive',
        _ => 'Lost smell or touch',
      };
}
