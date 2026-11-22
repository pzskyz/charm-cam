import 'dart:io';
import 'dart:typed_data';
import 'package:charm_cam_app/develop/export_history.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  test('export history lists, persists across restarts, drops cleared files, removes', () async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    final dir = Directory.systemTemp.createTempSync('exp');
    addTearDown(() => dir.deleteSync(recursive: true));
    final jpg = Uint8List.fromList(img.encodeJpg(img.Image(width: 800, height: 600)..clear(img.ColorRgb8(90, 120, 200))));
    final h = ExportHistory(dir, prefs);
    final a = await h.add(jpg, preset: 'Portra 400', strength: 0.7, edited: true);
    final b = await h.add(jpg, preset: 'Original', strength: 1, edited: false);
    expect(h.entries.map((e) => e.id), [b.id, a.id]); // newest first
    expect(img.decodeJpg(File(h.thumbPath(a)).readAsBytesSync())!.width, 360);

    final again = ExportHistory(dir, prefs);
    expect(again.entries.length, 2);
    expect(again.entries.last.preset, 'Portra 400');
    expect(again.entries.last.strength, 0.7);

    File(again.photoPath(b)).deleteSync(); // the OS cleared a file
    expect(ExportHistory(dir, prefs).entries.single.id, a.id);

    await again.remove(a);
    expect(File(again.photoPath(a)).existsSync(), isFalse);
    expect(File(again.thumbPath(a)).existsSync(), isFalse);
  });
}
