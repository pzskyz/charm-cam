import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;
import 'package:flutter/painting.dart';
import 'package:image/image.dart' as img;

/// A darkroom contact sheet: every frame of a roll in strips on black film base, sprocket holes,
/// frame numbers in the rebate, and a header with the film, roll, date and the roll note.
/// Drawn with the Flutter canvas (any script in the note renders), returned as a JPEG.
Future<Uint8List> buildContactSheet(
  List<Uint8List> frames, {
  required String film,
  required String roll,
  String note = '',
  DateTime? date,
  int cols = 6,
  double cell = 260,   // long side of one frame, px
}) async {
  // Flutter's decoder applies the EXIF orientation (the camera writes the tag instead of rotating).
  final images = <ui.Image?>[];
  for (final f in frames) {
    try {
      final codec = await ui.instantiateImageCodec(f, targetWidth: (cell * 1.5).round());
      images.add((await codec.getNextFrame()).image);
    } catch (_) {
      images.add(null);   // unreadable frame: an empty, numbered slot
    }
  }
  // Cell shape from the first readable frame.
  final first = images.whereType<ui.Image>().firstOrNull;
  final portrait = first != null && first.height > first.width;
  final fw = portrait ? cell * 0.75 : cell, fh = portrait ? cell : cell * 0.75;
  const gap = 10.0, rebate = 34.0, margin = 36.0, headerH = 150.0;
  final rows = math.max(1, (frames.length + cols - 1) ~/ cols);
  final stripH = fh + 2 * rebate;
  final w = margin * 2 + cols * fw + (cols - 1) * gap + 2 * gap;
  final h = margin * 2 + headerH + rows * stripH + (rows - 1) * 18;

  final rec = ui.PictureRecorder();
  final c = Canvas(rec, Rect.fromLTWH(0, 0, w, h));
  c.drawRect(Rect.fromLTWH(0, 0, w, h), Paint()..color = const Color(0xFFF4F1EA));   // paper

  void text(String s, Offset at, double size, Color color, {FontWeight weight = FontWeight.normal, double maxW = 2000}) {
    final tp = TextPainter(
      text: TextSpan(text: s, style: TextStyle(fontSize: size, color: color, fontWeight: weight, fontFamily: 'monospace')),
      textDirection: TextDirection.ltr,
      maxLines: 2,
      ellipsis: '…',
    )..layout(maxWidth: maxW);
    tp.paint(c, at);
  }

  final d = date ?? DateTime.now();
  final ds = '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';
  text(film.toUpperCase(), const Offset(margin, margin), 44, const Color(0xFF1B1B1B), weight: FontWeight.bold);
  text('$roll · ${frames.length} frames · $ds', const Offset(margin, margin + 58), 22, const Color(0xFF555555));
  if (note.isNotEmpty) text(note, const Offset(margin, margin + 92), 24, const Color(0xFF8A4B12), maxW: w - 2 * margin);

  final base = Paint()..color = const Color(0xFF17130F);
  final hole = Paint()..color = const Color(0xFFF4F1EA);
  final amber = const Color(0xFFE9A23B);
  for (var r = 0; r < rows; r++) {
    final top = margin + headerH + r * (stripH + 18);
    // the last strip is cut after its last frame, like a real one
    final inRow = math.min(cols, frames.length - r * cols);
    final stripW = inRow == cols ? w - 2 * margin : gap + inRow * (fw + gap) + gap;
    c.drawRect(Rect.fromLTWH(margin, top, stripW, stripH), base);
    // sprocket holes along both edges
    for (var x = margin + 10; x < margin + stripW - 14; x += 26) {
      for (final y in [top + 5, top + stripH - 15]) {
        c.drawRRect(RRect.fromRectAndRadius(Rect.fromLTWH(x, y, 13, 10), const Radius.circular(3)), hole);
      }
    }
    for (var k = 0; k < cols; k++) {
      final i = r * cols + k;
      if (i >= frames.length) break;
      final dst = Rect.fromLTWH(margin + gap + k * (fw + gap), top + rebate, fw, fh);
      final e = images[i];
      if (e != null) _drawCover(c, e, dst);
      text('${i + 1}', Offset(dst.left + 2, dst.bottom + 2), 11, amber, weight: FontWeight.bold);
      text('${i + 1}A', Offset(dst.left + fw / 2, dst.bottom + 2), 10, amber);
    }
  }

  final pic = rec.endRecording();
  final out = await pic.toImage(w.round(), h.round());
  final raw = await out.toByteData(format: ui.ImageByteFormat.rawRgba);
  final im = img.Image.fromBytes(width: out.width, height: out.height, bytes: raw!.buffer, numChannels: 4);
  for (final e in images) {
    e?.dispose();
  }
  return Uint8List.fromList(img.encodeJpg(im, quality: 90));
}

/// Draws [im] into [dst], cropped to fill it.
void _drawCover(Canvas c, ui.Image im, Rect dst) {
  final s = math.max(dst.width / im.width, dst.height / im.height);
  final sw = dst.width / s, sh = dst.height / s;
  final src = Rect.fromLTWH((im.width - sw) / 2, (im.height - sh) / 2, sw, sh);
  c.drawImageRect(im, src, dst, Paint()..filterQuality = FilterQuality.medium);
}
