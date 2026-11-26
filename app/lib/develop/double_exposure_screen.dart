import 'dart:async';
import 'dart:io';
import 'dart:typed_data';
import 'package:flutter/material.dart';
import '../look/double_exposure.dart';
import '../transfer/photo_saver.dart';
import 'photo_picker.dart';

/// Pick two photos, see them on one frame, save the result to the gallery.
class DoubleExposureScreen extends StatefulWidget {
  const DoubleExposureScreen({super.key, required this.picker, required this.saver, this.blend = blendExposuresAsync});
  final PhotoPicker picker;
  final PhotoSaver saver;
  final Future<Uint8List?> Function(Uint8List a, Uint8List b, ExposureBlend mode, double mix, {int? maxSide}) blend;

  @override
  State<DoubleExposureScreen> createState() => _DoubleExposureScreenState();
}

class _DoubleExposureScreenState extends State<DoubleExposureScreen> {
  Uint8List? first, second, preview;
  ExposureBlend mode = ExposureBlend.screen;
  double mix = 0.7;
  bool busy = false, saving = false;
  int _gen = 0;

  Future<void> _pick(bool isFirst) async {
    final path = await widget.picker.pick();
    if (path == null) return;
    final bytes = await File(path).readAsBytes();
    if (!mounted) return;
    setState(() => isFirst ? first = bytes : second = bytes);
    _render();
  }

  Future<void> _render() async {
    final a = first, b = second;
    if (a == null || b == null) return;
    final gen = ++_gen;
    setState(() => busy = true);
    final p = await widget.blend(a, b, mode, mix, maxSide: 900);
    if (!mounted || gen != _gen) return;
    setState(() {
      preview = p;
      busy = false;
    });
  }

  Future<void> _save() async {
    final a = first, b = second;
    if (a == null || b == null) return;
    setState(() => saving = true);
    final out = await widget.blend(a, b, mode, mix);
    if (out != null) await widget.saver.save(out, 'double_${DateTime.now().millisecondsSinceEpoch}');
    if (!mounted) return;
    setState(() => saving = false);
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: Text(out == null ? 'Could not read one of the photos' : 'Saved to the gallery (album "Charm-Cam")')));
  }

  Widget _slot(String label, Uint8List? bytes, bool isFirst) => Expanded(
        child: InkWell(
          key: Key(isFirst ? 'dx-first' : 'dx-second'),
          onTap: () => _pick(isFirst),
          borderRadius: BorderRadius.circular(10),
          child: AspectRatio(
            aspectRatio: 1,
            child: Container(
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(10),
                color: Theme.of(context).colorScheme.surfaceContainerHighest,
              ),
              clipBehavior: Clip.antiAlias,
              child: bytes == null
                  ? Center(child: Column(mainAxisSize: MainAxisSize.min, children: [const Icon(Icons.add_photo_alternate_outlined), Text(label)]))
                  : Image.memory(bytes, fit: BoxFit.cover, cacheWidth: 400),
            ),
          ),
        ),
      );

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: const Text('Double exposure')),
        body: ListView(padding: const EdgeInsets.all(16), children: [
          Row(children: [_slot('First', first, true), const SizedBox(width: 12), _slot('Second', second, false)]),
          const SizedBox(height: 12),
          Wrap(spacing: 8, children: [
            for (final m in ExposureBlend.values)
              ChoiceChip(
                key: Key('dx-${m.name}'),
                label: Text(switch (m) { ExposureBlend.screen => 'Film (screen)', ExposureBlend.lighten => 'Lighten', ExposureBlend.average => 'Mix' }),
                selected: mode == m,
                onSelected: (_) {
                  setState(() => mode = m);
                  _render();
                },
              ),
          ]),
          Row(children: [
            const Text('Second exposure'),
            Expanded(
              child: Slider(
                key: const Key('dx-mix'),
                value: mix,
                min: 0.2,
                max: 1,
                onChanged: (v) => setState(() => mix = v),
                onChangeEnd: (_) => _render(),
              ),
            ),
          ]),
          if (preview != null)
            Stack(alignment: Alignment.center, children: [
              Image.memory(preview!, key: const Key('dx-preview'), gaplessPlayback: true),
              if (busy) const CircularProgressIndicator(),
            ])
          else
            Padding(
              padding: const EdgeInsets.all(24),
              child: busy
                  ? const Center(child: CircularProgressIndicator())
                  : const Text('Pick two photos: the second is laid over the first, like winding the film back.', textAlign: TextAlign.center),
            ),
          const SizedBox(height: 12),
          FilledButton.icon(
            key: const Key('dx-save'),
            icon: saving ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2)) : const Icon(Icons.save_alt),
            label: const Text('Save to gallery'),
            onPressed: first == null || second == null || saving ? null : _save,
          ),
        ]),
      );
}
