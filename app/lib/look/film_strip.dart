import 'package:flutter/material.dart';
import '../films_data.dart';
import '../protocol.dart';
import 'film_look.dart';
import 'look_view.dart';
import 'looks_data.dart';
import 'samples.dart';

/// Horizontal strip of film thumbnails: every film rendered on [sample] with its
/// own preset, so the choice is visible before pressing anything.
class FilmStrip extends StatelessWidget {
  const FilmStrip({
    super.key,
    required this.library,
    required this.sample,
    required this.films,
    required this.presets,
    required this.selectedId,
    required this.onTap,
    this.keyPrefix = 'film-',
    this.edited = const {},
    this.enabled = true,
    this.looks = const {},
  });

  final SampleLibrary library;
  final Sample sample;
  final List<String> films;
  final List<FilmParams> presets;
  final String? selectedId;
  final void Function(String id) onTap;
  final String keyPrefix;
  final Set<String> edited; // ids with unsaved changes
  final bool enabled;
  final Map<String, FilmLook> looks; // overrides of defaultLooks by film id

  String _name(String id) => factoryFilms.where((f) => f.id == id).firstOrNull?.name ?? id;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return SizedBox(
      height: 118,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 12),
        itemCount: films.length,
        separatorBuilder: (_, _) => const SizedBox(width: 8),
        itemBuilder: (_, i) {
          final id = films[i];
          final sel = id == selectedId;
          return InkWell(
            key: Key('$keyPrefix$id'),
            onTap: enabled ? () => onTap(id) : null,
            borderRadius: BorderRadius.circular(8),
            child: Opacity(
              opacity: enabled ? 1 : 0.45,
              child: Container(
                width: 112,
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(color: sel ? scheme.primary : Colors.transparent, width: 2),
                ),
                child: Column(children: [
                  ClipRRect(
                    borderRadius: const BorderRadius.vertical(top: Radius.circular(6)),
                    child: i < presets.length
                        ? LookView(library: library, sample: sample, params: presets[i], look: looks[id] ?? lookFor(id), width: 160)
                        : const SizedBox(height: 80),
                  ),
                  Padding(
                    padding: const EdgeInsets.only(top: 4),
                    child: Text('${_name(id)}${edited.contains(id) ? ' •' : ''}',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(fontSize: 12, fontWeight: sel ? FontWeight.bold : FontWeight.normal)),
                  ),
                ]),
              ),
            ),
          );
        },
      ),
    );
  }
}
