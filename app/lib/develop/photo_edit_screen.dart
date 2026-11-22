import 'dart:io';
import 'dart:ui' as ui;
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import '../look/develop.dart';
import '../look/look_match.dart';
import 'export_history.dart';
import 'photo_picker.dart';
import '../look/develop_editor.dart';
import '../look/film_look.dart';
import '../look/live_render.dart';
import '../presets/preset.dart';
import '../presets/preset_detail.dart' show askName;
import '../presets/preset_store.dart';
import '../presets/thumb_cache.dart';
import '../transfer/photo_saver.dart';
import '../ui/brand.dart';

/// Pick a preset, set its intensity, fine-tune and export the developed photo
/// to the gallery. Works on any photo from the phone: no camera needed.
class PhotoEditScreen extends StatefulWidget {
  const PhotoEditScreen({
    super.key,
    required this.path,
    required this.presets,
    required this.saver,
    this.history,
    this.picker,
    this.matchRefPath,
    this.bytes,
    this.initialPresetId,
    this.initialStrength,
  });
  final String path;
  final Uint8List? bytes; // tests: skip reading the file
  final PresetStore presets;
  final PhotoSaver saver;
  final ExportHistory? history;
  final PhotoPicker? picker; // enables "match a reference photo"
  final String? matchRefPath; // start by matching this reference
  final String? initialPresetId;
  final double? initialStrength;

  @override
  State<PhotoEditScreen> createState() => _PhotoEditScreenState();
}

class _PhotoEditScreenState extends State<PhotoEditScreen> {
  static const originalId = '';
  Uint8List? _source; // original file bytes
  PreviewImage? _preview;
  ui.Image? _shown, _original;
  final _thumbs = <String, ui.Image>{};
  String presetId = originalId;
  FilmLook look = FilmLook.identity;
  double strength = 1.0;
  String? filter;
  List<String>? matchNotes; // set while the look comes from a reference photo
  bool matching = false;
  bool get hasLook => presetId.isNotEmpty || matchNotes != null;
  bool compare = false, dragging = false, exporting = false, loadFailed = false;
  late final LiveRender _live = LiveRender((img) {
    if (!mounted) {
      img.dispose();
      return;
    }
    setState(() {
      _shown?.dispose();
      _shown = img;
    });
  });

