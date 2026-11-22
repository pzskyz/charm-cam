import 'dart:math' as math;
import 'package:flutter/material.dart';

const brandBrown = Color(0xFF8B5220);
const brandCream = Color(0xFFFFF4E6);

/// The Charm-Cam aperture mark (same geometry as the launcher icon).
class ApertureMark extends StatelessWidget {
  const ApertureMark({super.key, this.size = 28, this.badge = true, this.turns = 0});
  final double size;
  final bool badge; // brown disc behind the blades
  final double turns; // rotation in full turns (used by the loader)

  @override
  Widget build(BuildContext context) => SizedBox(
        width: size,
        height: size,
        child: Transform.rotate(angle: turns * 2 * math.pi, child: CustomPaint(painter: _AperturePainter(badge))),
      );
}

class _AperturePainter extends CustomPainter {
  _AperturePainter(this.badge);
  final bool badge;

  @override
  void paint(Canvas canvas, Size s) {
    final c = Offset(s.width / 2, s.height / 2);
    final r = s.width / 2;
    if (badge) canvas.drawCircle(c, r, Paint()..color = brandBrown);
    final ringR = r * 0.80;
    canvas.drawCircle(
        c, ringR, Paint()..color = brandCream..style = PaintingStyle.stroke..strokeWidth = r * 0.07);
    final rb = ringR * 0.93;
    Offset pt(double radius, double deg) =>
        c + Offset(radius * math.cos(deg * math.pi / 180), radius * math.sin(deg * math.pi / 180));
    final blade = Paint()..color = brandCream;
    final seam = Paint()..color = brandBrown..strokeWidth = r * 0.024;
    for (var i = 0; i < 6; i++) {
      final a = i * 60.0 - 90;
      final path = Path()
        ..moveTo(pt(rb, a).dx, pt(rb, a).dy)
        ..lineTo(pt(rb, a + 62).dx, pt(rb, a + 62).dy)
        ..lineTo(pt(rb * 0.34, a + 118).dx, pt(rb * 0.34, a + 118).dy)
        ..close();
      canvas.drawPath(path, blade);
    }
    for (var i = 0; i < 6; i++) {
      final a = i * 60.0 - 90 + 62;
      canvas.drawLine(pt(rb * 0.34, a + 56), pt(rb, a), seam);
    }
  }

  @override
  bool shouldRepaint(_AperturePainter old) => old.badge != badge;
}

/// "Charm-Cam" wordmark with the aperture mark.
class BrandTitle extends StatelessWidget {
  const BrandTitle({super.key});

  @override
  Widget build(BuildContext context) => Row(mainAxisSize: MainAxisSize.min, children: [
        const ApertureMark(size: 30),
        const SizedBox(width: 10),
        Text.rich(
          TextSpan(children: [
            TextSpan(
                text: 'CHARM',
                style: TextStyle(fontWeight: FontWeight.w800, letterSpacing: 2.4, color: Theme.of(context).colorScheme.onSurface)),
            const TextSpan(text: ' · ', style: TextStyle(color: brandBrown, fontWeight: FontWeight.w900)),
            const TextSpan(text: 'CAM', style: TextStyle(fontWeight: FontWeight.w300, letterSpacing: 2.4)),
          ]),
          style: const TextStyle(fontSize: 18),
        ),
      ]);
}

/// Loading indicator: the aperture blades slowly turning, with an optional caption.
class ApertureLoader extends StatefulWidget {
  const ApertureLoader({super.key, this.size = 64, this.label});
  final double size;
  final String? label;

  @override
  State<ApertureLoader> createState() => _ApertureLoaderState();
}

class _ApertureLoaderState extends State<ApertureLoader> with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(vsync: this, duration: const Duration(milliseconds: 2400))..repeat();

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Column(mainAxisSize: MainAxisSize.min, children: [
        AnimatedBuilder(
          animation: _c,
          builder: (_, _) => Opacity(
            opacity: 0.75 + 0.25 * math.sin(_c.value * 2 * math.pi),
            child: ApertureMark(size: widget.size, turns: Curves.easeInOut.transform(_c.value)),
          ),
        ),
        if (widget.label != null) ...[
          const SizedBox(height: 16),
          Text(widget.label!, style: Theme.of(context).textTheme.bodyMedium),
        ],
      ]);
}
