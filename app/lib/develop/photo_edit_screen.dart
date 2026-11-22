import 'dart:io';
import 'dart:ui' as ui;
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import '../films_data.dart';
import '../look/develop.dart';
import '../look/develop_editor.dart';
import '../look/film_look.dart';
import '../look/look_store.dart';
import '../transfer/photo_saver.dart';
import '../ui/brand.dart';

/// Pick a film, fine-tune it and export the developed photo to the gallery.
/// Works on any photo from the phone: no camera needed.
class PhotoEditScreen extends StatefulWidget {
  const PhotoEditScreen({super.key, required this.path, required this.looks, required this.saver, this.bytes});
  final String path;
  final Uint8List? bytes; // tests: skip reading the file
  final LookStore looks;
  final PhotoSaver saver;

  @override
  State<PhotoEditScreen> createState() => _PhotoEditScreenState();
}

class _PhotoEditScreenState extends State<PhotoEditScreen> {
  static const originalId = '';
  Uint8List? _source; // original file bytes
  PreviewImage? _preview;
  ui.Image? _shown, _original;
  final _thumbs = <String, ui.Image>{};
  String film = originalId;
  FilmLook look = FilmLook.identity;
  bool compare = false, exporting = false, loadFailed = false;
  int _token = 0;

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
      _original = await _toImage(p.rgba, p.width, p.height);
      if (!mounted) return;
      setState(() {});
      _render();
      _makeThumbs(bytes);
    } catch (_) {
      if (mounted) setState(() => loadFailed = true);
    }
  }

  Future<ui.Image> _toImage(Uint8List rgba, int w, int h) async {
    final buf = await ui.ImmutableBuffer.fromUint8List(rgba);
    final desc = ui.ImageDescriptor.raw(buf, width: w, height: h, pixelFormat: ui.PixelFormat.rgba8888);
    return (await (await desc.instantiateCodec()).getNextFrame()).image;
  }

  Future<void> _makeThumbs(Uint8List bytes) async {
    final small = await loadPreview(bytes, maxSide: 150);
    if (small == null) return;
    final looks = {
      for (final f in factoryFilms) f.id: widget.looks.lookOf(f.id),
    };
    final out = await renderThumbs(small, looks);
    final imgs = <String, ui.Image>{originalId: await _toImage(small.rgba, small.width, small.height)};
    for (final e in out.entries) {
      imgs[e.key] = await _toImage(e.value, small.width, small.height);
    }
    if (!mounted) return;
    setState(() => _thumbs.addAll(imgs));
  }

  Future<void> _render() async {
    final p = _preview;
    if (p == null) return;
    final t = ++_token;
    final px = await renderLook(p, look);
    final img = await _toImage(px, p.width, p.height);
    if (!mounted || t != _token) {
      img.dispose();
      return;
    }
    setState(() {
      _shown?.dispose();
      _shown = img;
    });
  }

  void _pick(String id) {
    film = id;
    look = id.isEmpty ? FilmLook.identity : widget.looks.lookOf(id);
    setState(() {});
    _render();
  }

  Future<void> _export() async {
    final src = _source;
    if (src == null || exporting) return;
    setState(() => exporting = true);
    String msg;
    try {
      final out = await developImage(src, look);
      if (out == null) throw 'Could not process the photo';
      await widget.saver.save(out, 'charm_${DateTime.now().millisecondsSinceEpoch}');
      msg = 'Saved to the gallery (album "Charm-Cam")';
    } catch (e) {
      msg = 'Export failed: $e';
    }
    if (!mounted) return;
    setState(() => exporting = false);
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg)));
  }

  @override
  void dispose() {
    _shown?.dispose();
    _original?.dispose();
    for (final i in _thumbs.values) {
      i.dispose();
    }
    super.dispose();
  }

  String _name(String id) =>
      id.isEmpty ? 'Original' : (factoryFilms.where((f) => f.id == id).firstOrNull?.name ?? id);

  @override
  Widget build(BuildContext context) {
    final h = MediaQuery.sizeOf(context).height;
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
                      height: h * 0.40,
                      width: double.infinity,
                      child: Listener(
                        onPointerDown: (_) => setState(() => compare = true),
                        onPointerUp: (_) => setState(() => compare = false),
                        onPointerCancel: (_) => setState(() => compare = false),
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
                                child: Text(compare ? 'Original' : '${_name(film)} · hold to compare',
                                    style: const TextStyle(color: Colors.white, fontSize: 12)),
                              ),
                            ),
                          ),
                        ]),
                      ),
                    ),
                    SizedBox(
                      height: 104,
                      child: ListView(
                        scrollDirection: Axis.horizontal,
                        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                        children: [
                          for (final id in [originalId, ...factoryFilms.map((f) => f.id)])
                            Padding(
                              padding: const EdgeInsets.only(right: 8),
                              child: InkWell(
                                key: Key('pe-film-$id'),
                                borderRadius: BorderRadius.circular(8),
                                onTap: () => _pick(id),
                                child: Container(
                                  width: 84,
                                  decoration: BoxDecoration(
                                    borderRadius: BorderRadius.circular(8),
                                    border: Border.all(
                                        color: id == film ? Theme.of(context).colorScheme.primary : Colors.transparent, width: 2),
                                  ),
                                  child: Column(children: [
                                    ClipRRect(
                                      borderRadius: const BorderRadius.vertical(top: Radius.circular(6)),
                                      child: SizedBox(
                                        height: 64,
                                        width: 84,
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
                        DevelopEditor(look: look, onChanged: (l) {
                          look = l;
                          setState(() {});
                          _render();
                        }),
                        if (film.isNotEmpty)
                          Padding(
                            padding: const EdgeInsets.all(12),
                            child: OutlinedButton.icon(
                              key: const Key('save-look'),
                              icon: const Icon(Icons.bookmark_add_outlined),
                              label: Text('Save as the ${_name(film)} look'),
                              onPressed: () async {
                                await widget.looks.set(film, look);
                                if (!context.mounted) return;
                                ScaffoldMessenger.of(context)
                                    .showSnackBar(const SnackBar(content: Text('Look saved for this film')));
                              },
                            ),
                          ),
                        const SizedBox(height: 24),
                      ]),
                    ),
                  ]),
                  if (exporting)
                    const Positioned.fill(
                      child: ColoredBox(color: Color(0xB3000000), child: Center(child: ApertureLoader(label: 'Developing…'))),
                    ),
                ]),
    );
  }
}
