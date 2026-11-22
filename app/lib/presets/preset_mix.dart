import 'package:flutter/material.dart';
import '../look/film_look.dart';
import '../look/samples.dart';
import 'preset.dart';
import 'preset_detail.dart';
import 'preset_store.dart';

/// Blend two presets with a slider and save the result as a new preset.
class PresetMixScreen extends StatefulWidget {
  const PresetMixScreen({super.key, required this.presets, required this.a, required this.library, this.sample});
  final PresetStore presets;
  final Preset a;
  final SampleLibrary library;
  final Sample? sample;

  @override
  State<PresetMixScreen> createState() => _PresetMixScreenState();
}

class _PresetMixScreenState extends State<PresetMixScreen> {
  Preset? b;
  double t = 0.5;
  late Sample sample = widget.sample ?? samples.firstWhere((s) => s.group == 'Neutral');

  Future<void> _chooseB() async {
    final list = widget.presets.list().where((p) => p.id != widget.a.id).toList();
    final p = await showModalBottomSheet<Preset>(
      context: context,
      isScrollControlled: true,
      builder: (ctx) => DraggableScrollableSheet(
        expand: false,
        initialChildSize: 0.7,
        builder: (_, c) => ListView(controller: c, children: [
          for (final x in list) ListTile(key: Key('mix-pick-${x.id}'), dense: true, title: Text(x.name), subtitle: Text(x.desc), onTap: () => Navigator.pop(ctx, x)),
        ]),
      ),
    );
    if (p != null) setState(() => b = p);
  }

  Future<void> _save() async {
    final n = await askName(context, title: 'Save mix', initial: '${widget.a.name} + ${b!.name}');
    if (n == null || !mounted) return;
    final p = await widget.presets.create(
        name: n, look: FilmLook.lerp(widget.a.look, b!.look, t), tags: {...widget.a.tags, ...b!.tags}.difference({'Li', 'Ka'}));
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Saved "${p.name}"')));
    Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final look = b == null ? widget.a.look : FilmLook.lerp(widget.a.look, b!.look, t);
    return Scaffold(
      appBar: AppBar(title: const Text('Mix')),
      body: ListView(children: [
        SamplePreview(library: widget.library, sample: sample, look: look, height: 260),
        SampleChips(sample: sample, onChanged: (s) => setState(() => sample = s)),
        ListTile(
          title: Text(widget.a.name),
          trailing: OutlinedButton(key: const Key('mix-choose'), onPressed: _chooseB, child: Text(b?.name ?? 'Choose preset')),
        ),
        if (b != null) ...[
          Padding(padding: const EdgeInsets.symmetric(horizontal: 16), child: Text('${widget.a.name} ${((1 - t) * 100).round()}% · ${b!.name} ${(t * 100).round()}%')),
          Slider(key: const Key('mix-slider'), value: t, divisions: 20, onChanged: (v) => setState(() => t = v)),
          Padding(
            padding: const EdgeInsets.all(16),
            child: FilledButton(key: const Key('mix-save'), onPressed: _save, child: const Text('Save as new preset')),
          ),
        ],
      ]),
    );
  }
}
