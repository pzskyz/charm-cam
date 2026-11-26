import 'dart:typed_data';
import 'package:flutter/material.dart';
import '../transfer/photo_album.dart';
import '../transfer/video_maker.dart';

/// Pick photos of the album (oldest first: an interval run in order) and make them into a video.
/// Tap toggles one photo; long-press selects everything from the last tapped photo to this one.
class TimelapseScreen extends StatefulWidget {
  const TimelapseScreen({super.key, required this.album, required this.maker});
  final PhotoAlbum album;
  final VideoMaker maker;
  @override
  State<TimelapseScreen> createState() => _TimelapseScreenState();
}

class _TimelapseScreenState extends State<TimelapseScreen> {
  List<AlbumPhoto> photos = const [];
  final chosen = <int>{};
  int? anchor;
  int fps = 10;
  bool busy = false;
  String? error;

  @override
  void initState() {
    super.initState();
    widget.album.list().then((l) {
      if (mounted) setState(() => photos = l.where((p) => p.name.toLowerCase().endsWith('.jpg')).toList().reversed.toList());
    }, onError: (Object e) {
      if (mounted) setState(() => error = '$e');
    });
  }

  void _tap(int i) => setState(() {
        chosen.contains(i) ? chosen.remove(i) : chosen.add(i);
        anchor = i;
      });

  void _range(int i) => setState(() {
        final a = anchor ?? i;
        for (var k = a < i ? a : i; k <= (a < i ? i : a); k++) {
          chosen.add(k);
        }
        anchor = i;
      });

  Future<void> _make() async {
    final order = chosen.toList()..sort();
    setState(() => busy = true);
    String msg;
    try {
      final name = await widget.maker.make([for (final i in order) photos[i].id], fps: fps);
      msg = 'Video saved to the gallery ($name)';
      if (mounted) setState(chosen.clear);
    } catch (e) {
      msg = 'Video failed: $e';
    }
    if (!mounted) return;
    setState(() => busy = false);
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg)));
  }

  @override
  Widget build(BuildContext context) {
    final n = chosen.length;
    final secs = n / fps;
    return Scaffold(
      appBar: AppBar(
        title: Text(n == 0 ? 'Timelapse video' : '$n photos · ${secs.toStringAsFixed(1)} s'),
        actions: [
          if (n > 0) TextButton(key: const Key('tl-none'), onPressed: () => setState(chosen.clear), child: const Text('None')),
          TextButton(
            key: const Key('tl-all'),
            onPressed: () => setState(() => chosen.addAll(List.generate(photos.length, (i) => i))),
            child: const Text('All'),
          ),
        ],
      ),
      body: error != null
          ? Center(child: Text(error!))
          : Column(children: [
              const Padding(
                padding: EdgeInsets.fromLTRB(16, 8, 16, 4),
                child: Text('Oldest first. Tap a photo, then long-press another to take everything in between.',
                    style: TextStyle(fontSize: 12)),
              ),
              Expanded(
                child: GridView.builder(
                  padding: const EdgeInsets.all(6),
                  gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(crossAxisCount: 4, mainAxisSpacing: 3, crossAxisSpacing: 3),
                  itemCount: photos.length,
                  itemBuilder: (_, i) => GestureDetector(
                    key: Key('tl-$i'),
                    onTap: () => _tap(i),
                    onLongPress: () => _range(i),
                    child: Stack(fit: StackFit.expand, children: [
                      FutureBuilder<Uint8List>(
                        future: widget.album.thumb(photos[i]),
                        builder: (_, s) => s.hasData ? Image.memory(s.data!, fit: BoxFit.cover, gaplessPlayback: true) : const ColoredBox(color: Colors.black12),
                      ),
                      if (chosen.contains(i))
                        DecoratedBox(
                          decoration: BoxDecoration(
                            color: Theme.of(context).colorScheme.primary.withValues(alpha: 0.3),
                            border: Border.all(color: Theme.of(context).colorScheme.primary, width: 3),
                          ),
                          child: Align(
                            alignment: Alignment.topRight,
                            child: Padding(
                              padding: const EdgeInsets.all(3),
                              child: Text('${(chosen.toList()..sort()).indexOf(i) + 1}',
                                  style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold, shadows: [Shadow(blurRadius: 3)])),
                            ),
                          ),
                        ),
                    ]),
                  ),
                ),
              ),
              SafeArea(
                top: false,
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(12, 6, 12, 10),
                  child: Row(children: [
                    for (final f in const [5, 10, 15, 24])
                      Padding(
                        padding: const EdgeInsets.only(right: 6),
                        child: ChoiceChip(
                          key: Key('tl-fps-$f'),
                          label: Text('$f fps'),
                          visualDensity: VisualDensity.compact,
                          selected: fps == f,
                          onSelected: (_) => setState(() => fps = f),
                        ),
                      ),
                    const Spacer(),
                    FilledButton.icon(
                      key: const Key('tl-make'),
                      icon: busy
                          ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2))
                          : const Icon(Icons.movie_creation_outlined),
                      label: const Text('Make video'),
                      onPressed: n < 2 || busy ? null : _make,
                    ),
                  ]),
                ),
              ),
            ]),
    );
  }
}
