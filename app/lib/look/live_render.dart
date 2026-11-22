import 'dart:async';
import 'dart:typed_data';
import 'dart:ui' as ui;
import '../presets/thumb_cache.dart' show imageFromRgba;
import 'develop.dart';
import 'film_look.dart';

/// Box-downscales RGBA so that the longer side is at most [maxSide].
PreviewImage downscale(PreviewImage s, int maxSide) {
  final k = (s.width > s.height ? s.width : s.height) / maxSide;
  if (k <= 1) return s;
  final w = (s.width / k).round(), h = (s.height / k).round();
  final out = Uint8List(w * h * 4);
  for (var y = 0; y < h; y++) {
    final sy = (y * k).floor().clamp(0, s.height - 1);
    for (var x = 0; x < w; x++) {
      final sx = (x * k).floor().clamp(0, s.width - 1);
      final si = (sy * s.width + sx) * 4, di = (y * w + x) * 4;
      out[di] = s.rgba[si];
      out[di + 1] = s.rgba[si + 1];
      out[di + 2] = s.rgba[si + 2];
      out[di + 3] = 255;
    }
  }
  return PreviewImage(out, w, h);
}

/// Renders a look while a slider is being dragged: a small proxy first (fast,
/// so the picture follows the finger), the full preview once the input pauses.
/// At most one proxy render runs at a time and only the newest request is kept.
class LiveRender {
  LiveRender(this.onImage, {this.idle = const Duration(milliseconds: 180)});
  final void Function(ui.Image) onImage;
  final Duration idle;
  PreviewImage? _full, _proxy;
  FilmLook _look = FilmLook.identity;
  double _strength = 1.0;
  bool _busy = false, _dirty = false, _disposed = false;
  int _gen = 0;
  Timer? _timer;

  void setSource(PreviewImage full, {int proxySide = 360}) {
    _full = full;
    _proxy = downscale(full, proxySide);
  }

  void request(FilmLook look, double strength) {
    _look = look;
    _strength = strength;
    _gen++;
    _dirty = true;
    _timer?.cancel();
    if (!_busy) _pump();
  }

  Future<void> _pump() async {
    _busy = true;
    while (_dirty && !_disposed) {
      _dirty = false;
      final src = _proxy;
      if (src == null) break;
      final gen = _gen;
      final px = await renderLook(src, _look, strength: _strength);
      final img = await imageFromRgba(px, src.width, src.height);
      if (_disposed) {
        img.dispose();
        break;
      }
      if (gen == _gen || !_dirty) {
        onImage(img);
      } else {
        img.dispose();
      }
    }
    _busy = false;
    if (!_disposed) _timer = Timer(idle, _full_);
  }

  Future<void> _full_() async {
    final src = _full;
    if (src == null || _disposed) return;
    final gen = _gen;
    final px = await renderLook(src, _look, strength: _strength);
    final img = await imageFromRgba(px, src.width, src.height);
    if (_disposed || gen != _gen) {
      img.dispose();
      return;
    }
    onImage(img);
  }

  void dispose() {
    _disposed = true;
    _timer?.cancel();
  }
}
