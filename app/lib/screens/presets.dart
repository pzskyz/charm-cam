import 'package:flutter/material.dart';
import '../link/camera_link.dart';
import '../protocol.dart';

class PresetsScreen extends StatefulWidget {
  const PresetsScreen({super.key, required this.link});
  final CameraLink link;

  @override
  State<PresetsScreen> createState() => _PresetsScreenState();
}

class _PresetsScreenState extends State<PresetsScreen> {
  late List<FilmParams> draft = List.of(widget.link.presets);
  bool saving = false;

  bool get dirty {
    final cur = widget.link.presets;
    for (var i = 0; i < cur.length; i++) {
      if (cur[i] != draft[i]) return true;
    }
    return false;
  }

  Future<void> save() async {
    setState(() => saving = true);
    final ok = await widget.link.writePresets(draft);
    if (!mounted) return;
    setState(() => saving = false);
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(ok ? 'Saved to camera' : 'Camera rejected the presets')));
  }

  Future<void> reset() async {
    await widget.link.command('presets:reset');
    if (mounted) setState(() => draft = List.of(widget.link.presets));
  }

  @override
  Widget build(BuildContext context) {
    final films = widget.link.films;
    return Scaffold(
      appBar: AppBar(title: const Text('Film presets'), actions: [
        TextButton(key: const Key('reset'), onPressed: reset, child: const Text('Factory reset')),
        TextButton(
          key: const Key('save'),
          onPressed: dirty && !saving ? save : null,
          child: const Text('Save'),
        ),
      ]),
      body: ListView.builder(
        itemCount: films.length,
        itemBuilder: (_, i) => ExpansionTile(
          key: Key('preset-${films[i]}'),
          title: Text(films[i]),
          subtitle: Text(_summary(draft[i])),
          children: [
            _slider('Brightness', draft[i].brightness, (v) => draft[i] = draft[i].copyWith(brightness: v)),
            _slider('Saturation', draft[i].saturation, (v) => draft[i] = draft[i].copyWith(saturation: v)),
            _slider('Contrast', draft[i].contrast, (v) => draft[i] = draft[i].copyWith(contrast: v)),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: DropdownButton<int>(
                isExpanded: true,
                value: draft[i].effect,
                items: [
                  for (var e = 0; e < effectNames.length; e++)
                    DropdownMenuItem(value: e, child: Text('Effect: ${effectNames[e]}')),
                ],
                onChanged: (v) => setState(() => draft[i] = draft[i].copyWith(effect: v)),
              ),
            ),
          ],
        ),
      ),
    );
  }

  String _summary(FilmParams p) =>
      'bri ${p.brightness}  sat ${p.saturation}  con ${p.contrast}  ${effectNames[p.effect]}';

  Widget _slider(String label, int value, void Function(int) set) => ListTile(
        title: Text('$label: $value'),
        subtitle: Slider(
          min: -2,
          max: 2,
          divisions: 4,
          value: value.toDouble(),
          onChanged: (v) => setState(() => set(v.round())),
        ),
      );
}
