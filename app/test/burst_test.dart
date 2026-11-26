import 'dart:typed_data';
import 'package:charm_cam_app/link/mock_camera.dart';
import 'package:charm_cam_app/protocol.dart';
import 'package:charm_cam_app/transfer/burst_gif.dart';
import 'package:charm_cam_app/transfer/photo_saver.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;

class _Saver implements PhotoSaver {
  final saved = <String, Uint8List>{};
  @override
  Future<void> save(Uint8List jpeg, String name) async => saved[name] = jpeg;
}

Uint8List _jpg(int v, {int w = 64, int h = 48}) => Uint8List.fromList(img.encodeJpg(img.Image(width: w, height: h)..clear(img.ColorRgb8(v, v, v))));

void main() {
  test('status carries the last burst', () {
    final s = CamStatus.parse('{"v":3,"film":"","mode":"digital","buf":12,"bun":6}'.codeUnits)!;
    expect((s.burstFirst, s.burstCount), (12, 6));
    expect(CamStatus.parse(s.toJson().codeUnits)!.burstCount, 6);
  });

  test('boomerang: forward then back, ends not repeated, scaled down', () {
    final gif = encodeBoomerang([_jpg(0, w: 1000, h: 750), _jpg(100), _jpg(200), _jpg(250)], maxSide: 200)!;
    final a = img.decodeGif(gif)!;
    expect(a.numFrames, 6);   // 0 1 2 3 2 1
    expect(a.width, 200);
    expect(a.frames[0].frameDuration, 110);
    expect(encodeBoomerang([_jpg(1)]), isNull);
  });

  test('a burst on the camera becomes a GIF in the gallery, once', () async {
    final link = MockCameraLink(latency: Duration.zero);
    final saver = _Saver();
    final b = BurstGif(saver: saver, encode: (f) async => encodeBoomerang(f))..attach(link);
    await link.connect();
    await link.command('mode:digital');
    await link.command('cap');
    await link.command('burst:4');
    await Future<void>.delayed(const Duration(milliseconds: 200));
    expect(saver.saved.keys, ['burst_2']);
    expect(img.decodeGif(saver.saved['burst_2']!)!.numFrames, 6);
    expect(b.line, contains('burst_2'));
    await link.command('cap');   // other status changes do not make another one
    await Future<void>.delayed(const Duration(milliseconds: 50));
    expect(saver.saved.length, 1);
    await link.command('mode:analog');
    await link.command('burst:4');
    expect(link.status.res, CmdResult.blocked);
  });
}
