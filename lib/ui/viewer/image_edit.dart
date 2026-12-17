import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:google_mlkit_subject_segmentation/google_mlkit_subject_segmentation.dart';
import 'package:photo_manager/photo_manager.dart';
import 'package:pro_image_editor/pro_image_editor.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../core/services/hidden_albums_store.dart';
import '../../data/repositories/album_repository.dart';
import '../widgets/cached_asset_thumbnail.dart';

/// Optional sub-folder; edits always stay under Pictures/Kuva Gallery.
const editSubfolderKey = 'edit_subfolder';

String editPath(String subfolder) =>
    subfolder.isEmpty ? 'Kuva Gallery' : 'Kuva Gallery/$subfolder';

Future<String> _editFolder() async {
  final prefs = await SharedPreferences.getInstance();
  return editPath(prefs.getString(editSubfolderKey) ?? '');
}

/// Edits always save a new copy; the original is never overwritten.
Future<void> _offerCopy(
  BuildContext context,
  Uint8List bytes,
  String ext,
) async {
  final messenger = ScaffoldMessenger.of(context);
  final folder = await _editFolder();
  if (!context.mounted) return;
  final save = await showDialog<bool>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: const Text('Edited image'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          ConstrainedBox(
            constraints: const BoxConstraints(maxHeight: 320),
            child: Image.memory(bytes),
          ),
          const SizedBox(height: 12),
          Text('Folder: Pictures/$folder'),
          const Text('Change it in Settings', style: TextStyle(fontSize: 12)),
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(ctx, false),
          child: const Text('Discard'),
        ),
        FilledButton(
          onPressed: () => Navigator.pop(ctx, true),
          child: const Text('Save copy'),
        ),
      ],
    ),
  );
  if (save != true) return;
  try {
    await PhotoManager.editor.saveImage(
      bytes,
      filename: 'kuva_${DateTime.now().millisecondsSinceEpoch}.$ext',
      relativePath: 'Pictures/$folder',
    );
    messenger.showSnackBar(SnackBar(content: Text('Saved to $folder')));
  } catch (e) {
    messenger.showSnackBar(SnackBar(content: Text('Could not save: $e')));
  }
}

Future<void> editImage(BuildContext context, AssetEntity asset) async {
  final file = await asset.file;
  if (file == null || !context.mounted) return;
  Uint8List? edited;
  await Navigator.of(context).push(
    MaterialPageRoute<void>(
      builder: (editorContext) => ProImageEditor.file(
        file,
        callbacks: ProImageEditorCallbacks(
          onImageEditingComplete: (bytes) async => edited = bytes,
          onCloseEditor: (_) => Navigator.of(editorContext).pop(),
        ),
        configs: ProImageEditorConfigs(
          mainEditor: const MainEditorConfigs(
            tools: [
              SubEditorMode.cropRotate,
              SubEditorMode.sticker,
              SubEditorMode.paint,
              SubEditorMode.text,
              SubEditorMode.tune,
              SubEditorMode.filter,
              SubEditorMode.blur,
            ],
          ),
          // -1 = free crop; ratio presets are one tap away.
          cropRotateEditor: const CropRotateEditorConfigs(initAspectRatio: -1),
          stickerEditor: StickerEditorConfigs(
            builder: (setLayer, scrollController) => _ImagePicker(
              controller: scrollController,
              onPick: (picked) =>
                  setLayer(WidgetLayer(widget: Image.file(picked))),
            ),
          ),
        ),
      ),
    ),
  );
  final result = edited;
  if (result != null && context.mounted) {
    await _offerCopy(context, result, 'jpg');
  }
}

/// Folders first, then that folder's photos, for stacking one image on another.
class _ImagePicker extends StatefulWidget {
  const _ImagePicker({required this.controller, required this.onPick});

  final ScrollController controller;
  final ValueChanged<File> onPick;

  @override
  State<_ImagePicker> createState() => _ImagePickerState();
}

class _ImagePickerState extends State<_ImagePicker> {
  late final _folders = _loadFolders();
  AssetPathEntity? _folder;
  Future<List<AssetEntity>>? _photos;

