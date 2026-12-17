import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:hugeicons/hugeicons.dart';

import '../../core/services/native_bridge.dart';

/// System Bin: restore items or delete them for good.
class BinScreen extends StatefulWidget {
  const BinScreen({super.key});

  @override
  State<BinScreen> createState() => _BinScreenState();
}

class _BinScreenState extends State<BinScreen> {
  List<Map<dynamic, dynamic>>? _items;
  final _selected = <String>{};
  final _thumbs = <String, Future<Uint8List?>>{};

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    var items = <Map<dynamic, dynamic>>[];
    try {
      items = (await nativeChannel.invokeListMethod<Map>('listBin')) ?? [];
    } catch (e) {
      debugPrint('Bin load failed: $e');
    }
    if (!mounted) return;
    setState(() {
      _items = items;
      _selected.clear();
    });
  }

  /// Android shows its own confirmation dialog for both actions.
  Future<void> _run(String method) async {
    final done = await nativeChannel.invokeMethod<bool>(
      method,
      _selected.toList(),
    );
    if (done == true) await _load();
  }

  @override
  Widget build(BuildContext context) {
    final items = _items;
    final all = items != null && _selected.length == items.length;
    return Scaffold(
      appBar: AppBar(
        title: Text(
          _selected.isEmpty ? 'Trash' : '${_selected.length} selected',
        ),
        actions: [
          if (items != null && items.isNotEmpty)
            TextButton(
              onPressed: () => setState(() {
                _selected.clear();
                if (!all)
                  _selected.addAll(items.map((i) => i['uri'] as String));
              }),
              child: Text(all ? 'Clear' : 'Select all'),
            ),
        ],
      ),
      body: items == null
          ? const Align(
              alignment: Alignment.topCenter,
              child: LinearProgressIndicator(),
            )
          : items.isEmpty
          ? const Center(child: Text('Trash is empty'))
          : GridView.builder(
              padding: const EdgeInsets.all(8),
              gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                crossAxisCount: 3,
                crossAxisSpacing: 4,
                mainAxisSpacing: 4,
              ),
              itemCount: items.length,
              itemBuilder: (context, i) => _tile(items[i]),
            ),
      bottomNavigationBar: _selected.isEmpty
          ? null
          : SafeArea(
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: Row(
                  children: [
                    Expanded(
                      child: FilledButton(
                        onPressed: () => _run('restore'),
                        child: const Text('Restore'),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: OutlinedButton(
                        onPressed: () => _run('deleteForever'),
                        child: const Text('Delete forever'),
                      ),
                    ),
                  ],
                ),
              ),
            ),
    );
  }

  Widget _tile(Map<dynamic, dynamic> item) {
    final uri = item['uri'] as String;
    final selected = _selected.contains(uri);
    return GestureDetector(
      onTap: () =>
          setState(() => selected ? _selected.remove(uri) : _selected.add(uri)),
      child: ClipRSuperellipse(
        borderRadius: BorderRadius.circular(8),
        child: Stack(
          fit: StackFit.expand,
          children: [
            FutureBuilder<Uint8List?>(
              future: _thumbs[uri] ??= nativeChannel.invokeMethod<Uint8List>(
                'binThumbnail',
                uri,
              ),
              builder: (context, snap) => snap.data == null
                  ? ColoredBox(
                      color: Theme.of(
                        context,
                      ).colorScheme.surfaceContainerHighest,
                    )
                  : Image.memory(snap.data!, fit: BoxFit.cover),
            ),
            if (item['video'] == true)
              const Positioned(
                left: 4,
                bottom: 4,
                child: HugeIcon(
                  icon: HugeIcons.strokeRoundedPlayCircle,
                  color: Colors.white,
                  size: 18,
                ),
              ),
            Positioned(
              right: 5,
              top: 5,
              child: selected
                  ? Container(
                      width: 24,
                      height: 24,
                      decoration: const BoxDecoration(
                        color: Colors.white,
                        shape: BoxShape.circle,
                        boxShadow: [
                          BoxShadow(color: Colors.black38, blurRadius: 4),
                        ],
                      ),
                      alignment: Alignment.center,
                      child: const HugeIcon(
                        icon: HugeIcons.strokeRoundedTick02,
                        color: Colors.black,
                        size: 15,
                      ),
                    )
                  : Container(
                      width: 24,
                      height: 24,
                      decoration: BoxDecoration(
                        color: Colors.black26,
                        shape: BoxShape.circle,
                        border: Border.all(color: Colors.white, width: 1.8),
                      ),
                    ),
            ),
          ],
        ),
      ),
    );
  }
}
