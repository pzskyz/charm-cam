import 'dart:math' as math;
import 'dart:ui' as ui;
import 'package:flutter/material.dart';

/// Aspect presets. `null` ratio = freeform, [original] = same shape as the photo.
class CropAspect {
  const CropAspect(this.label, this.ratio, {this.original = false});
  final String label;
  final double? ratio; // width / height
  final bool original;
}

const cropAspects = [
  CropAspect('Free', null),
  CropAspect('Original', null, original: true),
  CropAspect('1:1', 1),
  CropAspect('4:3', 4 / 3),
  CropAspect('3:4', 3 / 4),
  CropAspect('3:2', 3 / 2),
  CropAspect('2:3', 2 / 3),
  CropAspect('16:9', 16 / 9),
  CropAspect('9:16', 9 / 16),
];

enum _Grip { none, move, tl, tr, bl, br, left, right, top, bottom }

/// What the crop editor returns: the normalised crop (0..1) and the straighten
/// angle as the user sees it (degrees clockwise).
typedef CropResult = ({Rect crop, double angle});

/// Full-screen crop editor with a straighten slider. Pops a [CropResult], or
/// null when cancelled. [image] is the photo in its final orientation, uncropped.
/// [straighten] returns that picture turned by the given visual angle (small, fast).
class CropScreen extends StatefulWidget {
  const CropScreen(
      {super.key, required this.image, this.initial = const Rect.fromLTRB(0, 0, 1, 1), this.straighten, this.angle = 0});
  final ui.Image image;
  final Rect initial;
  final double angle;
  final Future<ui.Image> Function(double visualAngle)? straighten;

  @override
  State<CropScreen> createState() => _CropScreenState();
}

class _CropScreenState extends State<CropScreen> {
  static const _min = 0.06, _grab = 30.0;
  late Rect crop = widget.initial;
  CropAspect aspect = cropAspects.first;
  _Grip grip = _Grip.none;
  Offset pt = Offset.zero; // unclamped position of the dragged corner (normalised)
  late ui.Image image = widget.image;
  final _made = <ui.Image>[];
  late double angle = widget.angle;
  bool _busy = false;
  double? _pending;
  double get imgAspect => image.width / image.height;

  Future<void> _turn(double a) async {
    angle = a;
    crop = const Rect.fromLTRB(0, 0, 1, 1); // the frame changed
    setState(() {});
    final f = widget.straighten;
    if (f == null) return;
    _pending = a;
    if (_busy) return;
    _busy = true;
    while (_pending != null && mounted) {
      final v = _pending!;
      _pending = null;
      final im = await f(v);
      if (!mounted) {
        im.dispose();
        break;
      }
      _made.add(im);
      setState(() => image = im);
    }
    _busy = false;
  }

  @override
  void dispose() {
    for (final i in _made) {
      i.dispose();
    }
    super.dispose();
  }

  double? get ratio => aspect.original ? imgAspect : aspect.ratio;

  /// Largest rectangle of [ratio] that fits the image, centred on the current crop.
  void _fit(double ratio) {
    // normalised height = width * imgAspect / ratio
    var w = 1.0, h = imgAspect / ratio;
    if (h > 1) {
      h = 1;
      w = ratio / imgAspect;
    }
    final c = crop.center;
    final l = (c.dx - w / 2).clamp(0.0, 1 - w), t = (c.dy - h / 2).clamp(0.0, 1 - h);
    crop = Rect.fromLTWH(l, t, w, h);
  }

  void _setAspect(CropAspect a) {
    setState(() {
      aspect = a;
      final r = ratio;
      if (r != null) _fit(r);
    });
  }

  Rect _imageRect(Size box) {
    final k = math.min(box.width / image.width, box.height / image.height);
    final w = image.width * k, h = image.height * k;
    return Rect.fromLTWH((box.width - w) / 2, (box.height - h) / 2, w, h);
  }

  Rect _px(Rect img) => Rect.fromLTRB(img.left + crop.left * img.width, img.top + crop.top * img.height,
      img.left + crop.right * img.width, img.top + crop.bottom * img.height);

