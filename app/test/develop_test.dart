import 'dart:typed_data';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:charm_cam_app/look/develop.dart';
import 'package:charm_cam_app/look/film_look.dart';
import 'package:charm_cam_app/look/look_store.dart';
import 'package:charm_cam_app/look/looks_data.dart';

Uint8List _jpeg({int w = 40, int h = 20}) {
  final im = img.Image(width: w, height: h);
  img.fill(im, color: img.ColorRgb8(180, 120, 90));
  im.exif.imageIfd.orientation = 6; // like the camera: rotate 90° on display
  return Uint8List.fromList(img.encodeJpg(im));
}

void main() {
  test('develop changes colours, bakes orientation, rejects garbage', () {
    final src = _jpeg();
    final out = developJpegSync(src, defaultLooks['cyano']!)!;
    final d = img.decodeJpg(out)!;
    expect([d.width, d.height], [20, 40]); // rotated upright
    final p = d.getPixel(5, 5);
    expect(p.b, greaterThan(p.r)); // cyanotype: blue
    expect(developJpegSync(Uint8List.fromList([1, 2, 3]), FilmLook.identity), isNull);
  });

  test('look store persists edits and drops reverted ones', () async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    final s = LookStore(prefs);
    expect(s.isCustom('kodak'), isFalse);
    await s.set('kodak', lookFor('kodak').copyWith(grain: 0.9));
    expect(LookStore(prefs).lookOf('kodak').grain, 0.9); // new instance = app restart
    await s.set('kodak', lookFor('kodak')); // back to default
    expect(LookStore(prefs).isCustom('kodak'), isFalse);
  });
}
