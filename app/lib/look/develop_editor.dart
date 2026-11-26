import 'package:flutter/material.dart';
import 'film_look.dart';

/// Phone-side "develop" controls: tone, colour, 8 colour bands, split toning,
/// black & white mixer, texture, and a Fuji-style white balance shift grid.
class DevelopEditor extends StatelessWidget {
  const DevelopEditor({super.key, required this.look, required this.onChanged});
  final FilmLook look;
  final ValueChanged<FilmLook> onChanged;

  @override
  Widget build(BuildContext context) {
    final l = look;
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      _section('White balance shift', initiallyExpanded: true, children: [
        Center(child: WbGrid(temp: l.temp, tint: l.tint, onChanged: (t, ti) => onChanged(l.copyWith(temp: t, tint: ti)))),
        Padding(
          padding: const EdgeInsets.all(8),
          child: Text('Amber ${_pct(l.temp)}   Magenta ${_pct(l.tint)}  (drag; double-tap to centre)',
              style: const TextStyle(fontSize: 12)),
        ),
      ]),
      _section('Tone', children: [
        _s('Exposure', l.exposure, -1, 1, (v) => onChanged(l.copyWith(exposure: v))),
        _s('Contrast', l.contrast, -1, 1, (v) => onChanged(l.copyWith(contrast: v))),
        _s('Highlights', l.highlights, -1, 1, (v) => onChanged(l.copyWith(highlights: v))),
        _s('Shadows', l.shadows, -1, 1, (v) => onChanged(l.copyWith(shadows: v))),
        _s('Fade', l.fade, 0, 1, (v) => onChanged(l.copyWith(fade: v))),
      ]),
      _section('Colour', children: [
        _s('Saturation', l.saturation, -1, 1, (v) => onChanged(l.copyWith(saturation: v))),
        _s('Vibrance', l.vibrance, -1, 1, (v) => onChanged(l.copyWith(vibrance: v))),
      ]),
      _section('Colour bands', children: [
        for (var i = 0; i < 8; i++) _band(i),
      ]),
      _section('Split toning', children: [
        _tint('Shadows', l.shadowTint, (c) => onChanged(l.copyWith(shadowTint: c))),
        _s('Shadow amount', l.shadowAmt, 0, 1, (v) => onChanged(l.copyWith(shadowAmt: v))),
        _tint('Highlights', l.highlightTint, (c) => onChanged(l.copyWith(highlightTint: c))),
        _s('Highlight amount', l.highlightAmt, 0, 1, (v) => onChanged(l.copyWith(highlightAmt: v))),
        _s('Balance', l.balance, -1, 1, (v) => onChanged(l.copyWith(balance: v))),
      ]),
      _section('Black & white', children: [
        SwitchListTile(
          dense: true,
          title: const Text('Black & white'),
          value: l.mono,
          onChanged: (v) => onChanged(l.copyWith(mono: v)),
        ),
        if (l.mono) ...[
          _s('Red filter', l.mixR, 0, 1, (v) => onChanged(l.copyWith(mixR: v))),
          _s('Green filter', l.mixG, 0, 1, (v) => onChanged(l.copyWith(mixG: v))),
          _s('Blue filter', l.mixB, 0, 1, (v) => onChanged(l.copyWith(mixB: v))),
        ],
      ]),
      _section('Texture', children: [
        _s('Grain', l.grain, 0, 1, (v) => onChanged(l.copyWith(grain: v))),
        _s('Grain size', l.grainSize, 0, 1, (v) => onChanged(l.copyWith(grainSize: v))),
        _s('Vignette', l.vignette, 0, 1, (v) => onChanged(l.copyWith(vignette: v))),
        _s('Light leak', l.leak, 0, 1, (v) => onChanged(l.copyWith(leak: v))),
        _s('Dust & scratches', l.dust, 0, 1, (v) => onChanged(l.copyWith(dust: v))),
      ]),
    ]);
  }

  static String _pct(double v) => '${(v * 100).round()}%';

  Widget _section(String title, {required List<Widget> children, bool initiallyExpanded = false}) => ExpansionTile(
        key: PageStorageKey('dev-$title'),
        title: Text(title),
        initiallyExpanded: initiallyExpanded,
        children: children,
      );

  Widget _s(String title, double v, double min, double max, ValueChanged<double> set) => ListTile(
        dense: true,
        title: Text('$title: ${v.toStringAsFixed(2)}'),
        subtitle: Slider(min: min, max: max, value: v.clamp(min, max), onChanged: set),
      );

  Widget _band(int i) {
    final b = look.bands[i];
    return ExpansionTile(
      key: PageStorageKey('band-$i'),
      dense: true,
      leading: CircleAvatar(radius: 8, backgroundColor: Color(0xFF000000 | bandSwatch[i])),
      title: Text(bandNames[i]),
      children: [
        _s('Hue', b.hue, -1, 1, (v) => onChanged(look.withBand(i, Band(v, b.sat, b.lum)))),
        _s('Saturation', b.sat, -1, 1, (v) => onChanged(look.withBand(i, Band(b.hue, v, b.lum)))),
        _s('Luminance', b.lum, -1, 1, (v) => onChanged(look.withBand(i, Band(b.hue, b.sat, v)))),
      ],
    );
  }

  Widget _tint(String title, int color, ValueChanged<int> set) => Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
        child: Wrap(spacing: 8, runSpacing: 4, crossAxisAlignment: WrapCrossAlignment.center, children: [
          SizedBox(width: 84, child: Text(title)),
          for (final c in _palette)
            GestureDetector(
              onTap: () => set(c),
              child: Container(
                width: 26,
                height: 26,
                decoration: BoxDecoration(
                  color: Color(0xFF000000 | c),
                  shape: BoxShape.circle,
                  border: Border.all(color: c == color ? Colors.white : Colors.black26, width: c == color ? 3 : 1),
                ),
              ),
            ),
        ]),
      );

  static const _palette = [
    0x0B3A52, 0x0A2A5C, 0x2040A0, 0x1F5A5A, 0x1F5A48, 0x3B2410, 0x6A0A00, 0x4A3B2A, 0x808080,
    0xFFC070, 0xFFA840, 0xFF9C8C, 0xFFE9A8, 0xE8FFF0, 0xC8F060, 0x9ECBFF, 0xFFE0EE,
  ];
}

