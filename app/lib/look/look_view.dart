import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import '../protocol.dart';
import 'samples.dart';

/// Shows [sample] as it would look with [params]. Re-renders when either changes;
/// the previous picture stays on screen meanwhile (no flicker while dragging sliders).
class LookView extends StatefulWidget {
  const LookView({super.key, required this.library, required this.sample, required this.params, this.width = 480});
  final SampleLibrary library;
  final Sample sample;
  final FilmParams params;
  final int width;

  @override
  State<LookView> createState() => _LookViewState();
}

class _LookViewState extends State<LookView> {
  ui.Image? _img;
  int _token = 0;

  @override
  void initState() {
    super.initState();
    _render();
  }

  @override
  void didUpdateWidget(LookView old) {
    super.didUpdateWidget(old);
    if (old.sample != widget.sample || old.params != widget.params || old.width != widget.width) _render();
  }

  Future<void> _render() async {
    final t = ++_token;
    final img = await widget.library.render(widget.sample, widget.params, width: widget.width);
    if (!mounted || t != _token) {
      img.dispose();
      return;
    }
    setState(() {
      _img?.dispose();
      _img = img;
    });
  }

  @override
  void dispose() {
    _img?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AspectRatio(
        aspectRatio: 4 / 3,
        child: _img == null
            ? const ColoredBox(color: Colors.black12)
            : RawImage(image: _img, fit: BoxFit.cover),
      );
}
