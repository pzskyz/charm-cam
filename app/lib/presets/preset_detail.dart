import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../develop/export_history.dart';
import '../develop/export_preset.dart';
import '../develop/photo_edit_screen.dart';
import '../develop/photo_picker.dart';
import '../look/develop_editor.dart';
import '../look/film_look.dart';
import '../look/live_render.dart';
import '../look/samples.dart';
import '../transfer/photo_saver.dart';
import 'preset.dart';
import 'preset_mix.dart';
import 'preset_store.dart';

/// A big preview of [look] on a sample photo. Re-renders off the UI thread and
/// keeps the previous picture on screen meanwhile.
class SamplePreview extends StatefulWidget {
  const SamplePreview({super.key, required this.library, required this.sample, required this.look, this.strength = 1.0, this.height = 280, this.onStrength, this.onStrengthEnd});
  final SampleLibrary library;
  final Sample sample;
  final FilmLook look;
  final double strength, height;
  final ValueChanged<double>? onStrength; // horizontal drag on the picture
  final ValueChanged<double>? onStrengthEnd;

  @override
  State<SamplePreview> createState() => _SamplePreviewState();
}

class _SamplePreviewState extends State<SamplePreview> {
  ui.Image? _img;
  late final LiveRender _live = LiveRender((img) {
    if (!mounted) {
      img.dispose();
      return;
    }
    setState(() {
      _img?.dispose();
      _img = img;
    });
  });
  int _srcToken = 0;

  @override
  void initState() {
    super.initState();
    _loadSource();
  }

  Future<void> _loadSource() async {
    final t = ++_srcToken;
    final src = await widget.library.pixels(widget.sample, 720);
    if (!mounted || t != _srcToken) return;
    _live.setSource(src);
    _live.request(widget.look, widget.strength);
  }

  @override
  void didUpdateWidget(SamplePreview old) {
    super.didUpdateWidget(old);
    if (old.sample != widget.sample) {
      _loadSource();
    } else if (old.look != widget.look || old.strength != widget.strength) {
      _live.request(widget.look, widget.strength);
    }
  }

  @override
  void dispose() {
    _live.dispose();
    _img?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final pic = SizedBox(
      height: widget.height,
      width: double.infinity,
      child: Stack(alignment: Alignment.bottomCenter, children: [
        Positioned.fill(
          child: ColoredBox(
            color: Colors.black,
            child: _img == null ? const SizedBox() : RawImage(image: _img, fit: BoxFit.contain),
          ),
        ),
        if (widget.onStrength != null)
          Padding(
            padding: const EdgeInsets.all(8),
            child: DecoratedBox(
              decoration: BoxDecoration(color: Colors.black54, borderRadius: BorderRadius.circular(12)),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 3),
                child: Text('${(widget.strength * 100).round()}%',
                    style: const TextStyle(color: Colors.white, fontSize: 12)),
              ),
            ),
          ),
      ]),
    );
    if (widget.onStrength == null) return pic;
    return GestureDetector(
      key: const Key('preview-drag'),
      behavior: HitTestBehavior.opaque,
      onHorizontalDragUpdate: (d) {
        final w = context.size?.width ?? 360;
        widget.onStrength!((widget.strength + d.delta.dx / (w * 0.8)).clamp(0.0, 1.0));
      },
      onHorizontalDragEnd: (_) => widget.onStrengthEnd?.call(widget.strength),
      child: pic,
    );
  }
}

class SampleChips extends StatelessWidget {
  const SampleChips({super.key, required this.sample, required this.onChanged});
  final Sample sample;
  final ValueChanged<Sample> onChanged;

  @override
  Widget build(BuildContext context) => SizedBox(
        height: 44,
        child: ListView(scrollDirection: Axis.horizontal, padding: const EdgeInsets.symmetric(horizontal: 10), children: [
          for (final s in [if (sample.path != null) sample, ...samples])
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 3, vertical: 5),
              child: ChoiceChip(
                key: Key('dsample-${s.id}'),
                label: Text('${s.group} · ${s.name}', style: const TextStyle(fontSize: 11)),
                selected: s == sample,
                onSelected: (_) => onChanged(s),
              ),
            ),
        ]),
      );
}

Future<String?> askName(BuildContext context, {required String title, String initial = ''}) {
  final c = TextEditingController(text: initial);
  return showDialog<String>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: Text(title),
      content: TextField(
        key: const Key('name-field'),
        controller: c,
        autofocus: true,
        maxLength: 60,
        decoration: const InputDecoration(hintText: 'Preset name'),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
        FilledButton(key: const Key('name-ok'), onPressed: () => Navigator.pop(ctx, c.text.trim()), child: const Text('Save')),
      ],
    ),
  );
}

