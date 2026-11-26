import 'package:flutter/foundation.dart';
import 'package:image/image.dart' as img;
import '../link/camera_link.dart';
import 'photo_saver.dart';

/// A burst's frames as a looping "boomerang" GIF (forward, then back), small enough to share.
Uint8List? encodeBoomerang(List<Uint8List> jpegs, {int maxSide = 480, int frameMs = 110}) {
  final frames = <img.Image>[];
  for (final j in jpegs) {
    try {
      final d = img.decodeJpg(j);
      if (d == null) continue;
      var f = img.bakeOrientation(d);
      if (f.width > maxSide || f.height > maxSide) {
        f = f.width >= f.height ? img.copyResize(f, width: maxSide) : img.copyResize(f, height: maxSide);
      }
      if (frames.isNotEmpty && (f.width != frames.first.width || f.height != frames.first.height)) {
        f = img.copyResize(f, width: frames.first.width, height: frames.first.height);
      }
      frames.add(f);
    } catch (_) {}
  }
  if (frames.length < 2) return null;
  final order = [...frames, ...frames.reversed.skip(1).take(frames.length - 2)];
  final anim = img.Image.from(order.first)..frameDuration = frameMs;
  for (final f in order.skip(1)) {
    anim.addFrame(img.Image.from(f)..frameDuration = frameMs);
  }
  return img.encodeGif(anim);
}

Future<Uint8List?> encodeBoomerangAsync(List<Uint8List> jpegs) => compute(encodeBoomerang, jpegs);

/// Watches for a finished burst on the camera (status buf/bun), fetches its frames over BLE and
/// saves the GIF to the gallery as `burst_<first>`.
class BurstGif extends ChangeNotifier {
  BurstGif({required this.saver, this.encode = encodeBoomerangAsync});
  final PhotoSaver saver;
  final Future<Uint8List?> Function(List<Uint8List>) encode;

  String? line;
  bool busy = false;
  int made = 0;
  CameraLink? _link;
  (int, int)? _last;

  void attach(CameraLink link) {
    _link?.removeListener(_onLink);
    _link = link..addListener(_onLink);
    _onLink();
  }

  void _onLink() {
    final l = _link!;
    if (l.state != LinkState.connected) {
      _last = null;
      return;
    }
    final now = (l.status.burstFirst, l.status.burstCount);
    final last = _last;
    _last = now;
    // the first status after connecting only tells us where we are
    if (last == null || now == last || now.$2 < 2) return;
    _make(now.$1, now.$2);
  }

  Future<void> _make(int first, int count) async {
    if (busy) return;
    busy = true;
    line = 'Making a GIF of the burst…';
    notifyListeners();
    try {
      final frames = <Uint8List>[];
      for (var i = 0; i < count; i++) {
        frames.add(await _link!.fetchPhoto('digital_${first + i}.jpg'));
        line = 'Making a GIF of the burst… ${i + 1}/$count';
        notifyListeners();
      }
      final gif = await encode(frames);
      if (gif == null) throw 'the frames could not be read';
      await saver.save(gif, 'burst_$first');
      made++;
      line = 'Burst GIF saved to the gallery (burst_$first)';
    } catch (e) {
      line = 'Burst GIF failed: $e';
    } finally {
      busy = false;
      notifyListeners();
    }
  }

  @override
  void dispose() {
    _link?.removeListener(_onLink);
    super.dispose();
  }
}
