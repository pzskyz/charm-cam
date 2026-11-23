import 'dart:ui' as ui;
import 'package:flutter/material.dart';

/// Pinch / double-tap zoom on the developed picture. Shows [image] at once and
/// swaps in a sharper render from [sharper] when it is ready.
class ZoomViewer extends StatefulWidget {
  const ZoomViewer({super.key, required this.image, this.sharper});
  final ui.Image image;
  final Future<ui.Image?> Function()? sharper;

  @override
  State<ZoomViewer> createState() => _ZoomViewerState();
}

class _ZoomViewerState extends State<ZoomViewer> with SingleTickerProviderStateMixin {
  final _ctl = TransformationController();
  late ui.Image _img = widget.image;
  ui.Image? _own;
  bool _loading = false;
  Offset _tap = Offset.zero;
  late final AnimationController _anim = AnimationController(vsync: this, duration: const Duration(milliseconds: 180));

  @override
  void initState() {
    super.initState();
    final s = widget.sharper;
    if (s != null) {
      _loading = true;
      s().then((i) {
        if (!mounted) {
          i?.dispose();
          return;
        }
        setState(() {
          _loading = false;
          if (i != null) _img = _own = i;
        });
      }, onError: (_) {
        if (mounted) setState(() => _loading = false);
      });
    }
  }

  @override
  void dispose() {
    _anim.dispose();
    _ctl.dispose();
    _own?.dispose();
    super.dispose();
  }

  double get _scale => _ctl.value.getMaxScaleOnAxis();

  void _toggle() {
    final from = _ctl.value.clone();
    final to = _scale > 1.05
        ? Matrix4.identity()
        : Matrix4.translationValues(-_tap.dx * 2, -_tap.dy * 2, 0) * Matrix4.diagonal3Values(3, 3, 1);
    // zoom is only scale + translation, so a plain element-wise blend is exact
    void tick() {
      final k = Curves.easeOut.transform(_anim.value);
      final m = Matrix4.zero();
      for (var i = 0; i < 16; i++) {
        m.storage[i] = from.storage[i] + (to.storage[i] - from.storage[i]) * k;
      }
      _ctl.value = m;
    }

    _anim
      ..removeListener(_tick ?? () {})
      ..addListener(_tick = tick)
      ..forward(from: 0);
  }

  VoidCallback? _tick;

  @override
  Widget build(BuildContext context) => Scaffold(
        backgroundColor: Colors.black,
        appBar: AppBar(title: const Text('Zoom'), actions: [
          if (_loading)
            const Padding(padding: EdgeInsets.all(16), child: SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))),
          IconButton(key: const Key('zoom-reset'), tooltip: 'Fit', icon: const Icon(Icons.fit_screen), onPressed: () => _ctl.value = Matrix4.identity()),
        ]),
        body: GestureDetector(
          key: const Key('zoom-area'),
          behavior: HitTestBehavior.opaque,
          onDoubleTapDown: (d) => _tap = d.localPosition,
          onDoubleTap: _toggle,
          child: InteractiveViewer(
            key: const Key('zoom-viewer'),
            transformationController: _ctl,
            minScale: 1,
            maxScale: 12,
            child: SizedBox.expand(child: RawImage(image: _img, fit: BoxFit.contain, filterQuality: FilterQuality.medium)),
          ),
        ),
      );
}