/// Two-axis white balance shift pad (like Fujifilm's WB shift grid):
/// right = amber, left = blue, up = magenta, down = green.
class WbGrid extends StatelessWidget {
  const WbGrid({super.key, required this.temp, required this.tint, required this.onChanged, this.size = 200});
  final double temp, tint, size;
  final void Function(double temp, double tint) onChanged;

  void _at(Offset p) {
    double n(double v) => ((v / size) * 2 - 1).clamp(-1.0, 1.0);
    // snap to the 1/5 grid steps
    double snap(double v) => (v * 5).round() / 5;
    onChanged(snap(n(p.dx)), snap(-n(p.dy)));
  }

  @override
  Widget build(BuildContext context) => GestureDetector(
        key: const Key('wb-grid'),
        onPanStart: (d) => _at(d.localPosition),
        onPanUpdate: (d) => _at(d.localPosition),
        onTapDown: (d) => _at(d.localPosition),
        onDoubleTap: () => onChanged(0, 0),
        child: CustomPaint(size: Size(size, size), painter: _WbPainter(temp, tint)),
      );
}

class _WbPainter extends CustomPainter {
  _WbPainter(this.temp, this.tint);
  final double temp, tint;

  @override
  void paint(Canvas c, Size s) {
    // y up = magenta, y down = green; x left = blue, x right = amber
    const topL = Color(0xFF6A5CD8), topR = Color(0xFFE0689A), botL = Color(0xFF2E9CC8), botR = Color(0xFFC8B83C);
    final rect = Offset.zero & s;
    final rr = RRect.fromRectAndRadius(rect, const Radius.circular(8));
    c.save();
    c.clipRRect(rr);
    c.drawRect(rect, Paint()..shader = LinearGradient(colors: [topL, botL], begin: Alignment.topCenter, end: Alignment.bottomCenter).createShader(rect));
    c.drawRect(
        rect,
        Paint()
          ..shader = LinearGradient(colors: [topR.withValues(alpha: 0), botR.withValues(alpha: 0)], begin: Alignment.centerLeft, end: Alignment.centerRight).createShader(rect));
    final h = Paint()..shader = LinearGradient(colors: [topL.withValues(alpha: 0.0), topR], begin: Alignment.centerLeft, end: Alignment.centerRight).createShader(rect);
    c.drawRect(Rect.fromLTWH(0, 0, s.width, s.height / 2), h);
    final h2 = Paint()..shader = LinearGradient(colors: [botL.withValues(alpha: 0.0), botR], begin: Alignment.centerLeft, end: Alignment.centerRight).createShader(rect);
    c.drawRect(Rect.fromLTWH(0, s.height / 2, s.width, s.height / 2), h2);
    c.restore();
    final line = Paint()..color = Colors.white38..strokeWidth = 1;
    for (var i = 1; i < 10; i++) {
      c.drawLine(Offset(s.width * i / 10, 0), Offset(s.width * i / 10, s.height), line);
      c.drawLine(Offset(0, s.height * i / 10), Offset(s.width, s.height * i / 10), line);
    }
    final mid = Paint()..color = Colors.white..strokeWidth = 2;
    c.drawLine(Offset(s.width / 2, 0), Offset(s.width / 2, s.height), mid);
    c.drawLine(Offset(0, s.height / 2), Offset(s.width, s.height / 2), mid);
    final p = Offset((temp + 1) / 2 * s.width, (1 - tint) / 2 * s.height);
    c.drawCircle(p, 10, Paint()..color = Colors.white);
    c.drawCircle(p, 10, Paint()..color = Colors.black87..style = PaintingStyle.stroke..strokeWidth = 2);
  }

  @override
  bool shouldRepaint(_WbPainter old) => old.temp != temp || old.tint != tint;
}
