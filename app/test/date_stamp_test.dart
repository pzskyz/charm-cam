import 'dart:typed_data';
import 'package:charm_cam_app/look/date_stamp.dart';
import 'package:charm_cam_app/look/develop.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:shared_preferences/shared_preferences.dart';

Uint8List _jpeg({String? date, int w = 400, int h = 300, int orientation = 1}) {
  final im = img.Image(width: w, height: h);
  img.fill(im, color: img.ColorRgb8(20, 20, 20));
  if (orientation != 1) im.exif.imageIfd.orientation = orientation;
  if (date != null) im.exif.exifIfd['DateTimeOriginal'] = date;
  return Uint8List.fromList(img.encodeJpg(im, quality: 95));
}

void main() {
  test('stamp text: apostrophe year, month and day unpadded', () {
    expect(stampText(DateTime(2026, 11, 25)), "'26 11 25");
    expect(stampText(DateTime(2009, 1, 5)), "'09 1 5");
  });

  test('capture date from EXIF; junk or missing gives null', () {
    final im = img.Image(width: 2, height: 2)..exif.exifIfd['DateTimeOriginal'] = '2026:11:25 14:03:09';
    expect(captureDate(im.exif), DateTime(2026, 11, 25, 14, 3, 9));
    expect(captureDate(img.Image(width: 2, height: 2).exif), isNull);
    final bad = img.Image(width: 2, height: 2)..exif.exifIfd['DateTimeOriginal'] = '0000:00:00 00:00:00';
    expect(captureDate(bad.exif), isNull);
  });

  test('draws orange light in the bottom-right corner only', () {
    const w = 600, h = 400;
    final px = Uint8List(w * h * 4);
    drawDateStamp(px, w, h, DateTime(2026, 11, 25));
    int lit(int x0, int y0, int x1, int y1) {
      var n = 0;
      for (var y = y0; y < y1; y++) {
        for (var x = x0; x < x1; x++) {
          final i = (y * w + x) * 4;
          if (px[i] > 100) {
            n++;
            expect(px[i] >= px[i + 1] && px[i + 1] >= px[i + 2], isTrue, reason: 'orange: R >= G >= B');
          }
        }
      }
      return n;
    }
    expect(lit(w ~/ 2, h * 3 ~/ 4, w, h), greaterThan(100));
    expect(lit(0, 0, w, h * 3 ~/ 4), 0);
    expect(lit(0, 0, w ~/ 3, h), 0);
  });

  test('stamp only: dated photo is stamped, undated one is left as it was', () {
    final out = developJpegSync(_jpeg(date: '2026:11:25 14:03:09'), null, dateStamp: true);
    expect(out, isNotNull);
    final back = img.decodeJpg(out!)!;
    final corner = back.getPixel(back.width - 1 - (back.width * 0.05).round() - 30, back.height - 1 - (back.height * 0.05).round() - 8);
    var maxR = 0;
    for (var y = back.height * 3 ~/ 4; y < back.height; y++) {
      for (var x = back.width ~/ 2; x < back.width; x++) {
        final r = back.getPixel(x, y).r.toInt();
        if (r > maxR) maxR = r;
      }
    }
    expect(maxR, greaterThan(150), reason: 'stamp visible (sample ${corner.r})');
    expect(captureDate(back.exif), DateTime(2026, 11, 25, 14, 3, 9), reason: 'date kept');
    expect(developJpegSync(_jpeg(), null, dateStamp: true), isNull);
    expect(developJpegSync(_jpeg(date: '2026:11:25 14:03:09'), null), isNull);
  });

  test('stamp goes on the upright picture (EXIF rotation baked first)', () {
    final out = developJpegSync(_jpeg(date: '2026:11:25 14:03:09', orientation: 6), null, dateStamp: true)!;
    final back = img.decodeJpg(out)!;
    expect((back.width, back.height), (300, 400));
  });

  test('the switch is off by default and remembered', () async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    final p = DateStampPref(prefs);
    expect(p.on, isFalse);
    p.on = true;
    expect(DateStampPref(prefs).on, isTrue);
  });
}
