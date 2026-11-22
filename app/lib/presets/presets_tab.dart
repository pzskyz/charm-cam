import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../look/samples.dart';
import '../transfer/photo_saver.dart';
import '../develop/export_history.dart';
import '../store/catalog.dart';
import '../store/store_screen.dart';
import '../develop/export_preset.dart';
import '../develop/photo_edit_screen.dart';
import '../develop/photo_picker.dart';
import 'preset.dart';
import 'preset_detail.dart';
import 'preset_store.dart';
import 'thumb_cache.dart';

/// Browse the whole preset library: search, filter by brand / style, sort by priority.
class PresetsTab extends StatefulWidget {
  const PresetsTab({super.key, required this.presets, required this.library, required this.picker, required this.saver, this.history, this.catalog});
  final CatalogRepo? catalog;
  final ExportHistory? history;
  final PresetStore presets;
  final SampleLibrary library;
  final PhotoPicker picker;
  final PhotoSaver saver;

  @override
  State<PresetsTab> createState() => _PresetsTabState();
}

class _PresetsTabState extends State<PresetsTab> {
  late final PresetThumbCache thumbs = PresetThumbCache(widget.library);
  String? filter;
  String query = '';
  PresetSort sort = PresetSort.priority;
  Sample sample = samples.firstWhere((s) => s.group == 'Neutral');
  bool get custom => sample.path != null;

  Future<void> _pickPhoto() async {
    final path = await widget.picker.pick();
    if (path == null || !mounted) return;
    setState(() => sample = Sample.file(path));
    _ensure();
  }

  /// Pick a reference photo (the vibe), then your own photo; the editor starts with the fitted look.
  Future<void> _fromReference() async {
    final ref = await widget.picker.pick();
    if (ref == null || !mounted) return;
    final own = custom ? sample.path : await widget.picker.pick();
    if (own == null || !mounted) return;
    await Navigator.of(context).push(MaterialPageRoute<void>(
      builder: (_) => PhotoEditScreen(
          path: own, presets: widget.presets, saver: widget.saver, history: widget.history, picker: widget.picker, matchRefPath: ref),
    ));
    _ensure();
  }

