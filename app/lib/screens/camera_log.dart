import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../link/camera_link.dart';

/// The camera's recent log (kept in its RAM, read over BLE): for bug reports without a serial cable.
class CameraLogScreen extends StatefulWidget {
  const CameraLogScreen({super.key, required this.link});
  final CameraLink link;
  @override
  State<CameraLogScreen> createState() => _CameraLogScreenState();
}

class _CameraLogScreenState extends State<CameraLogScreen> {
  String? text, error;
  bool busy = false;
  final _scroll = ScrollController();

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() => busy = true);
    try {
      final t = await widget.link.fetchLog();
      if (!mounted) return;
      setState(() {
        text = t;
        error = null;
      });
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (_scroll.hasClients) _scroll.jumpTo(_scroll.position.maxScrollExtent);
      });
    } catch (e) {
      if (mounted) setState(() => error = e is UnsupportedError ? 'Update the camera firmware (1.7.2+) to read its log' : e.toString());
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(
          title: const Text('Camera log'),
          actions: [
            IconButton(
              key: const Key('log-copy'),
              tooltip: 'Copy',
              icon: const Icon(Icons.copy),
              onPressed: text == null
                  ? null
                  : () async {
                      await Clipboard.setData(ClipboardData(text: text!));
                      if (context.mounted) {
                        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Log copied')));
                      }
                    },
            ),
            IconButton(key: const Key('log-refresh'), tooltip: 'Read again', icon: const Icon(Icons.refresh), onPressed: busy ? null : _load),
          ],
        ),
        body: busy && text == null
            ? const Center(child: CircularProgressIndicator())
            : error != null
                ? Center(child: Padding(padding: const EdgeInsets.all(24), child: Text(error!, key: const Key('log-error'), textAlign: TextAlign.center)))
                : SingleChildScrollView(
                    controller: _scroll,
                    padding: const EdgeInsets.all(12),
                    child: SelectableText(
                      text!.isEmpty ? '(empty)' : text!,
                      key: const Key('log-text'),
                      style: const TextStyle(fontFamily: 'monospace', fontSize: 11.5),
                    ),
                  ),
      );
}
