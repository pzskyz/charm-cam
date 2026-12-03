import 'dart:typed_data';
import 'dart:ui' as ui;
import 'package:flutter/painting.dart';
import 'frames.dart';

/// Renders the caption of an instant card with Flutter (Vietnamese and any other script) into an
/// alpha mask the frame code can use in its isolate. Plain ASCII captions are left to the built-in
/// bitmap font. Must run on the UI isolate (dart:ui).
Future<FrameSpec> withRenderedCaption(FrameSpec f) async {
  final text = f.caption;
  if (text == null || text.isEmpty || f.captionMask != null || asciiText(text) == text) return f;
  final mask = await renderTextMask(text);
  return mask == null ? f : f.copyWith(captionMask: mask);
}

/// [text] in white on transparent, [size] px font, as an alpha mask (null if it cannot be drawn).
Future<TextMask?> renderTextMask(String text, {double size = 72}) async {
  final tp = TextPainter(
    text: TextSpan(text: text, style: TextStyle(fontSize: size, color: const Color(0xFFFFFFFF), fontStyle: FontStyle.italic)),
    textDirection: TextDirection.ltr,
    maxLines: 1,
  )..layout();
  final w = tp.width.ceil() + 4, h = tp.height.ceil() + 4;
  if (w <= 4 || h <= 4) return null;
  final rec = ui.PictureRecorder();
  tp.paint(Canvas(rec), const Offset(2, 2));
  final image = await rec.endRecording().toImage(w, h);
  final data = await image.toByteData(format: ui.ImageByteFormat.rawRgba);
  image.dispose();
  if (data == null) return null;
  final rgba = data.buffer.asUint8List();
  final alpha = Uint8List(w * h);
  for (var i = 0; i < alpha.length; i++) {
    alpha[i] = rgba[i * 4 + 3];
  }
  return TextMask(alpha, w, h);
}