class PresetDetailScreen extends StatefulWidget {
  const PresetDetailScreen({
    super.key,
    required this.presets,
    required this.presetId,
    required this.library,
    required this.picker,
    required this.saver,
    this.history,
    this.initialSample,
  });
  final Sample? initialSample;
  final ExportHistory? history;
  final PresetStore presets;
  final String presetId;
  final SampleLibrary library;
  final PhotoPicker picker;
  final PhotoSaver saver;

  @override
  State<PresetDetailScreen> createState() => _PresetDetailScreenState();
}

class _PresetDetailScreenState extends State<PresetDetailScreen> {
  late Sample sample = widget.initialSample ?? samples.firstWhere((s) => s.group == 'Neutral');
  late double strength = widget.presets.strengthOf(widget.presetId);

  PresetStore get store => widget.presets;

  @override
  void initState() {
    super.initState();
    store.addListener(_refresh);
  }

  @override
  void dispose() {
    store.removeListener(_refresh);
    super.dispose();
  }

  void _refresh() {
    if (mounted) setState(() {});
  }

  void _toast(String m) => ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(m)));

  Future<void> _usePhoto(Preset p) async {
    final path = await widget.picker.pick();
    if (path == null || !mounted) return;
    await Navigator.of(context).push(MaterialPageRoute<void>(
      builder: (_) => PhotoEditScreen(
        path: path,
        presets: store,
        saver: widget.saver,
        history: widget.history,
        picker: widget.picker,
        initialPresetId: p.id,
        initialStrength: strength,
      ),
    ));
  }

  Future<void> _applySave(Preset p) async {
    final msg = await exportWithPreset(
        path: sample.path!, preset: p, strength: strength, store: store, saver: widget.saver, history: widget.history);
    if (mounted) _toast(msg);
  }

  Future<void> _customize(Preset p) async {
    await Navigator.of(context).push(MaterialPageRoute<void>(
      builder: (_) => PresetEditScreen(presets: store, preset: p, library: widget.library),
    ));
  }

  @override
  Widget build(BuildContext context) {
    final p = store.byId(widget.presetId);
    if (p == null) return Scaffold(appBar: AppBar(), body: const Center(child: Text('This preset was deleted.')));
    final st = store.stat(p.id);
    return Scaffold(
      appBar: AppBar(
        title: Text(p.name),
        actions: [
          IconButton(
            key: const Key('fav'),
            tooltip: st.fav ? 'Remove from favourites' : 'Add to favourites',
            icon: Icon(st.fav ? Icons.star : Icons.star_border, color: st.fav ? Colors.amber : null),
            onPressed: () => store.toggleFav(p.id),
          ),
          PopupMenuButton<String>(
            key: const Key('preset-menu'),
            onSelected: (v) async {
              switch (v) {
                case 'copy':
                  await Clipboard.setData(ClipboardData(text: p.toJson()));
                  _toast('Preset copied as JSON');
                case 'dup':
                  final n = await askName(context, title: 'Duplicate as', initial: '${p.name} copy');
                  if (n == null || !mounted) return;
                  final c = await store.create(name: n, look: p.look, tags: p.tags, desc: p.desc);
                  _toast('Created "${c.name}"');
                case 'rename':
                  final n = await askName(context, title: 'Rename preset', initial: p.name);
                  if (n != null && n.isNotEmpty) await store.update(p.id, name: n);
                case 'delete':
                  final ok = await showDialog<bool>(
                    context: context,
                    builder: (ctx) => AlertDialog(
                      title: Text('Delete "${p.name}"?'),
                      actions: [
                        TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
                        FilledButton(key: const Key('confirm-delete'), onPressed: () => Navigator.pop(ctx, true), child: const Text('Delete')),
                      ],
                    ),
                  );
                  if (ok == true) {
                    await store.delete(p.id);
                    if (context.mounted) Navigator.of(context).pop();
                  }
              }
            },
            itemBuilder: (_) => [
              const PopupMenuItem(value: 'dup', child: Text('Duplicate')),
              const PopupMenuItem(value: 'copy', child: Text('Copy as JSON (share)')),
              if (!p.builtin) const PopupMenuItem(value: 'rename', child: Text('Rename')),
              if (!p.builtin) const PopupMenuItem(key: Key('menu-delete'), value: 'delete', child: Text('Delete')),
            ],
          ),
        ],
      ),
      body: ListView(children: [
        SamplePreview(
          library: widget.library,
          sample: sample,
          look: p.look,
          strength: strength,
          onStrength: (v) => setState(() => strength = v),
          onStrengthEnd: (v) => store.setStrength(p.id, v),
        ),
        SampleChips(sample: sample, onChanged: (s) => setState(() => sample = s)),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 0),
          child: Text('Intensity ${(strength * 100).round()}%', key: const Key('strength-label'), style: Theme.of(context).textTheme.titleSmall),
        ),
        Slider(
          key: const Key('strength'),
          value: strength,
          divisions: 20,
          label: '${(strength * 100).round()}%',
          onChanged: (v) => setState(() => strength = v),
          onChangeEnd: (v) => store.setStrength(p.id, v),
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: Wrap(spacing: 6, children: [
            for (final t in [...p.tags, if (!p.builtin) 'Mine']) Chip(label: Text(t, style: const TextStyle(fontSize: 11)), visualDensity: VisualDensity.compact),
          ]),
        ),
        if (p.desc.isNotEmpty) Padding(padding: const EdgeInsets.fromLTRB(16, 8, 16, 0), child: Text(p.desc)),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 0),
          child: Text(
            st.uses == 0 ? 'Not used yet' : 'Used ${st.uses} time${st.uses == 1 ? '' : 's'}',
            style: Theme.of(context).textTheme.bodySmall,
          ),
        ),
        if (p.cameraFilm != null)
          const Padding(
            padding: EdgeInsets.fromLTRB(16, 4, 16, 0),
            child: Text('Camera film slot',
                style: TextStyle(fontSize: 12)),
          ),
        if (sample.path != null)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
            child: FilledButton.icon(
              key: const Key('apply-save'),
              icon: const Icon(Icons.save_alt),
              label: Text('Save ${(strength * 100).round()}%'),
              onPressed: () => _applySave(p),
            ),
          ),
        Padding(
          padding: const EdgeInsets.all(16),
          child: Row(children: [
            Expanded(
              child: FilledButton.icon(
                key: const Key('use-on-photo'),
                icon: const Icon(Icons.photo_library_outlined),
                label: const Text('Apply'),
                onPressed: () => _usePhoto(p),
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: OutlinedButton.icon(
                key: const Key('customize'),
                icon: const Icon(Icons.tune),
                label: const Text('Edit'),
                onPressed: () => _customize(p),
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: OutlinedButton.icon(
                key: const Key('mix'),
                icon: const Icon(Icons.blender_outlined),
                label: const Text('Mix'),
                onPressed: () => Navigator.of(context).push(MaterialPageRoute<void>(
                    builder: (_) => PresetMixScreen(presets: store, a: p, library: widget.library, sample: sample.path == null ? sample : null))),
              ),
            ),
          ]),
        ),
      ]),
    );
  }
}

