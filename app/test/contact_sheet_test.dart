import 'dart:typed_data';
import 'package:charm_cam_app/link/mock_camera.dart';
import 'package:charm_cam_app/look/contact_sheet.dart';
import 'package:charm_cam_app/store/roll_journal.dart';
import 'package:charm_cam_app/transfer/photo_saver.dart';
import 'package:charm_cam_app/transfer/photo_source.dart';
import 'package:charm_cam_app/transfer/transfer_controller.dart';
import 'package:charm_cam_app/transfer/wifi_joiner.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;

Uint8List _frame(int r, int g, int b, {int orientation = 1}) {
  final im = img.Image(width: 160, height: 120)..clear(img.ColorRgb8(r, g, b));
  if (orientation != 1) im.exif.imageIfd.orientation = orientation;
  return Uint8List.fromList(img.encodeJpg(im, quality: 95));
}

class _Saver implements PhotoSaver {
  final saved = <String, Uint8List>{};
  @override
  Future<void> save(Uint8List jpeg, String name) async => saved[name] = jpeg;
}

class _Src extends MockPhotoSource {
  @override
  Future<Uint8List> fetch(PhotoRef p) async => _frame(200, 30, 30, orientation: 6);
}

void main() {
  testWidgets('sheet: grid of frames on film base, orientation respected, note drawn', (t) async {
    await t.runAsync(() async {
      final frames = [for (var i = 0; i < 8; i++) _frame(i * 30, 200, 60, orientation: 6)];
      final sheet = img.decodeJpg(await buildContactSheet(frames, film: 'Kodak', roll: 'r03_kodak', note: 'Đà Lạt', date: DateTime(2026, 11, 26)))!;
      // 6 columns of portrait cells (sideways frames): taller than wide cells, 2 rows
      expect(sheet.width, greaterThan(1000));
      expect(sheet.height, greaterThan(800));
      // first cell centre is the frame's green, the film base is near black, paper near white
      const margin = 36.0, gap = 10.0, headerH = 150.0, rebate = 34.0, cell = 260.0;
      final fw = cell * 0.75, fh = cell;
      final cx = (margin + gap + fw / 2).round(), cy = (margin + headerH + rebate + fh / 2).round();
      final p = sheet.getPixel(cx, cy);
      expect(p.g, greaterThan(150));
      final base = sheet.getPixel((margin + 5).round(), (margin + headerH + rebate + 2).round());
      expect(base.r, lessThan(60));
      expect(sheet.getPixel(5, 5).r, greaterThan(200));
    });
  });

  test('transfer: contact sheet saved as <roll>_contact with the roll note', () async {
    final link = MockCameraLink(latency: Duration.zero);
    await link.connect();
    final saver = _Saver();
    final j = RollJournal();
    await j.setNote('r01_kodak', 'Hội An');
    final c = TransferController(link: link, joiner: NoopWifiJoiner(), saver: saver, sourceFactory: _Src.new, journal: j);
    await c.start();
    var got = 0;
    final sheet = await c.contactSheet(c.rolls.first, onProgress: (g, _) => got = g);
    expect(got, 3);
    expect(saver.saved.keys, ['r01_kodak_contact']);
    expect(img.decodeJpg(sheet), isNotNull);
  });
}
