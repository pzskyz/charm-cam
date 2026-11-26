import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../link/camera_link.dart';

/// The phone reacts when the camera takes a photo (button, timer, interval or the app): a haptic tick
/// and, if wanted, the system click. Works for both modes (digital photo number, analog frame count).
class ShotFeedback extends ChangeNotifier {
  ShotFeedback([this.prefs, this.onShot])
      : haptic = prefs?.getBool(_kHaptic) ?? true,
        sound = prefs?.getBool(_kSound) ?? false;

  static const _kHaptic = 'shot.haptic', _kSound = 'shot.sound';
  final SharedPreferences? prefs;

  /// Tests: called instead of the platform feedback.
  final void Function(bool haptic, bool sound)? onShot;

  bool haptic, sound;
  int shots = 0;
  CameraLink? _link;
  int? _last;
  String _mode = '';

  void attach(CameraLink link) {
    _link?.removeListener(_onLink);
    _link = link..addListener(_onLink);
    _onLink();
  }

  Future<void> setHaptic(bool v) async {
    haptic = v;
    await prefs?.setBool(_kHaptic, v);
    notifyListeners();
  }

  Future<void> setSound(bool v) async {
    sound = v;
    await prefs?.setBool(_kSound, v);
    notifyListeners();
  }

  void _onLink() {
    final l = _link!;
    if (l.state != LinkState.connected) {
      _last = null;
      return;
    }
    final s = l.status;
    final mode = s.digital ? 'd' : 'a:${s.film}';
    final n = s.digital ? s.digitalSeq : s.frames;
    if (mode != _mode) {   // switching mode / loading a film is not a shot
      _mode = mode;
      _last = n;
      return;
    }
    final last = _last;
    _last = n;
    if (last == null || n <= last) return;
    shots++;
    if (onShot != null) {
      onShot!(haptic, sound);
    } else {
      if (haptic) HapticFeedback.mediumImpact();
      if (sound) SystemSound.play(SystemSoundType.click);
    }
    notifyListeners();
  }

  @override
  void dispose() {
    _link?.removeListener(_onLink);
    super.dispose();
  }
}
