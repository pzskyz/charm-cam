import 'dart:async';
import 'dart:io';
import 'dart:ui' as ui;
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:image/image.dart' as img show decodeJpgExif, ExifData;
import '../look/date_stamp.dart' show captureDate;
import '../look/develop.dart';
import '../look/frames.dart';
import '../look/geometry.dart';
import 'crop_screen.dart';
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
  PreviewImage? _base; // as decoded (upright, scaled down)
  PreviewImage? _preview; // _base with the rotation / crop applied
  Geometry geo = Geometry.identity;
  ui.Image? _shown, _original;
  final _thumbs = <String, ui.Image>{};
  String presetId = originalId;
  FilmLook look = FilmLook.identity;
  double strength = 1.0;
  String? filter;
  List<String>? matchNotes; // set while the look comes from a reference photo
  bool matching = false;
  bool get hasLook => presetId.isNotEmpty || matchNotes != null;
  // Zoom on the picture itself: pinch, drag to pan, double-tap to toggle.
  double zoom = 1.0;
  Offset pan = Offset.zero;
  static const _maxZoom = 8.0;
  ui.Image? _sharpImg; // a larger render shown while zoomed in
  PreviewImage? _big; // the 2400 px source for it, geometry applied
  Timer? _sharpTimer;
  int _sharpGen = 0;
  Offset _tapAt = Offset.zero;
  Size _box = const Size(360, 300);
  int _mode = 0,
      _gCount = 1; // 1 = drag changes intensity, 2 = pinch / pan the picture
  double _gZoom0 = 1, _gScale0 = 1;
  Offset _gPan0 = Offset.zero, _gFocal0 = Offset.zero;
  bool compare = false, dragging = false, exporting = false, loadFailed = false;
  // Retro border: previewed below the controls, printed into the export.
  FrameKind frameKind = FrameKind.none;
  ui.Image? _framed;
  Timer? _frameTimer;
  int _frameGen = 0, _seed = 1;
  DateTime? _shotDate;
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
      _seed = photoSeed(bytes);
      _shotDate = captureDate(img.decodeJpgExif(bytes) ?? img.ExifData());
      final p = await loadPreview(bytes, maxSide: 960);
      if (p == null) throw 'Not a readable image';
      _base = p;
      final v = geo.applyPreview(p);
      _preview = v;
      _live.setSource(v);
      _original = await imageFromRgba(v.rgba, v.width, v.height);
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
    final raw = await loadPreview(bytes, maxSide: 130);
    if (raw == null) return;
    final g = geo;
    final small = g.applyPreview(raw);
    final out = await renderThumbs(small, {
      for (final p in store.all) p.id: p.look,
    });
    final imgs = <String, ui.Image>{
      originalId: await imageFromRgba(small.rgba, small.width, small.height),
    };
    for (final e in out.entries) {
      imgs[e.key] = await imageFromRgba(e.value, small.width, small.height);
    }
    if (!mounted || g != geo) {
      for (final i in imgs.values) {
        i.dispose();
      }
      return;
    }
    setState(() {
      for (final i in _thumbs.values) {
        i.dispose();
      }
      _thumbs
        ..clear()
        ..addAll(imgs);
    });
  }

  /// Rotate / mirror / crop changed: rebuild the working picture and re-render.
  Future<void> _setGeometry(Geometry g) async {
    final base = _base;
    if (base == null || g == geo) return;
    geo = g;
    _big = null;
    zoom = 1;
    pan = Offset.zero;
    final v = g.applyPreview(base);
    _preview = v;
    _live.setSource(v);
    final o = await imageFromRgba(v.rgba, v.width, v.height);
    if (!mounted || g != geo) {
      o.dispose();
      return;
    }
    final old = _original;
    setState(() => _original = o);
    old?.dispose();
    _render();
    if (_source != null) _makeThumbs(_source!);
  }

  Future<void> _crop() async {
    final base = _base;
    if (base == null) return;
    final small = downscale(base, 520);
    // the slider speaks "as seen": mirrored photos turn the other way in their own frame
    Future<ui.Image> turned(double v) async {
      final p = geo.straightened(geo.flip ? -v : v).applyPreview(small);
      return imageFromRgba(p.rgba, p.width, p.height);
    }

    final shownAngle = geo.flip ? -geo.angle : geo.angle;
    final im = await turned(shownAngle);
    if (!mounted) {
      im.dispose();
      return;
    }
    final r = await Navigator.of(context).push<CropResult>(
      MaterialPageRoute(
        builder: (_) => CropScreen(
          image: im,
          initial: geo.cropRect,
          angle: shownAngle,
          straighten: turned,
        ),
      ),
    );
    im.dispose();
    if (r != null) {
      await _setGeometry(
        geo.straightened(geo.flip ? -r.angle : r.angle).withCrop(r.crop),
      );
    }
  }

  void _render() {
    _live.request(look, strength);
    _scheduleSharp();
    if (frameKind != FrameKind.none) _updateFrame();
  }

  FrameSpec? get _frameSpec => frameKind == FrameKind.none
      ? null
      : FrameSpec(frameKind,
          film: presetId.isEmpty ? 'Charm' : _name(presetId),
          number: frameNumberOf(widget.path.split('/').last),
          date: _shotDate,
          seed: _seed);

  void _setFrame(FrameKind k) {
    setState(() => frameKind = k);
    _updateFrame();
  }

  /// The framed preview (the 960 px render with the look), a moment after the last change.
  void _updateFrame() {
    _frameTimer?.cancel();
    final gen = ++_frameGen;
    final spec = _frameSpec;
    if (spec == null) {
      final old = _framed;
      if (old != null) {
        setState(() => _framed = null);
        WidgetsBinding.instance.addPostFrameCallback((_) => old.dispose());
      }
      return;
    }
    _frameTimer = Timer(const Duration(milliseconds: 250), () async {
      final p = _preview;
      if (p == null || !mounted) return;
      final px = hasLook ? await renderLook(p, look, strength: strength) : p.rgba;
      final f = await framePreview(PreviewImage(px, p.width, p.height), spec);
      final im = await imageFromRgba(f.rgba, f.width, f.height);
      if (!mounted || gen != _frameGen) {
        im.dispose();
        return;
      }
      final old = _framed;
      setState(() => _framed = im);
      if (old != null) WidgetsBinding.instance.addPostFrameCallback((_) => old.dispose());
    });
  }

  /// While zoomed in, a 2400 px render replaces the 960 px preview once the
  /// controls have been quiet for a moment, so details stay crisp.
  void _scheduleSharp() {
    _sharpGen++;
    _sharpTimer?.cancel();
    final stale = _sharpImg;
    if (stale != null) {
      // a look change makes it out of date; free it after the frame that stops using it
      setState(() => _sharpImg = null);
      WidgetsBinding.instance.addPostFrameCallback((_) => stale.dispose());
    }
    if (zoom > 1.05) _requestSharp();
  }

  Future<PreviewImage?> _bigFor(Uint8List src, Geometry g) async {
    final b = await loadPreview(src, maxSide: 2400);
    return b == null ? null : g.applyPreview(b);
  }

  void _gestureStart(int count, Offset focal, double scale) {
    _gCount = count;
    _gZoom0 = zoom;
    _gPan0 = pan;
    _gFocal0 = focal;
    _gScale0 = scale;
    final was = _mode;
    _mode = (count >= 2 || zoom > 1.01) ? 2 : 1;
    if (_mode == 1 && was != 1) setState(() => dragging = true);
    if (_mode == 2 && dragging) setState(() => dragging = false);
  }

  void _gestureUpdate(ScaleUpdateDetails d, Size box) {
    if (d.pointerCount != _gCount) {
      _gestureStart(d.pointerCount, d.localFocalPoint, d.scale);
    }
    if (_mode == 1) {
      if (!hasLook) return;
      strength = (strength + d.focalPointDelta.dx / (box.width * 0.8)).clamp(
        0.0,
        1.0,
      );
      setState(() {});
      _render();
      return;
    }
    // keep the point that was under the fingers at the start under them now
    final c = Offset(box.width / 2, box.height / 2);
    final z = (_gZoom0 * d.scale / _gScale0).clamp(1.0, _maxZoom);
    final u = (_gFocal0 - c - _gPan0) / _gZoom0;
    _setZoom(z, d.localFocalPoint - c - u * z, box);
  }

  /// Zoom changes keep the current sharp render (only a look change drops it).
  void _setZoom(double z, Offset p, Size box) {
    zoom = z.clamp(1.0, _maxZoom);
    final lim = Offset(box.width * (zoom - 1) / 2, box.height * (zoom - 1) / 2);
    pan = Offset(p.dx.clamp(-lim.dx, lim.dx), p.dy.clamp(-lim.dy, lim.dy));
    if (zoom <= 1.0) pan = Offset.zero;
    setState(() {});
    if (zoom > 1.05 && _sharpImg == null && _sharpTimer?.isActive != true) {
      _requestSharp();
    }
  }

  void _requestSharp() {
    final gen = ++_sharpGen;
    _sharpTimer?.cancel();
    _sharpTimer = Timer(const Duration(milliseconds: 350), () async {
      final src = _source;
      if (src == null || !mounted) return;
      _big ??= await _bigFor(src, geo);
      final big = _big;
      if (big == null || !mounted || gen != _sharpGen) return;
      final px = hasLook
          ? await renderLook(big, look, strength: strength)
          : big.rgba;
      final im = await imageFromRgba(px, big.width, big.height);
      if (!mounted || gen != _sharpGen) {
        im.dispose();
        return;
      }
      setState(() => _sharpImg = im);
    });
  }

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
      final ref = await loadPreview(
        await File(refPath).readAsBytes(),
        maxSide: 800,
      );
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
    if (err != null) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(err)));
    }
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
      final out = await developImage(
        src,
        look,
        strength: strength,
        geometry: geo,
        frame: _frameSpec,
      );
      if (out == null) throw 'Could not process the photo';
      await widget.saver.save(
        out,
        'charm_${DateTime.now().millisecondsSinceEpoch}',
      );
      await widget.history?.add(
        out,
        preset: _name(presetId),
        strength: presetId.isEmpty ? 1.0 : strength,
        edited: preset != null && preset!.look != look,
      );
      if (presetId.isNotEmpty) {
        await store.recordUse(presetId, strength: strength);
      }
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
    final n = await askName(
      context,
      title: 'Save as new preset',
      initial: base == null
          ? (matchNotes != null ? 'Matched look' : 'My preset')
          : '${base.name} (edited)',
    );
    if (n == null || !mounted) return;
    final p = await store.create(
      name: n,
      look: look,
      tags: base?.tags ?? const {},
    );
    if (!mounted) return;
    await store.setStrength(p.id, strength);
    if (!mounted) return;
    setState(() {
      presetId = p.id;
      matchNotes = null;
    });
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(SnackBar(content: Text('Saved "${p.name}" to My presets')));
  }

  @override
  void dispose() {
    _frameTimer?.cancel();
    _framed?.dispose();
    _sharpTimer?.cancel();
    _sharpImg?.dispose();
    _live.dispose();
    _shown?.dispose();
    _original?.dispose();
    for (final i in _thumbs.values) {
      i.dispose();
    }
    super.dispose();
  }

  String _name(String id) => id.isEmpty
      ? (matchNotes != null ? 'Matched look' : 'Original')
      : (store.byId(id)?.name ?? id);

  Widget _tool(
    String key,
    IconData icon,
    String tip,
    VoidCallback onTap, {
    bool on = false,
  }) => IconButton(
    key: Key(key),
    tooltip: tip,
    icon: Icon(icon, size: 20),
    color: on ? Theme.of(context).colorScheme.inversePrimary : Colors.white,
    visualDensity: VisualDensity.compact,
    onPressed: onTap,
  );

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
          ? const Center(
              child: Text('This file could not be opened as a photo.'),
            )
          : _preview == null
          ? const Center(child: ApertureLoader(label: 'Opening photo…'))
          : Stack(
              children: [
                Column(
                  children: [
                    SizedBox(
                      height: h * 0.36,
                      width: double.infinity,
                      child: LayoutBuilder(
                        builder: (context, box) {
                          _box = box.biggest;
                          return Stack(
                            children: [
                              Positioned.fill(
                                child: GestureDetector(
                                  key: const Key('pe-image'),
                                  behavior: HitTestBehavior.opaque,
                                  onLongPressStart: (_) =>
                                      setState(() => compare = true),
                                  onLongPressEnd: (_) =>
                                      setState(() => compare = false),
                                  onLongPressCancel: () =>
                                      setState(() => compare = false),
                                  onDoubleTapDown: (d) =>
                                      _tapAt = d.localPosition,
                                  onDoubleTap: () {
                                    final size = box.biggest;
                                    if (zoom > 1.05) {
                                      _setZoom(1, Offset.zero, size);
                                    } else {
                                      // zoom in 3x around the tapped point
                                      final c = Offset(
                                        size.width / 2,
                                        size.height / 2,
                                      );
                                      _setZoom(3, (c - _tapAt) * 2, size);
                                    }
                                  },
                                  onScaleStart: (d) => _gestureStart(
                                    d.pointerCount,
                                    d.localFocalPoint,
                                    1.0,
                                  ),
                                  onScaleUpdate: (d) =>
                                      _gestureUpdate(d, box.biggest),
                                  onScaleEnd: (_) {
                                    if (_mode == 1) {
                                      setState(() => dragging = false);
                                      if (presetId.isNotEmpty) {
                                        store.setStrength(presetId, strength);
                                      }
                                    }
                                    _mode = 0;
                                  },
                                  child: Stack(
                                    alignment: Alignment.bottomCenter,
                                    children: [
                                      Positioned.fill(
                                        child: ColoredBox(
                                          color: Colors.black,
                                          child: ClipRect(
                                            child: Transform(
                                              alignment: Alignment.center,
                                              transform: Matrix4.identity()
                                                ..translateByDouble(
                                                  pan.dx,
                                                  pan.dy,
                                                  0,
                                                  1,
                                                )
                                                ..scaleByDouble(
                                                  zoom,
                                                  zoom,
                                                  1,
                                                  1,
                                                ),
                                              child: RawImage(
                                                key: const Key('pe-picture'),
                                                image: compare
                                                    ? _original
                                                    : (zoom > 1.05 &&
                                                              _sharpImg != null
                                                          ? _sharpImg
                                                          : (_shown ??
                                                                _original)),
                                                fit: BoxFit.contain,
                                                filterQuality:
                                                    FilterQuality.medium,
                                              ),
                                            ),
                                          ),
                                        ),
                                      ),
                                      Padding(
                                        padding: const EdgeInsets.all(8),
                                        child: DecoratedBox(
                                          decoration: BoxDecoration(
                                            color: Colors.black54,
                                            borderRadius: BorderRadius.circular(
                                              12,
                                            ),
                                          ),
                                          child: Padding(
                                            padding: const EdgeInsets.symmetric(
                                              horizontal: 10,
                                              vertical: 3,
                                            ),
                                            child: Text(
                                              compare
                                                  ? 'Original'
                                                  : dragging || hasLook
                                                  ? '${_name(presetId)}${edited ? ' (edited)' : ''} · ${(strength * 100).round()}%'
                                                  : 'Original · pick a preset below',
                                              style: const TextStyle(
                                                color: Colors.white,
                                                fontSize: 12,
                                              ),
                                            ),
                                          ),
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                              Positioned(
                                top: 4,
                                right: 4,
                                child: DecoratedBox(
                                  decoration: BoxDecoration(
                                    color: Colors.black54,
                                    borderRadius: BorderRadius.circular(20),
                                  ),
                                  child: Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      _tool(
                                        'pe-rot-l',
                                        Icons.rotate_left,
                                        'Rotate left',
                                        () => _setGeometry(geo.rotateCcw()),
                                      ),
                                      _tool(
                                        'pe-rot-r',
                                        Icons.rotate_right,
                                        'Rotate right',
                                        () => _setGeometry(geo.rotateCw()),
                                      ),
                                      _tool(
                                        'pe-flip',
                                        Icons.flip,
                                        'Mirror',
                                        () => _setGeometry(geo.mirrored()),
                                      ),
                                      _tool(
                                        'pe-flip-v',
                                        Icons.swap_vert,
                                        'Flip upside down',
                                        () => _setGeometry(geo.mirroredV()),
                                      ),
                                      _tool(
                                        'pe-crop',
                                        Icons.crop,
                                        'Crop',
                                        _crop,
                                        on: geo.cropped || geo.angle != 0,
                                      ),
                                      if (zoom > 1.01)
                                        _tool(
                                          'pe-zoom-reset',
                                          Icons.zoom_out_map,
                                          'Fit to screen',
                                          () => _setZoom(1, Offset.zero, _box),
                                        ),
                                      if (!geo.isIdentity)
                                        _tool(
                                          'pe-geo-reset',
                                          Icons.restart_alt,
                                          'Undo rotate / crop',
                                          () => _setGeometry(Geometry.identity),
                                        ),
                                    ],
                                  ),
                                ),
                              ),
                            ],
                          );
                        },
                      ),
                    ),
                    SizedBox(
                      height: 40,
                      child: ListView(
                        scrollDirection: Axis.horizontal,
                        padding: const EdgeInsets.symmetric(horizontal: 8),
                        children: [
                          for (final f in [null, ...presetFilters])
                            Padding(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 3,
                                vertical: 4,
                              ),
                              child: FilterChip(
                                key: Key('pe-filter-${f ?? 'All'}'),
                                label: Text(
                                  f ?? 'All',
                                  style: const TextStyle(fontSize: 11),
                                ),
                                visualDensity: VisualDensity.compact,
                                selected: filter == f,
                                onSelected: (_) => setState(() => filter = f),
                              ),
                            ),
                        ],
                      ),
                    ),
                    SizedBox(
                      height: 98,
                      child: ListView(
                        scrollDirection: Axis.horizontal,
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 4,
                        ),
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
                                      color: id == presetId
                                          ? Theme.of(
                                              context,
                                            ).colorScheme.primary
                                          : Colors.transparent,
                                      width: 2,
                                    ),
                                  ),
                                  child: Column(
                                    children: [
                                      ClipRRect(
                                        borderRadius:
                                            const BorderRadius.vertical(
                                              top: Radius.circular(6),
                                            ),
                                        child: SizedBox(
                                          height: 60,
                                          width: 80,
                                          child: _thumbs[id] == null
                                              ? const ColoredBox(
                                                  color: Colors.black12,
                                                )
                                              : RawImage(
                                                  image: _thumbs[id],
                                                  fit: BoxFit.cover,
                                                ),
                                        ),
                                      ),
                                      const SizedBox(height: 3),
                                      Text(
                                        _name(id),
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: const TextStyle(fontSize: 11),
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                            ),
                        ],
                      ),
                    ),
                    Expanded(
                      child: ListView(
                        children: [
                          if (widget.picker != null)
                            Padding(
                              padding: const EdgeInsets.fromLTRB(12, 8, 12, 0),
                              child: OutlinedButton.icon(
                                key: const Key('match-ref'),
                                icon: const Icon(Icons.auto_fix_high),
                                label: const Text('Match another photo'),
                                onPressed: matching ? null : _chooseRef,
                              ),
                            ),
                          if (matchNotes != null)
                            Card(
                              key: const Key('match-notes'),
                              margin: const EdgeInsets.fromLTRB(12, 8, 12, 0),
                              child: Padding(
                                padding: const EdgeInsets.all(12),
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    const Text(
                                      'Suggested settings',
                                      style: TextStyle(
                                        fontWeight: FontWeight.bold,
                                      ),
                                    ),
                                    const SizedBox(height: 4),
                                    if (matchNotes!.isEmpty)
                                      const Text('Nothing to change.'),
                                    for (final n in matchNotes!)
                                      Text(
                                        '• $n',
                                        style: const TextStyle(fontSize: 13),
                                      ),
                                    const SizedBox(height: 6),
                                    const Text(
                                      'Fine-tune below, then save as a preset.',
                                      style: TextStyle(fontSize: 11),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          if (hasLook)
                            ListTile(
                              dense: true,
                              title: Text(
                                'Intensity ${(strength * 100).round()}%',
                                key: const Key('pe-strength-label'),
                              ),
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
                                  if (presetId.isNotEmpty) {
                                    store.setStrength(presetId, v);
                                  }
                                },
                              ),
                            ),
                          Padding(
                            padding: const EdgeInsets.fromLTRB(16, 10, 16, 2),
                            child: Text('Frame', style: Theme.of(context).textTheme.titleSmall),
                          ),
                          SizedBox(
                            height: 44,
                            child: ListView(
                              scrollDirection: Axis.horizontal,
                              padding: const EdgeInsets.symmetric(horizontal: 10),
                              children: [
                                for (final k in FrameKind.values)
                                  Padding(
                                    padding: const EdgeInsets.symmetric(horizontal: 3, vertical: 4),
                                    child: ChoiceChip(
                                      key: Key('pe-frame-${k.name}'),
                                      label: Text(frameNames[k]!, style: const TextStyle(fontSize: 12)),
                                      visualDensity: VisualDensity.compact,
                                      selected: frameKind == k,
                                      onSelected: (_) => _setFrame(k),
                                    ),
                                  ),
                              ],
                            ),
                          ),
                          if (frameKind != FrameKind.none)
                            Padding(
                              padding: const EdgeInsets.fromLTRB(12, 6, 12, 4),
                              child: SizedBox(
                                height: 280,
                                child: _framed == null
                                    ? const Center(child: CircularProgressIndicator())
                                    : RawImage(key: const Key('pe-frame-preview'), image: _framed, fit: BoxFit.contain),
                              ),
                            ),
                          DevelopEditor(
                            look: look,
                            onChanged: (l) {
                              look = l;
                              setState(() {});
                              _render();
                            },
                          ),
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
                        ],
                      ),
                    ),
                  ],
                ),
                if (matching)
                  const Positioned.fill(
                    child: ColoredBox(
                      color: Color(0xB3000000),
                      child: Center(
                        child: ApertureLoader(label: 'Reading the vibe…'),
                      ),
                    ),
                  ),
                if (exporting)
                  const Positioned.fill(
                    child: ColoredBox(
                      color: Color(0xB3000000),
                      child: Center(
                        child: ApertureLoader(label: 'Developing…'),
                      ),
                    ),
                  ),
              ],
            ),
    );
  }
}