  _Grip _hit(Offset p, Rect c) {
    bool near(Offset a) => (p - a).distance < _grab;
    if (near(c.topLeft)) return _Grip.tl;
    if (near(c.topRight)) return _Grip.tr;
    if (near(c.bottomLeft)) return _Grip.bl;
    if (near(c.bottomRight)) return _Grip.br;
    if (ratio == null) {
      final inX = p.dx > c.left && p.dx < c.right, inY = p.dy > c.top && p.dy < c.bottom;
      if (inY && (p.dx - c.left).abs() < _grab / 2) return _Grip.left;
      if (inY && (p.dx - c.right).abs() < _grab / 2) return _Grip.right;
      if (inX && (p.dy - c.top).abs() < _grab / 2) return _Grip.top;
      if (inX && (p.dy - c.bottom).abs() < _grab / 2) return _Grip.bottom;
    }
    return c.inflate(8).contains(p) ? _Grip.move : _Grip.none;
  }

  void _start(Offset p, Rect img) {
    grip = _hit(p, _px(img));
    pt = switch (grip) {
      _Grip.tl => crop.topLeft,
      _Grip.tr => crop.topRight,
      _Grip.bl => crop.bottomLeft,
      _Grip.br => crop.bottomRight,
      _ => Offset.zero,
    };
  }

  void _update(Offset d, Rect img) {
    final dx = d.dx / img.width, dy = d.dy / img.height;
    switch (grip) {
      case _Grip.none:
        return;
      case _Grip.move:
        final l = (crop.left + dx).clamp(0.0, 1 - crop.width), t = (crop.top + dy).clamp(0.0, 1 - crop.height);
        crop = Rect.fromLTWH(l, t, crop.width, crop.height);
      case _Grip.left:
        crop = Rect.fromLTRB((crop.left + dx).clamp(0.0, crop.right - _min), crop.top, crop.right, crop.bottom);
      case _Grip.right:
        crop = Rect.fromLTRB(crop.left, crop.top, (crop.right + dx).clamp(crop.left + _min, 1.0), crop.bottom);
      case _Grip.top:
        crop = Rect.fromLTRB(crop.left, (crop.top + dy).clamp(0.0, crop.bottom - _min), crop.right, crop.bottom);
      case _Grip.bottom:
        crop = Rect.fromLTRB(crop.left, crop.top, crop.right, (crop.bottom + dy).clamp(crop.top + _min, 1.0));
      case _Grip.tl || _Grip.tr || _Grip.bl || _Grip.br:
        pt += Offset(dx, dy);
        final anchor = switch (grip) {
          _Grip.tl => crop.bottomRight,
          _Grip.tr => crop.bottomLeft,
          _Grip.bl => crop.topRight,
          _ => crop.topLeft,
        };
        crop = _corner(anchor, pt);
    }
    setState(() {});
  }