  /// Hidden and locked albums stay out of the picker.
  Future<List<({AssetPathEntity path, int count, AssetEntity cover})>>
  _loadFolders() async {
    final hidden = await HiddenAlbumsStore().getHiddenAlbumIds();
    final locks = LockRepository();
    final paths = await PhotoManager.getAssetPathList(type: RequestType.image);
    final folders = <({AssetPathEntity path, int count, AssetEntity cover})>[];
    for (final path in paths) {
      if (path.isAll || hidden.contains(path.id)) continue;
      if (await locks.isAlbumLocked(path.id)) continue;
      final count = await path.assetCountAsync;
      if (count == 0) continue;
      final first = await path.getAssetListRange(start: 0, end: 1);
      if (first.isEmpty) continue;
      folders.add((path: path, count: count, cover: first.first));
    }
    return folders;
  }

  static String _name(AssetPathEntity path) =>
      path.name.isEmpty ? 'Phone storage' : path.name;

  void _open(AssetPathEntity path, int count) => setState(() {
    _folder = path;
    _photos = path.getAssetListRange(start: 0, end: count);
  });

  @override
  Widget build(BuildContext context) {
    final folder = _folder;
    return Material(
      color: Theme.of(context).colorScheme.surface,
      child: Column(
        children: [
          if (folder != null)
            ListTile(
              leading: const Icon(Icons.arrow_back),
              title: Text(_name(folder)),
              onTap: () => setState(() => _folder = null),
            ),
          Expanded(child: folder == null ? _folderGrid() : _photoGrid()),
        ],
      ),
    );
  }

  Widget _folderGrid() {
    return FutureBuilder(
      future: _folders,
      builder: (context, snap) {
        final folders = snap.data;
        if (folders == null) {
          return const Align(
            alignment: Alignment.topCenter,
            child: LinearProgressIndicator(),
          );
        }
        return GridView.builder(
          controller: widget.controller,
          padding: const EdgeInsets.all(8),
          gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
            crossAxisCount: 3,
            crossAxisSpacing: 8,
            mainAxisSpacing: 8,
            childAspectRatio: 0.8,
          ),
          itemCount: folders.length,
          itemBuilder: (context, i) {
            final item = folders[i];
            return GestureDetector(
              onTap: () => _open(item.path, item.count),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: CachedAssetThumbnail(
                      key: ValueKey(item.cover.id),
                      asset: item.cover,
                      columns: 3,
                    ),
                  ),
                  Text(
                    _name(item.path),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                  Text('${item.count}', style: const TextStyle(fontSize: 11)),
                ],
              ),
            );
          },
        );
      },
    );
  }

  Widget _photoGrid() {
    return FutureBuilder<List<AssetEntity>>(
      future: _photos,
      builder: (context, snap) {
        final assets = snap.data ?? const <AssetEntity>[];
        return GridView.builder(
          controller: widget.controller,
          padding: const EdgeInsets.all(8),
          gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
            crossAxisCount: 4,
            crossAxisSpacing: 4,
            mainAxisSpacing: 4,
          ),
          itemCount: assets.length,
          itemBuilder: (context, i) => GestureDetector(
            onTap: () async {
              final file = await assets[i].file;
              if (file != null) widget.onPick(file);
            },
            child: CachedAssetThumbnail(
              key: ValueKey(assets[i].id),
              asset: assets[i],
              columns: 4,
            ),
          ),
        );
      },
    );
  }
}

Future<void> removeBackground(BuildContext context, AssetEntity asset) async {
  final file = await asset.file;
  if (file == null || !context.mounted) return;
  final messenger = ScaffoldMessenger.of(context);
  final navigator = Navigator.of(context, rootNavigator: true);
  showDialog<void>(
    context: context,
    barrierDismissible: false,
    builder: (_) => const AlertDialog(
      title: Text('Removing background…'),
      content: LinearProgressIndicator(),
    ),
  );
  final segmenter = SubjectSegmenter(
    options: SubjectSegmenterOptions(
      enableForegroundBitmap: true,
      enableForegroundConfidenceMask: false,
      enableMultipleSubjects: SubjectResultOptions(
        enableConfidenceMask: false,
        enableSubjectBitmap: false,
      ),
    ),
  );
  Uint8List? cutout;
  String? error;
  try {
    final result = await segmenter.processImage(
      InputImage.fromFilePath(file.path),
    );
    cutout = result.foregroundBitmap;
  } catch (e) {
    error =
        'Could not remove background. The first use needs internet to '
        'download the model; try again in a minute.';
    debugPrint('Background removal failed: $e');
  } finally {
    await segmenter.close();
  }
  navigator.pop();
  if (cutout == null || !context.mounted) {
    messenger.showSnackBar(
      SnackBar(content: Text(error ?? 'No subject found in this photo')),
    );
    return;
  }
  await _offerCopy(context, cutout, 'png');
}