  PresetStore get store => widget.presets;
  Preset? get preset => presetId.isEmpty ? null : store.byId(presetId);

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final bytes = widget.bytes ?? await File(widget.path).readAsBytes();
      _source = bytes;
      final p = await loadPreview(bytes, maxSide: 960);
      if (p == null) throw 'Not a readable image';
      _preview = p;
      _live.setSource(p);
      _original = await imageFromRgba(p.rgba, p.width, p.height);
      if (!mounted) return;
      final first = widget.initialPresetId;
      if (first != null && store.byId(first) != null) {
        presetId = first;
        look = store.byId(first)!.look;
        strength = widget.initialStrength ?? store.strengthOf(first);
      }
      setState(() {});
      _render();
      _makeThumbs(bytes);
      final ref = widget.matchRefPath;
      if (ref != null) _matchRef(ref);
    } catch (_) {
      if (mounted) setState(() => loadFailed = true);
    }
  }

  Future<void> _makeThumbs(Uint8List bytes) async {
    final small = await loadPreview(bytes, maxSide: 130);
    if (small == null) return;
    final out = await renderThumbs(small, {for (final p in store.all) p.id: p.look});
    final imgs = <String, ui.Image>{originalId: await imageFromRgba(small.rgba, small.width, small.height)};
    for (final e in out.entries) {
      imgs[e.key] = await imageFromRgba(e.value, small.width, small.height);
    }
    if (!mounted) return;
    setState(() => _thumbs.addAll(imgs));
  }

  void _render() => _live.request(look, strength);

  Future<void> _chooseRef() async {
    final path = await widget.picker?.pick();
    if (path != null && mounted) await _matchRef(path);
  }

  Future<void> _matchRef(String refPath) async {
    final src = _preview;
    if (src == null) return;
    setState(() => matching = true);
    String? err;
    try {
      final ref = await loadPreview(await File(refPath).readAsBytes(), maxSide: 800);
      if (ref == null) throw 'Not a readable image';
      final m = await matchLookAsync(ref, src);
      if (!mounted) return;
      presetId = originalId;
      look = m.look;
      strength = 1.0;
      matchNotes = m.notes;
      _render();
    } catch (e) {
      err = 'Could not read the reference photo: $e';
    }
    if (!mounted) return;
    setState(() => matching = false);
    if (err != null) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(err)));
  }

  void _pick(String id) {
    matchNotes = null;
    presetId = id;
    final p = id.isEmpty ? null : store.byId(id);
    look = p?.look ?? FilmLook.identity;
    strength = p == null ? 1.0 : store.strengthOf(id);
    setState(() {});
    _render();
  }

  Future<void> _export() async {
    final src = _source;
    if (src == null || exporting) return;
    setState(() => exporting = true);
    String msg;
    try {
      final out = await developImage(src, look, strength: strength);
      if (out == null) throw 'Could not process the photo';
      await widget.saver.save(out, 'charm_${DateTime.now().millisecondsSinceEpoch}');
      await widget.history?.add(out, preset: _name(presetId), strength: presetId.isEmpty ? 1.0 : strength, edited: preset != null && preset!.look != look);
      if (presetId.isNotEmpty) await store.recordUse(presetId, strength: strength);
      msg = 'Saved to the gallery (album "Charm-Cam")';
    } catch (e) {
      msg = 'Export failed: $e';
    }
    if (!mounted) return;
    setState(() => exporting = false);
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg)));
  }

  Future<void> _saveAsNew() async {
    final base = preset;
    final n = await askName(context, title: 'Save as new preset', initial: base == null ? (matchNotes != null ? 'Matched look' : 'My preset') : '${base.name} (edited)');
    if (n == null || !mounted) return;
    final p = await store.create(name: n, look: look, tags: base?.tags ?? const {});
    if (!mounted) return;
    await store.setStrength(p.id, strength);
    if (!mounted) return;
    setState(() {
      presetId = p.id;
      matchNotes = null;
    });
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Saved "${p.name}" to My presets')));
  }

  @override
  void dispose() {
    _live.dispose();
    _shown?.dispose();
    _original?.dispose();
    for (final i in _thumbs.values) {
      i.dispose();
    }
    super.dispose();
  }

  String _name(String id) => id.isEmpty ? (matchNotes != null ? 'Matched look' : 'Original') : (store.byId(id)?.name ?? id);

  @override
  Widget build(BuildContext context) {
    final h = MediaQuery.sizeOf(context).height;
    final ids = [originalId, ...store.list(filter: filter).map((p) => p.id)];
    final edited = preset != null && preset!.look != look;
    return Scaffold(
      appBar: AppBar(
        title: const Text('Develop photo'),
        actions: [
          TextButton.icon(
            key: const Key('export'),
            icon: const Icon(Icons.ios_share),
            label: const Text('Export'),
            onPressed: _preview == null || exporting ? null : _export,
          ),
        ],
      ),
      body: loadFailed
          ? const Center(child: Text('This file could not be opened as a photo.'))
          : _preview == null
              ? const Center(child: ApertureLoader(label: 'Opening photo…'))
              : Stack(children: [
                  Column(children: [
                    SizedBox(
                      height: h * 0.36,
                      width: double.infinity,
                      child: GestureDetector(
                        key: const Key('pe-image'),
                        behavior: HitTestBehavior.opaque,
                        onLongPressStart: (_) => setState(() => compare = true),
                        onLongPressEnd: (_) => setState(() => compare = false),
                        onLongPressCancel: () => setState(() => compare = false),
                        onHorizontalDragStart: (_) => setState(() => dragging = true),
                        onHorizontalDragUpdate: (d) {
                          if (!hasLook) return;
                          final w = context.size?.width ?? 360;
                          strength = (strength + d.delta.dx / (w * 0.8)).clamp(0.0, 1.0);
                          setState(() {});
                          _render();
                        },
                        onHorizontalDragEnd: (_) {
                          setState(() => dragging = false);
                          if (presetId.isNotEmpty) store.setStrength(presetId, strength);
                        },
                        child: Stack(alignment: Alignment.bottomCenter, children: [
                          Positioned.fill(
                            child: ColoredBox(
                              color: Colors.black,
                              child: RawImage(image: compare ? _original : (_shown ?? _original), fit: BoxFit.contain),
                            ),
                          ),
                          Padding(
                            padding: const EdgeInsets.all(8),
                            child: DecoratedBox(
                              decoration: BoxDecoration(color: Colors.black54, borderRadius: BorderRadius.circular(12)),
                              child: Padding(
                                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 3),
                                child: Text(
                                    compare
                                        ? 'Original'
                                        : dragging || hasLook
                                            ? '${_name(presetId)}${edited ? ' (edited)' : ''} · ${(strength * 100).round()}% · drag to adjust, hold to compare'
                                            : 'Original · pick a preset below',
                                    style: const TextStyle(color: Colors.white, fontSize: 12)),
                              ),
                            ),
                          ),
                        ]),
                      ),
                    ),
                    SizedBox(
                      height: 40,
                      child: ListView(scrollDirection: Axis.horizontal, padding: const EdgeInsets.symmetric(horizontal: 8), children: [
                        for (final f in [null, ...presetFilters])
                          Padding(
                            padding: const EdgeInsets.symmetric(horizontal: 3, vertical: 4),
                            child: FilterChip(
                              key: Key('pe-filter-${f ?? 'All'}'),
                              label: Text(f ?? 'All', style: const TextStyle(fontSize: 11)),
                              visualDensity: VisualDensity.compact,
                              selected: filter == f,
                              onSelected: (_) => setState(() => filter = f),
                            ),
                          ),
                      ]),
                    ),
                    SizedBox(
                      height: 98,
                      child: ListView(
                        scrollDirection: Axis.horizontal,
                        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                        children: [
                          for (final id in ids)
                            Padding(
                              padding: const EdgeInsets.only(right: 8),
                              child: InkWell(
                                key: Key('pe-film-$id'),
                                borderRadius: BorderRadius.circular(8),
                                onTap: () => _pick(id),
                                child: Container(
                                  width: 80,
                                  decoration: BoxDecoration(
                                    borderRadius: BorderRadius.circular(8),
                                    border: Border.all(
                                        color: id == presetId ? Theme.of(context).colorScheme.primary : Colors.transparent, width: 2),
                                  ),
                                  child: Column(children: [
                                    ClipRRect(
                                      borderRadius: const BorderRadius.vertical(top: Radius.circular(6)),
                                      child: SizedBox(
                                        height: 60,
                                        width: 80,
                                        child: _thumbs[id] == null
                                            ? const ColoredBox(color: Colors.black12)
                                            : RawImage(image: _thumbs[id], fit: BoxFit.cover),
                                      ),
                                    ),
                                    const SizedBox(height: 3),
                                    Text(_name(id), maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 11)),
                                  ]),
                                ),
                              ),
                            ),
                        ],
                      ),
                    ),
                    Expanded(
                      child: ListView(children: [
                        if (widget.picker != null)
                          Padding(
                            padding: const EdgeInsets.fromLTRB(12, 8, 12, 0),
                            child: OutlinedButton.icon(
                              key: const Key('match-ref'),
                              icon: const Icon(Icons.auto_fix_high),
                              label: const Text('Match the vibe of another photo'),
                              onPressed: matching ? null : _chooseRef,
                            ),
                          ),
                        if (matchNotes != null)
                          Card(
                            key: const Key('match-notes'),
                            margin: const EdgeInsets.fromLTRB(12, 8, 12, 0),
                            child: Padding(
                              padding: const EdgeInsets.all(12),
                              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                                const Text('Suggested settings from your reference', style: TextStyle(fontWeight: FontWeight.bold)),
                                const SizedBox(height: 4),
                                if (matchNotes!.isEmpty) const Text('Your photo already has this look; nothing to change.'),
                                for (final n in matchNotes!) Text('• $n', style: const TextStyle(fontSize: 13)),
                                const SizedBox(height: 6),
                                const Text(
                                  'Fitted to the colours and tones of the reference, so a very different scene gives a rougher match. '
                                  'Fine-tune with the sliders below, then save it as a preset.',
                                  style: TextStyle(fontSize: 11),
                                ),
                              ]),
                            ),
                          ),
                        if (hasLook)
                          ListTile(
                            dense: true,
                            title: Text('Intensity ${(strength * 100).round()}%', key: const Key('pe-strength-label')),
                            subtitle: Slider(
                              key: const Key('pe-strength'),
                              value: strength,
                              divisions: 20,
                              label: '${(strength * 100).round()}%',
                              onChanged: (v) {
                                strength = v;
                                setState(() {});
                                _render();
                              },
                              onChangeEnd: (v) {
                                if (presetId.isNotEmpty) store.setStrength(presetId, v);
                              },
                            ),
                          ),
                        DevelopEditor(look: look, onChanged: (l) {
                          look = l;
                          setState(() {});
                          _render();
                        }),
                        Padding(
                          padding: const EdgeInsets.all(12),
                          child: OutlinedButton.icon(
                            key: const Key('save-new-preset'),
                            icon: const Icon(Icons.bookmark_add_outlined),
                            label: const Text('Save as new preset'),
                            onPressed: _saveAsNew,
                          ),
                        ),
                        const SizedBox(height: 24),
                      ]),
                    ),
                  ]),
                  if (matching)
                    const Positioned.fill(
                      child: ColoredBox(color: Color(0xB3000000), child: Center(child: ApertureLoader(label: 'Reading the vibe…'))),
                    ),
                  if (exporting)
                    const Positioned.fill(
                      child: ColoredBox(color: Color(0xB3000000), child: Center(child: ApertureLoader(label: 'Developing…'))),
                    ),
                ]),
    );
  }
}