  Future<void> _quickSave(Preset p) async {
    final msg = await exportWithPreset(
        path: sample.path!, preset: p, strength: widget.presets.strengthOf(p.id), store: widget.presets, saver: widget.saver, history: widget.history);
    if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg)));
  }

  @override
  void initState() {
    super.initState();
    widget.presets.addListener(_refresh);
    thumbs.addListener(_refresh);
    _ensure();
  }

  @override
  void dispose() {
    widget.presets.removeListener(_refresh);
    thumbs.removeListener(_refresh);
    thumbs.dispose();
    super.dispose();
  }

  void _refresh() {
    if (mounted) setState(() {});
  }

  List<Preset> get _shown => widget.presets.list(filter: filter, query: query, sort: sort);

  void _ensure() => thumbs.ensure(sample, widget.presets.all);

  Future<void> _import() async {
    final c = TextEditingController();
    final text = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Import preset'),
        content: TextField(
          key: const Key('import-text'),
          controller: c,
          maxLines: 6,
          decoration: const InputDecoration(hintText: 'Paste a preset or backup'),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(ctx, c.text), child: const Text('Import')),
        ],
      ),
    );
    if (text == null || text.trim().isEmpty || !mounted) return;
    try {
      final String msg;
      if (text.contains('"charmcam.presets"')) {
        msg = 'Restored ${await widget.presets.importAll(text)} presets';
      } else {
        msg = 'Imported "${(await widget.presets.importJson(text)).name}"';
      }
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg)));
      _ensure();
    } on FormatException catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(e.message)));
    }
  }

  @override
  Widget build(BuildContext context) {
    final list = _shown;
    final scheme = Theme.of(context).colorScheme;
    return Column(children: [
      Padding(
        padding: const EdgeInsets.fromLTRB(12, 8, 12, 0),
        child: Row(children: [
          Expanded(
            child: TextField(
              key: const Key('preset-search'),
              decoration: InputDecoration(
                isDense: true,
                prefixIcon: const Icon(Icons.search),
                hintText: 'Search ${widget.presets.all.length} presets',
                border: OutlineInputBorder(borderRadius: BorderRadius.circular(24)),
              ),
              onChanged: (v) => setState(() => query = v),
            ),
          ),
          PopupMenuButton<PresetSort>(
            key: const Key('preset-sort'),
            icon: const Icon(Icons.sort),
            tooltip: 'Sort',
            initialValue: sort,
            onSelected: (v) => setState(() => sort = v),
            itemBuilder: (_) => const [
              PopupMenuItem(value: PresetSort.priority, child: Text('Priority (favourites, most used)')),
              PopupMenuItem(value: PresetSort.name, child: Text('Name A–Z')),
              PopupMenuItem(value: PresetSort.newest, child: Text('Newest first')),
            ],
          ),
          if (widget.catalog != null)
            IconButton(
              key: const Key('open-store'),
              tooltip: 'Store',
              icon: const Icon(Icons.storefront_outlined),
              onPressed: () async {
                await Navigator.of(context).push(MaterialPageRoute<void>(
                    builder: (_) => StoreScreen(repo: widget.catalog!, presets: widget.presets, library: widget.library)));
                _ensure();
              },
            ),
          IconButton(key: const Key('preset-from-ref'), tooltip: 'From a reference photo', icon: const Icon(Icons.auto_fix_high), onPressed: _fromReference),
          IconButton(
            key: const Key('preset-backup'),
            tooltip: 'Back up my presets',
            icon: const Icon(Icons.upload_outlined),
            onPressed: () async {
              await Clipboard.setData(ClipboardData(text: widget.presets.exportAll()));
              if (context.mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Backup copied. Paste it into a note or message.')));
            },
          ),
          IconButton(key: const Key('preset-import'), tooltip: 'Import preset', icon: const Icon(Icons.download_outlined), onPressed: _import),
        ]),
      ),
      SizedBox(
        height: 46,
        child: ListView(scrollDirection: Axis.horizontal, padding: const EdgeInsets.symmetric(horizontal: 10), children: [
          for (final f in [null, ...presetFilters])
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 3, vertical: 6),
              child: FilterChip(
                key: Key('filter-${f ?? 'All'}'),
                label: Text(f ?? 'All', style: const TextStyle(fontSize: 12)),
                selected: filter == f,
                onSelected: (_) => setState(() => filter = f),
              ),
            ),
        ]),
      ),
      Padding(
        padding: const EdgeInsets.only(left: 12),
        child: Row(children: [
          Text('${list.length} presets · on', style: Theme.of(context).textTheme.bodySmall),
          const SizedBox(width: 8),
          Expanded(
            child: SizedBox(
              height: 40,
              child: ListView(scrollDirection: Axis.horizontal, children: [
                for (final g in sampleGroups)
                  Padding(
                    padding: const EdgeInsets.only(right: 4),
                    child: ChoiceChip(
                      key: Key('psample-$g'),
                      label: Text(g, style: const TextStyle(fontSize: 11)),
                      visualDensity: VisualDensity.compact,
                      selected: sample.group == g,
                      onSelected: (_) {
                        setState(() => sample = samples.firstWhere((s) => s.group == g));
                        _ensure();
                      },
                    ),
                  ),
                Padding(
                  padding: const EdgeInsets.only(right: 12),
                  child: ChoiceChip(
                    key: const Key('psample-photo'),
                    avatar: const Icon(Icons.add_photo_alternate_outlined, size: 16),
                    label: const Text('My photo', style: TextStyle(fontSize: 11)),
                    visualDensity: VisualDensity.compact,
                    selected: custom,
                    onSelected: (_) => _pickPhoto(),
                  ),
                ),
              ]),
            ),
          ),
        ]),
      ),
      Expanded(
        child: list.isEmpty
            ? Center(
                child: Text(
                  filter == 'Favourites'
                      ? 'No favourites yet'
                      : filter == 'Mine'
                          ? 'No presets of your own yet'
                          : 'No presets match.',
                  textAlign: TextAlign.center,
                ),
              )
            : GridView.builder(
                padding: const EdgeInsets.all(10),
                gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                    crossAxisCount: 3, crossAxisSpacing: 8, mainAxisSpacing: 8, childAspectRatio: 0.82),
                itemCount: list.length,
                itemBuilder: (_, i) {
                  final p = list[i];
                  final st = widget.presets.stat(p.id);
                  final img = thumbs.get(sample, p);
                  return InkWell(
                    key: Key('preset-tile-${p.id}'),
                    borderRadius: BorderRadius.circular(10),
                    onTap: () async {
                      await Navigator.of(context).push(MaterialPageRoute<void>(
                        builder: (_) => PresetDetailScreen(
                            presets: widget.presets, presetId: p.id, library: widget.library, picker: widget.picker, saver: widget.saver, history: widget.history, initialSample: sample),
                      ));
                      _ensure();
                    },
                    child: Container(
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(10),
                        color: scheme.surfaceContainerHighest.withValues(alpha: 0.5),
                      ),
                      child: Column(children: [
                        Expanded(
                          child: Stack(fit: StackFit.expand, children: [
                            ClipRRect(
                              borderRadius: const BorderRadius.vertical(top: Radius.circular(10)),
                              child: img == null ? const ColoredBox(color: Colors.black12) : RawImage(image: img, fit: BoxFit.cover),
                            ),
                            if (custom)
                              Positioned(
                                bottom: 2,
                                right: 2,
                                child: IconButton.filledTonal(
                                  key: Key('quick-save-${p.id}'),
                                  visualDensity: VisualDensity.compact,
                                  iconSize: 18,
                                  tooltip: 'Save',
                                  icon: const Icon(Icons.save_alt),
                                  onPressed: () => _quickSave(p),
                                ),
                              ),
                            if (st.fav) const Positioned(top: 4, right: 4, child: Icon(Icons.star, size: 18, color: Colors.amber)),
                            if (!p.builtin)
                              Positioned(
                                top: 4,
                                left: 4,
                                child: DecoratedBox(
                                  decoration: BoxDecoration(color: scheme.primary, borderRadius: BorderRadius.circular(6)),
                                  child: Padding(
                                    padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
                                    child: Text('MINE', style: TextStyle(fontSize: 9, color: scheme.onPrimary, fontWeight: FontWeight.bold)),
                                  ),
                                ),
                              ),
                          ]),
                        ),
                        Padding(
                          padding: const EdgeInsets.fromLTRB(4, 4, 4, 5),
                          child: Text(p.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600)),
                        ),
                      ]),
                    ),
                  );
                },
              ),
      ),
    ]);
  }
}