/// Edit a copy of a preset's look. Built-in presets are never changed: the
/// result is saved as a new preset (or as changes to one of the user's own).
class PresetEditScreen extends StatefulWidget {
  const PresetEditScreen({super.key, required this.presets, required this.preset, required this.library});
  final PresetStore presets;
  final Preset preset;
  final SampleLibrary library;

  @override
  State<PresetEditScreen> createState() => _PresetEditScreenState();
}

class _PresetEditScreenState extends State<PresetEditScreen> {
  late FilmLook look = widget.preset.look;
  Sample sample = samples.firstWhere((s) => s.group == 'Neutral');

  bool get changed => look != widget.preset.look;

  Future<void> _saveNew() async {
    final n = await askName(context, title: 'Save as new preset', initial: '${widget.preset.name} (edited)');
    if (n == null || !mounted) return;
    final p = await widget.presets.create(name: n, look: look, tags: widget.preset.tags, desc: widget.preset.desc);
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Saved "${p.name}" to My presets')));
    Navigator.of(context).pop();
  }

  Future<void> _saveChanges() async {
    await widget.presets.update(widget.preset.id, look: look);
    if (mounted) Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: Text('Customize ${widget.preset.name}')),
        body: Column(children: [
          SamplePreview(library: widget.library, sample: sample, look: look, height: 230),
          SampleChips(sample: sample, onChanged: (s) => setState(() => sample = s)),
          Expanded(child: ListView(children: [DevelopEditor(look: look, onChanged: (l) => setState(() => look = l))])),
          SafeArea(
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: Row(children: [
                if (!widget.preset.builtin)
                  Expanded(
                    child: OutlinedButton(
                      key: const Key('save-changes'),
                      onPressed: changed ? _saveChanges : null,
                      child: const Text('Save changes'),
                    ),
                  ),
                if (!widget.preset.builtin) const SizedBox(width: 12),
                Expanded(
                  child: FilledButton(
                    key: const Key('save-new'),
                    onPressed: changed ? _saveNew : null,
                    child: const Text('Save as new preset'),
                  ),
                ),
              ]),
            ),
          ),
        ]),
      );
}
