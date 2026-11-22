import 'package:flutter/material.dart';
import '../films_data.dart';
import '../link/camera_link.dart';
import '../look/develop_editor.dart';
import '../look/film_look.dart';
import '../look/film_strip.dart';
import '../look/look_store.dart';
import '../look/look_view.dart';
import '../look/samples.dart';
import '../protocol.dart';

class PresetsScreen extends StatefulWidget {
  const PresetsScreen({super.key, required this.link, required this.library, required this.looks});
  final LookStore looks;
  final CameraLink link;
  final SampleLibrary library;

  @override
  State<PresetsScreen> createState() => _PresetsScreenState();
}

class _PresetsScreenState extends State<PresetsScreen> {
  late List<FilmParams> draft = List.of(widget.link.presets);
  late String selected = widget.link.films.isEmpty ? '' : widget.link.films.first;
  Sample sample = samples.first;
  LookStore get looks => widget.looks;
  FilmLook get look => looks.lookOf(selected);
  bool saving = false;

  int get index => widget.link.films.indexOf(selected);

  Set<String> get edited {
    final cur = widget.link.presets, films = widget.link.films;
    return {
      for (var i = 0; i < cur.length && i < draft.length; i++)
        if (cur[i] != draft[i]) films[i]
    };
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

  void change(FilmParams Function(FilmParams) f) => setState(() => draft[index] = f(draft[index]));

  void restoreFactory() {
    final f = factoryFilms.where((x) => x.id == selected).firstOrNull;
    if (f != null) change((_) => f.factory);
  }

  @override
  void initState() {
    super.initState();
    widget.link.addListener(_onLink);
  }

  void _onLink() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    widget.link.removeListener(_onLink);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final films = widget.link.films;
    final p = index >= 0 ? draft[index] : const FilmParams(0, 0, 0, 0);
    final dirty = edited.isNotEmpty;
    return Scaffold(
      appBar: AppBar(title: const Text('Film presets'), actions: [
        TextButton(key: const Key('reset'), onPressed: reset, child: const Text('Factory reset')),
        TextButton(key: const Key('save'), onPressed: dirty && !saving && widget.link.state == LinkState.connected ? save : null, child: const Text('Save')),
      ]),
      body: Column(children: [
        // The connection may drop while editing: keep the draft, show why Save is off.
        if (widget.link.state != LinkState.connected)
          Container(
            key: const Key('offline-banner'),
            width: double.infinity,
            color: Theme.of(context).colorScheme.errorContainer,
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
            child: Text(
              widget.link.state == LinkState.connecting
                  ? 'Camera lost, reconnecting… your edits are kept.'
                  : 'Camera disconnected. Your edits are kept; connect again to save them.',
              style: const TextStyle(fontSize: 13),
            ),
          ),
        // The preview stays pinned while the controls below scroll.
        if (index >= 0)
          Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxHeight: 200),
              child: LookView(library: widget.library, sample: sample, params: widget.link.status.flat ? flatSensor : p, look: look),
            ),
          ),
        Expanded(child: ListView(children: [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
          child: Wrap(spacing: 6, runSpacing: 0, children: [
            for (final g in sampleGroups)
              for (final x in samples.where((x) => x.group == g))
                ChoiceChip(
                  key: Key('sample-${x.id}'),
                  label: Text('$g · ${x.name}', style: const TextStyle(fontSize: 11)),
                  selected: x == sample,
                  onSelected: (_) => setState(() => sample = x),
                ),
          ]),
        ),
        FilmStrip(
          library: widget.library,
          sample: sample,
          films: films,
          presets: widget.link.status.flat ? [for (final _ in draft) flatSensor] : draft,
          selectedId: selected,
          keyPrefix: 'preset-',
          looks: looks.custom,
          edited: edited,
          onTap: (id) => setState(() => selected = id),
        ),
        if (index >= 0) ...[
          ListTile(
            title: Text(factoryFilms.where((f) => f.id == selected).firstOrNull?.name ?? selected),
            subtitle: Text(factoryFilms.where((f) => f.id == selected).firstOrNull?.desc ?? ''),
            trailing: TextButton(onPressed: restoreFactory, child: const Text('Restore film')),
          ),
          const Padding(
            padding: EdgeInsets.fromLTRB(16, 8, 16, 0),
            child: Text('Camera sensor (baked into the JPEG)', style: TextStyle(fontWeight: FontWeight.bold)),
          ),
          _slider('Brightness', p.brightness, -2, 2, (v) => change((x) => x.copyWith(brightness: v))),
          _slider('Saturation', p.saturation, -2, 2, (v) => change((x) => x.copyWith(saturation: v))),
          _slider('Contrast', p.contrast, -2, 2, (v) => change((x) => x.copyWith(contrast: v))),
          _slider('Exposure (AE level)', p.ae, -2, 2, (v) => change((x) => x.copyWith(ae: v))),
          _slider('Gain ceiling', p.gain, -1, 6, (v) => change((x) => x.copyWith(gain: v)),
              valueText: p.gain < 0 ? 'default' : '${2 << p.gain}x'),
          _dropdown('Effect', p.effect, effectNames, (v) => change((x) => x.copyWith(effect: v))),
          _dropdown('White balance', p.wb, wbNames, (v) => change((x) => x.copyWith(wb: v))),
          const Padding(
            padding: EdgeInsets.fromLTRB(16, 16, 16, 0),
            child: Text('Phone develop (applied when photos are downloaded)', style: TextStyle(fontWeight: FontWeight.bold)),
          ),
          DevelopEditor(look: look, onChanged: (l) {
            looks.set(selected, l);
            setState(() {});
          }),
          if (looks.isCustom(selected))
            Align(
              alignment: Alignment.centerRight,
              child: TextButton(
                key: const Key('reset-look'),
                onPressed: () {
                  looks.reset(selected);
                  setState(() {});
                },
                child: const Text('Reset phone look'),
              ),
            ),
          const Padding(
            padding: EdgeInsets.all(16),
            child: Text(
              'The preview approximates the sensor from the driver\'s register tables; '
              'the real look can differ slightly. Gain adds noise only in the dark.',
              style: TextStyle(fontSize: 12),
            ),
          ),
        ],
      ])),
      ]),
    );
  }

  Widget _slider(String title, int value, int min, int max, void Function(int) set, {String? valueText}) => ListTile(
        dense: true,
        title: Text('$title: ${valueText ?? value}'),
        subtitle: Slider(
          min: min.toDouble(),
          max: max.toDouble(),
          divisions: max - min,
          value: value.toDouble(),
          onChanged: (v) => set(v.round()),
        ),
      );

  Widget _dropdown(String label, int value, List<String> items, void Function(int) set) => Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16),
        child: DropdownButton<int>(
          isExpanded: true,
          value: value,
          items: [for (var i = 0; i < items.length; i++) DropdownMenuItem(value: i, child: Text('$label: ${items[i]}'))],
          onChanged: (v) => set(v!),
        ),
      );
}
