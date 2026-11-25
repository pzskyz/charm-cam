import 'dart:typed_data';
import 'package:charm_cam_app/link/mock_camera.dart';
import 'package:charm_cam_app/look/develop.dart';
import 'package:charm_cam_app/look/film_look.dart';
import 'package:charm_cam_app/protocol.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;

void main() {
  test('clock command: unix seconds and the UTC offset in minutes', () {
    final now = DateTime.now();
    final c = clockCommand(now);
    expect(c, 'time:${now.millisecondsSinceEpoch ~/ 1000},${now.timeZoneOffset.inMinutes}');
    expect(RegExp(r'^time:\d{10,},-?\d{1,4}$').hasMatch(c), isTrue);
  });

  test('mock camera accepts time:, rejects junk', () async {
    final m = MockCameraLink(latency: Duration.zero);
    await m.connect();
    await m.command('time:1764079389,420');
    expect(m.status.res, CmdResult.ok);
    await m.command('time:abc');
    expect(m.status.res, CmdResult.bad);
  });

  test('develop keeps the capture date and drops the orientation it baked in', () {
    final src = img.Image(width: 40, height: 20);
    src.exif.imageIfd.orientation = 6;
    src.exif.imageIfd['DateTime'] = '2026:11:25 14:03:09';
    src.exif.exifIfd['DateTimeOriginal'] = '2026:11:25 14:03:09';
    final jpeg = Uint8List.fromList(img.encodeJpg(src));
    final out = developJpegSync(jpeg, const FilmLook(), maxSide: 64)!;
    final back = img.decodeJpg(out)!;
    expect((back.width, back.height), (20, 40));   // rotated once, by the pixels
    expect(back.exif.imageIfd.hasOrientation, isFalse);
    expect(back.exif.exifIfd['DateTimeOriginal']?.toString(), '2026:11:25 14:03:09');
  });
}
