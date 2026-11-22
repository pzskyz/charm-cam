import 'package:flutter/material.dart';
import '../look/samples.dart';
import '../presets/preset_store.dart';
import '../presets/thumb_cache.dart';
import '../ui/brand.dart';
import 'catalog.dart';

/// Browse the public catalog and add presets to your own.
class StoreScreen extends StatefulWidget {
  const StoreScreen({super.key, required this.repo, required this.presets, required this.library});
  final CatalogRepo repo;
  final PresetStore presets;
  final SampleLibrary library;

  @override
  State<StoreScreen> createState() => _StoreScreenState();
}

class _StoreScreenState extends State<StoreScreen> {
  late final PresetThumbCache thumbs = PresetThumbCache(widget.library);
  final sample = samples.firstWhere((s) => s.group == 'Neutral');
  Catalog? catalog;
  String? error;
  bool loading = true;
  String? pack;
  String query = '';

  @override
  void initState() {
    super.initState();
    widget.presets.addListener(_r);
    thumbs.addListener(_r);
    _load();
  }

  @override
  void dispose() {
    widget.presets.removeListener(_r);
    thumbs.removeListener(_r);
    thumbs.dispose();
    super.dispose();
  }

  void _r() {
    if (mounted) setState(() {});
  }

  Future<void> _load() async {
    setState(() {
      loading = true;
      error = null;
    });
    try {
      final c = await widget.repo.load();
      if (!mounted) return;
      setState(() => catalog = c);
      thumbs.ensure(sample, [for (final e in c.entries) e.preset]);
    } catch (e) {
      if (mounted) setState(() => error = '$e');
    }
    if (mounted) setState(() => loading = false);
  }

  List<CatalogEntry> get _shown {
    final q = query.trim().toLowerCase();
    return [
      for (final e in catalog?.entries ?? const <CatalogEntry>[])
        if ((pack == null || e.pack == pack) &&
            (q.isEmpty ||
                e.preset.name.toLowerCase().contains(q) ||
                e.preset.desc.toLowerCase().contains(q) ||
                e.preset.author.toLowerCase().contains(q) ||
                e.preset.tags.any((t) => t.toLowerCase().contains(q))))
          e
    ];
  }

  Future<void> _get(CatalogEntry e) async {
    await widget.presets.install(e.preset, e.id);
    if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Added "${e.preset.name}" to My presets')));
  }

  @override
  Widget build(BuildContext context) {
    final c = catalog;
    final list = _shown;
    return Scaffold(
      appBar: AppBar(title: const Text('Store'), actions: [
        IconButton(key: const Key('store-refresh'), tooltip: 'Refresh', icon: const Icon(Icons.refresh), onPressed: loading ? null : _load),
      ]),
      body: loading && c == null
          ? const Center(child: ApertureLoader(label: 'Loading…'))
          : c == null
              ? Center(
                  child: Padding(
                    padding: const EdgeInsets.all(24),
                    child: Column(mainAxisSize: MainAxisSize.min, children: [
                      const Text('Could not load the store', style: TextStyle(fontSize: 16)),
                      const SizedBox(height: 6),
                      Text(error ?? '', textAlign: TextAlign.center, style: const TextStyle(fontSize: 12)),
                      const SizedBox(height: 12),
                      FilledButton(key: const Key('store-retry'), onPressed: _load, child: const Text('Retry')),
                    ]),
                  ),
                )
              : Column(children: [
                  if (c.fromCache)
                    Container(
                      key: const Key('store-offline'),
                      width: double.infinity,
                      color: Theme.of(context).colorScheme.secondaryContainer,
                      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
                      child: const Text('Offline: saved list', style: TextStyle(fontSize: 12)),
                    ),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(12, 8, 12, 0),
                    child: TextField(
                      key: const Key('store-search'),
                      decoration: InputDecoration(
                        isDense: true,
                        prefixIcon: const Icon(Icons.search),
                        hintText: 'Search ${c.entries.length} presets',
                        border: OutlineInputBorder(borderRadius: BorderRadius.circular(24)),
                      ),
                      onChanged: (v) => setState(() => query = v),
                    ),
                  ),
                  if (c.packs.isNotEmpty)
                    SizedBox(
                      height: 46,
                      child: ListView(scrollDirection: Axis.horizontal, padding: const EdgeInsets.symmetric(horizontal: 10), children: [
                        for (final p in [null, ...c.packs])
                          Padding(
                            padding: const EdgeInsets.symmetric(horizontal: 3, vertical: 6),
                            child: FilterChip(
                              key: Key('store-pack-${p ?? 'All'}'),
                              label: Text(p ?? 'All', style: const TextStyle(fontSize: 12)),
                              selected: pack == p,
                              onSelected: (_) => setState(() => pack = p),
                            ),
                          ),
                      ]),
                    ),
                  Expanded(
                    child: list.isEmpty
                        ? const Center(child: Text('Nothing here'))
                        : GridView.builder(
                            padding: const EdgeInsets.all(10),
                            gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                                crossAxisCount: 2, crossAxisSpacing: 8, mainAxisSpacing: 8, childAspectRatio: 0.9),
                            itemCount: list.length,
                            itemBuilder: (_, i) => _tile(list[i]),
                          ),
                  ),
                ]),
    );
  }

  Widget _tile(CatalogEntry e) {
    final have = widget.presets.isInstalled(e.id);
    final img = thumbs.get(sample, e.preset);
    final scheme = Theme.of(context).colorScheme;
    return Container(
      key: Key('store-tile-${e.id}'),
      decoration: BoxDecoration(borderRadius: BorderRadius.circular(10), color: scheme.surfaceContainerHighest.withValues(alpha: 0.5)),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Expanded(
          child: SizedBox(
            width: double.infinity,
            child: ClipRRect(
              borderRadius: const BorderRadius.vertical(top: Radius.circular(10)),
              child: img == null ? const ColoredBox(color: Colors.black12) : RawImage(image: img, fit: BoxFit.cover),
            ),
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(8, 6, 8, 0),
          child: Text(e.preset.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w600)),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(8, 0, 8, 0),
          child: Text(e.preset.author.isEmpty ? e.preset.desc : '${e.preset.author} · ${e.preset.desc}',
              maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 11)),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(6, 2, 6, 6),
          child: SizedBox(
            width: double.infinity,
            child: have
                ? const OutlinedButton(onPressed: null, child: Text('Added'))
                : FilledButton(key: Key('store-get-${e.id}'), onPressed: () => _get(e), child: const Text('Get')),
          ),
        ),
      ]),
    );
  }
}
