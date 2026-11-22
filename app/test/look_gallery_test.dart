import 'dart:io';
import 'dart:typed_data';
import 'package:flutter_test/flutter_test.dart';
import 'package:charm_cam_app/presets/preset_store.dart';
import 'package:charm_cam_app/look/look_store.dart';
import 'package:image/image.dart' as img;
import 'package:charm_cam_app/look/film_engine.dart';
import 'package:charm_cam_app/look/film_look.dart';
import 'package:charm_cam_app/look/looks_data.dart';

void main() {
  test('film looks are distinct and round-trip through JSON', () {
    final src = img.decodeJpg(File('assets/samples/bright_2.jpg').readAsBytesSync())!;
    final base = img.copyResize(src, width: 160).convert(numChannels: 4);
    final out = <String, Uint8List>{};
    for (final e in defaultLooks.entries) {
      final px = Uint8List.fromList(base.toUint8List());
      applyFilmLook(px, base.width, base.height, e.value);
      out[e.key] = px;
      expect(FilmLook.fromJson(e.value.toJson()), e.value);
    }
    final keys = out.keys.toList();
    for (var i = 0; i < keys.length; i++) {
      for (var j = i + 1; j < keys.length; j++) {
        final a = out[keys[i]]!, b = out[keys[j]]!;
        var d = 0;
        for (var k = 0; k < a.length; k += 4) {
          d += (a[k] - b[k]).abs() + (a[k + 1] - b[k + 1]).abs() + (a[k + 2] - b[k + 2]).abs();
        }
        final mean = d / (a.length / 4) / 3;
        expect(mean, greaterThan(3.0), reason: '${keys[i]} vs ${keys[j]}');
      }
    }
  });

  test('contact sheet', () {
    final dir = Platform.environment['SHEET_DIR'];
    if (dir == null) return;
    for (final name in ['bright_2', 'neutral_1', 'dark_1']) {
      final src = img.decodeJpg(File('assets/samples/$name.jpg').readAsBytesSync())!;
      final base = img.copyResize(src, width: 240).convert(numChannels: 4);
      final all = PresetStore(LookStore()).list().where((p) => p.tags.contains('Li') || p.tags.contains('Ka')).toList()..sort((a, b) => a.name.compareTo(b.name));
      final ids = [for (final p in all) p.id];
      final lookOf = {for (final p in all) p.id: p.look};
      final cols = 6, w = base.width, h = base.height;
      final sheet = img.Image(width: w * cols, height: h * ((ids.length + cols - 1) ~/ cols), numChannels: 4);
      for (var n = 0; n < ids.length; n++) {
        final px = Uint8List.fromList(base.toUint8List());
        applyFilmLook(px, w, h, lookOf[ids[n]]!);
        final tile = img.Image.fromBytes(width: w, height: h, bytes: px.buffer, numChannels: 4);
        img.compositeImage(sheet, tile, dstX: (n % cols) * w, dstY: (n ~/ cols) * h);
      }
      File('$dir/sheet_lib_$name.png').writeAsBytesSync(img.encodePng(sheet));
    }
  });
}
