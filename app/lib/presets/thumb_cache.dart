import 'dart:ui' as ui;
import 'package:flutter/foundation.dart';
import '../look/develop.dart';
import '../look/samples.dart';
import 'preset.dart';

Future<ui.Image> imageFromRgba(Uint8List rgba, int w, int h) async {
  final buf = await ui.ImmutableBuffer.fromUint8List(rgba);
  final desc = ui.ImageDescriptor.raw(buf, width: w, height: h, pixelFormat: ui.PixelFormat.rgba8888);
  return (await (await desc.instantiateCodec()).getNextFrame()).image;
}

/// Thumbnails of presets rendered on a sample photo, computed in an isolate in
/// one batch and cached by (sample, preset id, look).
class PresetThumbCache extends ChangeNotifier {
  PresetThumbCache(this.library);
  final SampleLibrary library;
  final _images = <String, ui.Image>{};
  final _pending = <String>{};
  bool _disposed = false;

  String _key(Sample s, Preset p) => '${s.id}|${p.id}|${p.look.hashCode}';
  ui.Image? get(Sample s, Preset p) => _images[_key(s, p)];

  /// Renders whatever is missing for [presets] on [sample].
  Future<void> ensure(Sample sample, List<Preset> presets) async {
    final todo = [for (final p in presets) if (!_images.containsKey(_key(sample, p)) && !_pending.contains(_key(sample, p))) p];
    if (todo.isEmpty) return;
    for (final p in todo) {
      _pending.add(_key(sample, p));
    }
    final src = await library.pixels(sample, 150);
    final out = await renderThumbs(src, {for (final p in todo) p.id: p.look});
    for (final p in todo) {
      final px = out[p.id];
      if (px == null || _disposed) continue;
      _images[_key(sample, p)] = await imageFromRgba(px, src.width, src.height);
      _pending.remove(_key(sample, p));
    }
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    for (final i in _images.values) {
      i.dispose();
    }
    super.dispose();
  }
}