  Rect _corner(Offset a, Offset p) {
    final sx = p.dx >= a.dx ? 1.0 : -1.0, sy = p.dy >= a.dy ? 1.0 : -1.0;
    final maxW = sx > 0 ? 1 - a.dx : a.dx, maxH = sy > 0 ? 1 - a.dy : a.dy;
    var w = (p.dx - a.dx).abs(), h = (p.dy - a.dy).abs();
    final r = ratio;
    if (r != null) {
      w = math.max(w, h * r / imgAspect);
      h = w * imgAspect / r;
      final k = math.min(1.0, math.min(maxW / w, maxH / h));
      w *= k;
      h *= k;
    } else {
      w = w.clamp(_min, maxW);
      h = h.clamp(_min, maxH);
    }
    w = math.max(w, _min);
    h = r == null ? math.max(h, _min) : w * imgAspect / r;
    final e = Offset(a.dx + sx * w, a.dy + sy * h);
    return Rect.fromPoints(a, e);
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        backgroundColor: Colors.black,
        appBar: AppBar(
          title: const Text('Crop'),
          actions: [
            TextButton(
              key: const Key('crop-reset'),
              onPressed: () {
                aspect = cropAspects.first;
                if (angle != 0) {
                  _turn(0);
                } else {
                  setState(() => crop = const Rect.fromLTRB(0, 0, 1, 1));
                }
              },
              child: const Text('Reset'),
            ),
            TextButton(key: const Key('crop-done'), onPressed: () => Navigator.of(context).pop((crop: crop, angle: angle)), child: const Text('Done')),
          ],
        ),
        body: Column(children: [
          Expanded(
            child: LayoutBuilder(builder: (context, c) {
              final img = _imageRect(c.biggest);
              return GestureDetector(
                key: const Key('crop-area'),
                behavior: HitTestBehavior.opaque,
                onPanStart: (d) => _start(d.localPosition, img),
                onPanUpdate: (d) => _update(d.delta, img),
                onPanEnd: (_) => grip = _Grip.none,
                child: Stack(children: [
                  Positioned.fromRect(rect: img, child: RawImage(image: image, fit: BoxFit.fill)),
                  Positioned.fill(child: CustomPaint(painter: _CropPainter(_px(img), img))),
                ]),
              );
            }),
          ),
          if (widget.straighten != null)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12),
              child: Row(children: [
                const Icon(Icons.straighten, color: Colors.white70, size: 20),
                Expanded(
                  child: Slider(
                    key: const Key('crop-angle'),
                    min: -45,
                    max: 45,
                    divisions: 180,
                    value: angle.clamp(-45.0, 45.0),
                    onChanged: _turn,
                  ),
                ),
                SizedBox(
                    width: 48,
                    child: Text('${angle.toStringAsFixed(1)}°', key: const Key('crop-angle-label'), style: const TextStyle(color: Colors.white))),
              ]),
            ),
          SizedBox(
            height: 56,
            child: ListView(scrollDirection: Axis.horizontal, padding: const EdgeInsets.symmetric(horizontal: 8), children: [
              for (final a in cropAspects)
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 3, vertical: 10),
                  child: ChoiceChip(
                    key: Key('crop-${a.label}'),
                    label: Text(a.label),
                    selected: aspect == a,
                    onSelected: (_) => _setAspect(a),
                  ),
                ),
            ]),
          ),
          const SizedBox(height: 8),
        ]),
      );
}

class _CropPainter extends CustomPainter {
  _CropPainter(this.crop, this.image);
  final Rect crop, image;

  @override
  void paint(Canvas canvas, Size size) {
    final dim = Paint()..color = const Color(0x99000000);
    canvas.drawPath(Path.combine(PathOperation.difference, Path()..addRect(image), Path()..addRect(crop)), dim);
    final line = Paint()
      ..color = Colors.white
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.5;
    canvas.drawRect(crop, line);
    final thin = Paint()
      ..color = const Color(0x66FFFFFF)
      ..strokeWidth = 0.8;
    for (var i = 1; i < 3; i++) {
      canvas.drawLine(Offset(crop.left + crop.width * i / 3, crop.top), Offset(crop.left + crop.width * i / 3, crop.bottom), thin);
      canvas.drawLine(Offset(crop.left, crop.top + crop.height * i / 3), Offset(crop.right, crop.top + crop.height * i / 3), thin);
    }
    final h = Paint()
      ..color = Colors.white
      ..strokeWidth = 4
      ..strokeCap = StrokeCap.square;
    const L = 18.0;
    void corner(Offset o, double sx, double sy) {
      canvas.drawLine(o, o + Offset(sx * L, 0), h);
      canvas.drawLine(o, o + Offset(0, sy * L), h);
    }

    corner(crop.topLeft, 1, 1);
    corner(crop.topRight, -1, 1);
    corner(crop.bottomLeft, 1, -1);
    corner(crop.bottomRight, -1, -1);
  }

  @override
  bool shouldRepaint(_CropPainter o) => o.crop != crop || o.image != image;
}
