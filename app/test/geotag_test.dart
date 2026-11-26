import 'dart:io';
import 'dart:typed_data';
import 'package:charm_cam_app/look/date_stamp.dart';
import 'package:charm_cam_app/transfer/geotag.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:shared_preferences/shared_preferences.dart';

class _Loc implements LocationSource {
  _Loc({this.allow = true, this.fix});
  bool allow;
  GeoFix? fix;
  int calls = 0;
  @override
  Future<bool> permit() async => allow;
  @override
  Future<GeoFix?> current() async {
    calls++;
    return fix;
  }
}

Uint8List _jpeg(String? date) {
  final im = img.Image(width: 32, height: 24);
  img.fill(im, color: img.ColorRgb8(90, 120, 150));
  im.exif.imageIfd.orientation = 6;
  if (date != null) im.exif.exifIfd['DateTimeOriginal'] = date;
  return Uint8List.fromList(img.encodeJpg(im));
}

void main() {
  final now = DateTime(2026, 11, 25, 14, 10);
  final fix = GeoFix(10.776889, -106.700806, alt: 12.5, time: now);

  test('GPS goes into the EXIF, the rest of the EXIF and the picture stay', () {
    final src = _jpeg('2026:11:25 14:03:09');
    final out = addGps(src, fix)!;
    final e = img.decodeJpgExif(out)!;
    expect(e.gpsIfd[0x0001].toString(), 'N');
    expect(e.gpsIfd[0x0003].toString(), 'W');
    expect(e.imageIfd.orientation, 6);
    expect(captureDate(e), DateTime(2026, 11, 25, 14, 3, 9));
    // Same compressed picture: only the EXIF segment was swapped.
    final a = img.decodeJpg(src)!, b = img.decodeJpg(out)!;
    expect(b.getPixel(5, 5).r, a.getPixel(5, 5).r);
    final f = File('${Directory.systemTemp.path}/charmcam_geotag_test.jpg')..writeAsBytesSync(out);
    addTearDown(() => f.deleteSync());
    // Cross-check with an independent reader when one is installed.
    final py = Process.runSync('python3', ['-I', '-c', '''
from PIL import Image
g = Image.open("${f.path}").getexif().get_ifd(0x8825)
lat = float(g[2][0]) + float(g[2][1]) / 60 + float(g[2][2]) / 3600
lon = float(g[4][0]) + float(g[4][1]) / 60 + float(g[4][2]) / 3600
print(g[1], round(lat, 5), g[3], round(lon, 5), float(g[6]))
''']);
    if (py.exitCode == 0) expect((py.stdout as String).trim(), 'N 10.77689 W 106.70081 12.5');
  });

  test('only recent photos are tagged, only when switched on', () async {
    SharedPreferences.setMockInitialValues({});
    final loc = _Loc(fix: fix);
    final g = GeotagPref(loc, await SharedPreferences.getInstance());
    final recent = _jpeg('2026:11:25 14:03:09');
    expect(await g.apply(recent, now: now), same(recent), reason: 'off by default');
    expect(await g.set(true), isTrue);
    final tagged = await g.apply(recent, now: now);
    expect(img.decodeJpgExif(tagged)!.gpsIfd[0x0001].toString(), 'N');
    final old = _jpeg('2026:11:24 09:00:00');
    expect(await g.apply(old, now: now), same(old), reason: 'a day old: the phone was elsewhere');
    final undated = _jpeg(null);
    expect(await g.apply(undated, now: now), same(undated));
    await g.apply(recent, now: now);
    expect(loc.calls, 1, reason: 'one fix reused for a burst of photos');
  });

  test('refused permission keeps it off', () async {
    SharedPreferences.setMockInitialValues({});
    final g = GeotagPref(_Loc(allow: false), await SharedPreferences.getInstance());
    expect(await g.set(true), isFalse);
    expect(g.on, isFalse);
  });

  test('no fix: photo unchanged', () async {
    SharedPreferences.setMockInitialValues({});
    final g = GeotagPref(_Loc(), await SharedPreferences.getInstance());
    await g.set(true);
    final p = _jpeg('2026:11:25 14:03:09');
    expect(await g.apply(p, now: now), same(p));
  });
}
