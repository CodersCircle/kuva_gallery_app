import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:hugeicons/hugeicons.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:path/path.dart' as p;
import 'package:photo_manager/photo_manager.dart';

import '../../core/errors/vault_hide_exception.dart';
import '../../core/services/gallery_index_cache.dart';
import '../../core/services/share_service.dart';
import '../../core/services/thumbnail_cache_service.dart';
import '../../core/services/thumbnail_prefetch_service.dart';
import '../../core/theme/app_theme.dart';
import '../../core/theme/colors.dart';
import '../../core/theme/spacing.dart';
import '../../data/datasources/photo_manager_datasource.dart';
import '../../domain/models/album_model.dart';
import '../../domain/models/media_asset.dart';
import '../../providers/app_providers.dart';
import '../widgets/album_cover_thumbnail.dart';
import '../widgets/locked_album_placeholder.dart';
import '../widgets/cached_asset_thumbnail.dart';
import '../widgets/delete_to_bin.dart';
import '../widgets/glass_app_bar.dart';
import '../widgets/hide_confirm_dialog.dart';
import '../widgets/pinch_zoom_grid.dart';
import '../widgets/shimmer_box.dart';

/// Album asset grid with pinch-to-zoom, multi-select, and share.
class AlbumScreen extends ConsumerStatefulWidget {
  const AlbumScreen({super.key, required this.album});

  final AlbumModel album;

  @override
  ConsumerState<AlbumScreen> createState() => _AlbumScreenState();
}

class _AlbumScreenState extends ConsumerState<AlbumScreen>
    with SingleTickerProviderStateMixin {
  final _datasource = PhotoManagerDatasource();
  final _scrollController = ScrollController();
  final _assets = <MediaAsset>[];
  var _cachedEntries = <CachedMediaEntry>[];
  final _selected = <String>{};
  var _page = 0;
  var _loading = false;
  var _hasMore = true;
  var _loadFailed = false;
  var _selectionMode = false;
  var _videosOnly = false;
  var _isPinching = false;
  late AnimationController _zoomAnim;

  List<MediaAsset> get _visibleAssets =>
      _videosOnly ? _assets.where((a) => a.isVideo).toList() : _assets;
  double _displayColumns = 4;
  int? _openStartedMs;
  var _loggedFirstFrame = false;
  var _lastPrefetchedIndex = -1;
  int? _dragAnchor;
  var _dragMoved = false;
  var _anchorWasSelected = false;
  var _beforeDrag = <String>{};

  @override
  void initState() {
    super.initState();
    _cachedEntries = GalleryIndexCache.instance.getCachedAssets(
      widget.album.id,
    );
    _openStartedMs = DateTime.now().millisecondsSinceEpoch;
    _zoomAnim = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 200),
    );
    _scrollController.addListener(_onScroll);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _verifyAccessAndLoad();
      unawaited(
        ThumbnailPrefetchService.instance.warmAlbumOnOpen(widget.album),
      );
    });
  }

  Future<void> _verifyAccessAndLoad() async {
    final locked = await ref.read(albumLockedProvider(widget.album.id).future);
    final unlocked = ref.read(unlockedAlbumsProvider);
    if (!AlbumAccessGuard.canNavigate(
      isLocked: locked,
      unlockedAlbumIds: unlocked,
      albumId: widget.album.id,
    )) {
      if (mounted) context.pop();
      return;
    }
    await _loadMore();
  }

  @override
  void dispose() {
    _scrollController.dispose();
    _zoomAnim.dispose();
    super.dispose();
  }

  void _onScroll() {
    if (_scrollController.hasClients && _assets.isNotEmpty) {
      final columns = ref.read(albumGridColumnsProvider(widget.album.id));
      final offset = _scrollController.offset;
      final tileSize =
          (MediaQuery.sizeOf(context).width - AppSpacing.xs * 2) / columns;
      final row = (offset / (tileSize + 2)).floor();
      final lastVisible = ((row + 6) * columns).clamp(0, _assets.length - 1);
      if (lastVisible > _lastPrefetchedIndex) {
        _lastPrefetchedIndex = lastVisible;
        unawaited(
          ThumbnailPrefetchService.instance.prefetchScrollAhead(
            visibleAssets: const [],
            allAssets: _assets.map((a) => a.entity).toList(),
            lastVisibleIndex: lastVisible,
          ),
        );
      }
    }

    if (!_scrollController.hasClients || _loading || !_hasMore) return;
    if (_scrollController.position.pixels >=
        _scrollController.position.maxScrollExtent - 400) {
      _loadMore();
    }
  }

  Future<void> _loadMore() async {
    if (_loading || !_hasMore) return;
    _loading = true;
    try {
      final pageResult = await _datasource.getAssetsPaged(
        albumPath: widget.album.assetPath,
        albumId: widget.album.id,
        page: _page,
      );
      final hiddenIds = await ref.read(hiddenAssetIdsProvider.future);
      final visible = pageResult.items
          .where((a) => !hiddenIds.contains(a.id))
          .toList();
      if (!mounted) return;
      final isFirstPage = _page == 0;
      setState(() {
        _assets.addAll(visible);
        _cachedEntries = const [];
        _page++;
        _hasMore = pageResult.hasMore;
        _loadFailed = false;
      });
      if (isFirstPage && visible.isNotEmpty) {
        unawaited(
          GalleryIndexCache.instance.saveAlbumAssets(widget.album.id, visible),
        );
      }
    } catch (e) {
      // Reset state so the shimmer doesn't spin forever; retry on tap/scroll.
      if (mounted) setState(() => _loadFailed = true);
      return;
    } finally {
      _loading = false;
    }
    _fillViewportIfNeeded();

    if (!_loggedFirstFrame && _openStartedMs != null && _page == 1) {
      _loggedFirstFrame = true;
      final elapsed = DateTime.now().millisecondsSinceEpoch - _openStartedMs!;
      if (kDebugMode) {
        debugPrint(
          'AlbumScreen: first batch ready in ${elapsed}ms '
          '(${_assets.length} assets, album=${widget.album.name})',
        );
      }
    }
  }

  /// Dense grids (8-10 columns) may not scroll after page 1 — keep loading.
  void _fillViewportIfNeeded() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || _loading || !_hasMore || _loadFailed) return;
      if (_scrollController.hasClients &&
          _scrollController.position.maxScrollExtent <= 0) {
        _loadMore();
      }
    });
  }

  /// Reload the pages already shown, after photos are added or removed.
  Future<void> _reload() async {
    if (_loading || _page == 0) return;
    _loading = true;
    try {
      final hidden = await ref.read(hiddenAssetIdsProvider.future);
      final fresh = <MediaAsset>[];
      var more = true;
      var page = 0;
      while (page < _page && more) {
        final result = await _datasource.getAssetsPaged(
          albumPath: widget.album.assetPath,
          albumId: widget.album.id,
          page: page++,
        );
        fresh.addAll(result.items.where((a) => !hidden.contains(a.id)));
        more = result.hasMore;
      }
      if (!mounted) return;
      setState(() {
        _assets
          ..clear()
          ..addAll(fresh);
        _page = page;
        _hasMore = more;
        _selected.retainAll(fresh.map((a) => a.id).toSet());
      });
    } catch (e) {
      debugPrint('Album reload failed: $e');
    } finally {
      _loading = false;
    }
  }

  /// Index of the tile under the finger.
  int? _tileAt(Offset position) {
    final result = HitTestResult();
    WidgetsBinding.instance.hitTestInView(
      result,
      position,
      View.of(context).viewId,
    );
    for (final entry in result.path) {
      final target = entry.target;
      if (target is RenderMetaData && target.metaData is int) {
        return target.metaData as int;
      }
    }
    return null;
  }

  void _startDragSelect(int index) {
    final visible = _visibleAssets;
    if (index < 0 || index >= visible.length) return;
    final id = visible[index].id;
    _dragAnchor = index;
    _dragMoved = false;
    _anchorWasSelected = _selected.contains(id);
    _beforeDrag = {..._selected};
    setState(() {
      _selectionMode = true;
      _selected.add(id);
    });
  }

  /// Selects everything between the first tile and the one under the finger.
  void _dragSelect(Offset position) {
    final anchor = _dragAnchor;
    if (anchor == null) return;
    final visible = _visibleAssets;
    final height = MediaQuery.sizeOf(context).height;
    if (_scrollController.hasClients) {
      final step = position.dy > height - 100
          ? 24.0
          : position.dy < 140
          ? -24.0
          : 0.0;
      if (step != 0) {
        _scrollController.jumpTo(
          (_scrollController.offset + step).clamp(
            0.0,
            _scrollController.position.maxScrollExtent,
          ),
        );
      }
    }
    final index = _tileAt(position);
    if (index == null || index >= visible.length) return;
    if (index != anchor) _dragMoved = true;
    final from = index < anchor ? index : anchor;
    final to = index < anchor ? anchor : index;
    setState(() {
      _selected
        ..clear()
        ..addAll(_beforeDrag)
        ..addAll(visible.sublist(from, to + 1).map((a) => a.id));
    });
  }

  void _startSlideSelectAtPosition(Offset globalPosition) {
    final index = _tileAt(globalPosition);
    if (index == null) return;
    final visible = _visibleAssets;
    if (index < 0 || index >= visible.length) return;
    final id = visible[index].id;
    _dragAnchor = index;
    _dragMoved = false;
    _anchorWasSelected = _selected.contains(id);
    _beforeDrag = {..._selected};
    setState(() {
      _selectionMode = true;
      _selected.add(id);
    });
  }

  /// Long-press on an already selected tile, without dragging, offers hide.
  void _endDragSelect({bool allowHideOnNoMove = true}) {
    final anchor = _dragAnchor;
    _dragAnchor = null;
    final visible = _visibleAssets;
    if (allowHideOnNoMove &&
        anchor != null &&
        anchor < visible.length &&
        !_dragMoved &&
        _anchorWasSelected) {
      _hideAsset(visible[anchor]);
    }
  }

  void _onColumnsChanged(int columns) {
    ref
        .read(albumGridColumnsProvider(widget.album.id).notifier)
        .setColumns(columns);
    _zoomAnim.forward(from: 0);
    setState(() => _displayColumns = columns.toDouble());
  }

  void _exitSelection() {
    setState(() {
      _selectionMode = false;
      _selected.clear();
    });
  }

  void _toggleSelection(MediaAsset asset) {
    setState(() {
      if (_selected.contains(asset.id)) {
        _selected.remove(asset.id);
        if (_selected.isEmpty) _selectionMode = false;
      } else {
        _selected.add(asset.id);
      }
    });
  }

  void _onTileTap(MediaAsset asset, int index) {
    if (_selectionMode) {
      _toggleSelection(asset);
      return;
    }
    context.push('/viewer', extra: {'assets': _visibleAssets, 'index': index});
  }

  Future<void> _toggleVideosOnly() async {
    setState(() => _videosOnly = !_videosOnly);
    if (!_videosOnly) return;
    // Load remaining pages so every video clip in the album is segregated.
    while (mounted && _videosOnly && _hasMore && !_loadFailed) {
      if (_loading) {
        await Future<void>.delayed(const Duration(milliseconds: 50));
      } else {
        await _loadMore();
      }
    }
  }

  /// Loads the remaining pages first, so "all" means the whole album.
  Future<void> _selectAll() async {
    while (mounted && _hasMore && !_loadFailed) {
      if (_loading) {
        await Future<void>.delayed(const Duration(milliseconds: 50));
      } else {
        await _loadMore();
      }
    }
    if (mounted && _selectionMode) {
      setState(() => _selected.addAll(_visibleAssets.map((a) => a.id)));
    }
  }

  Future<void> _deleteSelected() async {
    final entities = _assets
        .where((a) => _selected.contains(a.id))
        .map((a) => a.entity)
        .toList();
    final moved = await deleteToBin(context, entities);
    if (moved.isEmpty || !mounted) return;
    setState(() => _assets.removeWhere((a) => moved.contains(a.id)));
    _exitSelection();
    ref.invalidate(albumsProvider);
  }

  Future<void> _shareSelected() async {
    final entities = _assets
        .where((a) => _selected.contains(a.id))
        .map((a) => a.entity)
        .toList();
    await ShareService.instance.shareAssets(entities, context: context);
    _exitSelection();
  }

  Future<void> _hideSelectedItems() async {
    final selectedAssets = _assets
        .where((a) => _selected.contains(a.id))
        .toList();
    if (selectedAssets.isEmpty) return;

    final confirm = await confirmHideItem(context);
    if (!confirm || !mounted) return;

    showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => const AlertDialog(
        title: Text('Hiding in Vault…'),
        content: LinearProgressIndicator(),
      ),
    );

    final hiddenIds = <String>{};
    try {
      for (final asset in selectedAssets) {
        await ref
            .read(vaultRepositoryProvider)
            .hideAsset(
              entity: asset.entity,
              albumId: 'kuva_single',
              albumName: 'Kuva Single',
            );
        hiddenIds.add(asset.id);
      }
    } catch (e) {
      debugPrint('Hide selected failed: $e');
    }

    if (mounted) Navigator.pop(context);

    if (hiddenIds.isEmpty) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Hide failed — your original photos were not touched'),
          ),
        );
      }
      return;
    }

    if (mounted) {
      setState(() {
        _assets.removeWhere((a) => hiddenIds.contains(a.id));
        _selected.removeAll(hiddenIds);
        if (_selected.isEmpty) _selectionMode = false;
      });
    }
    ref.invalidate(albumsProvider);
    ref.invalidate(hiddenAssetIdsProvider);
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            '${hiddenIds.length} item${hiddenIds.length == 1 ? '' : 's'} hidden in Vault (Kuva Single)',
          ),
        ),
      );
    }
  }

  Future<void> _copySelected() => _copyOrMoveSelected(move: false);

  Future<void> _moveSelected() => _copyOrMoveSelected(move: true);

  Future<void> _copyOrMoveSelected({required bool move}) async {
    final selectedAssets = _assets
        .where((a) => _selected.contains(a.id))
        .toList();
    if (selectedAssets.isEmpty) return;

    final dest = await _pickDestinationFolder(
      title: move ? 'Move to folder' : 'Copy to folder',
    );
    if (dest == null || !mounted) return;

    showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => AlertDialog(
        title: Text(move ? 'Moving…' : 'Copying…'),
        content: const LinearProgressIndicator(),
      ),
    );

    final succeeded = <MediaAsset>[];
    try {
      for (final asset in selectedAssets) {
        final file = await asset.entity.file;
        if (file == null || !await file.exists()) continue;
        final fileName = p.basename(file.path);
        final saved = asset.isVideo
            ? await PhotoManager.editor.saveVideo(
                file,
                title: fileName,
                relativePath: dest.relativePath,
              )
            : await PhotoManager.editor.saveImageWithPath(
                file.path,
                title: fileName,
                relativePath: dest.relativePath,
              );
        if (saved.id.isNotEmpty) {
          succeeded.add(asset);
        }
      }
    } catch (e) {
      debugPrint('${move ? "Move" : "Copy"} failed: $e');
    }

    if (mounted) Navigator.pop(context);

    if (succeeded.isEmpty) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Could not ${move ? 'move' : 'copy'} items')),
        );
      }
      return;
    }

    var count = succeeded.length;
    if (move) {
      try {
        final movedIds = await PhotoManager.editor.android.moveToTrash(
          succeeded.map((a) => a.entity).toList(),
        );
        if (movedIds.isNotEmpty && mounted) {
          final idSet = movedIds.toSet();
          setState(() => _assets.removeWhere((a) => idSet.contains(a.id)));
          count = movedIds.length;
        }
      } catch (e) {
        debugPrint('Move cleanup failed: $e');
      }
    }

    ref.invalidate(albumsProvider);
    _exitSelection();
    if (mounted) {
      final verb = move ? 'Moved' : 'Copied';
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            '$verb $count item${count == 1 ? '' : 's'} to ${dest.name}',
          ),
        ),
      );
    }
  }

  Future<({String name, String relativePath})?> _pickDestinationFolder({
    required String title,
  }) async {
    final allAlbums = await ref.read(albumsProvider.future);
    final folders = allAlbums.where((a) => a.id != widget.album.id).toList();
    if (!mounted) return null;

    return showModalBottomSheet<({String name, String relativePath})>(
      context: context,
      isScrollControlled: true,
      builder: (ctx) => SafeArea(
        child: DraggableScrollableSheet(
          initialChildSize: 0.6,
          minChildSize: 0.35,
          maxChildSize: 0.85,
          expand: false,
          builder: (ctx, scrollController) => Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
                child: Text(
                  title,
                  style: Theme.of(ctx).textTheme.titleMedium,
                ),
              ),
              ListTile(
                leading: const HugeIcon(
                  icon: HugeIcons.strokeRoundedFolderAdd,
                  color: KuvaColors.primaryViolet,
                ),
                title: const Text('New folder'),
                onTap: () async {
                  final name = await _askNewFolderName(ctx);
                  if (name == null || name.isEmpty || !ctx.mounted) return;
                  Navigator.pop(
                    ctx,
                    (name: name, relativePath: 'Pictures/$name'),
                  );
                },
              ),
              const Divider(height: 1),
              Expanded(
                child: ListView.builder(
                  controller: scrollController,
                  itemCount: folders.length,
                  itemBuilder: (ctx, i) {
                    final folder = folders[i];
                    return ListTile(
                      leading: ClipRRect(
                        borderRadius: BorderRadius.circular(8),
                        child: SizedBox(
                          width: 44,
                          height: 44,
                          child: AlbumCoverThumbnail(
                            albumId: folder.id,
                            albumPath: folder.assetPath,
                            assetCount: folder.assetCount,
                          ),
                        ),
                      ),
                      title: Text(folder.name),
                      subtitle: Text('${folder.assetCount} items'),
                      onTap: () async {
                        var relPath = 'Pictures/${folder.name}';
                        try {
                          final sample = await folder.assetPath
                              .getAssetListRange(start: 0, end: 1);
                          final existing = sample.firstOrNull?.relativePath;
                          if (existing != null && existing.isNotEmpty) {
                            relPath = existing.endsWith('/')
                                ? existing.substring(0, existing.length - 1)
                                : existing;
                          }
                        } catch (_) {}
                        if (ctx.mounted) {
                          Navigator.pop(
                            ctx,
                            (name: folder.name, relativePath: relPath),
                          );
                        }
                      },
                    );
                  },
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Future<String?> _askNewFolderName(BuildContext context) async {
    final controller = TextEditingController();
    final raw = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('New folder'),
        content: TextField(
          controller: controller,
          autofocus: true,
          decoration: const InputDecoration(hintText: 'Folder name'),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, controller.text),
            child: const Text('Create'),
          ),
        ],
      ),
    );
    controller.dispose();
    return raw?.replaceAll(RegExp(r'[\\/:*?"<>|.]'), '').trim();
  }

  @override
  Widget build(BuildContext context) {
    ref.listen<int>(mediaRevisionProvider, (_, __) => _reload());
    final columns = ref.watch(albumGridColumnsProvider(widget.album.id));
    if (_displayColumns.round() != columns) {
      _displayColumns = columns.toDouble();
    }
    final viewportHeight = MediaQuery.sizeOf(context).height;
    final visible = _visibleAssets;
    final selectionColor = Theme.of(context).brightness == Brightness.dark
        ? Colors.white
        : Colors.black;
    final showCachedPreview =
        _assets.isEmpty && !_videosOnly && _cachedEntries.isNotEmpty;

    return Scaffold(
      extendBodyBehindAppBar: true,
      appBar: GlassAppBar(
        title: Text(
          _selectionMode
              ? '${_selected.length} selected'
              : _videosOnly
              ? '${widget.album.name} · Clips'
              : widget.album.name,
        ),
        leading: IconButton(
          icon: HugeIcon(
            icon: _selectionMode
                ? HugeIcons.strokeRoundedCancel01
                : HugeIcons.strokeRoundedArrowLeft01,
          ),
          onPressed: () {
            if (_selectionMode) {
              _exitSelection();
            } else {
              context.pop();
            }
          },
        ),
        actions: [
          if (_selectionMode) ...[
            IconButton(
              icon: const HugeIcon(icon: HugeIcons.strokeRoundedShare08),
              tooltip: 'Share selected',
              onPressed: _selected.isEmpty ? null : _shareSelected,
            ),
            IconButton(
              icon: const HugeIcon(icon: HugeIcons.strokeRoundedDelete02),
              tooltip: 'Delete selected',
              onPressed: _selected.isEmpty ? null : _deleteSelected,
            ),
            PopupMenuButton<String>(
              icon: const HugeIcon(icon: HugeIcons.strokeRoundedMoreVertical),
              tooltip: 'More actions',
              onSelected: (value) {
                switch (value) {
                  case 'select_all':
                    _selectAll();
                  case 'copy':
                    _copySelected();
                  case 'move':
                    _moveSelected();
                  case 'hide':
                    _hideSelectedItems();
                }
              },
              itemBuilder: (_) => [
                const PopupMenuItem(
                  value: 'select_all',
                  child: Row(
                    children: [
                      HugeIcon(
                        icon: HugeIcons.strokeRoundedCheckmarkCircle02,
                        size: 20,
                      ),
                      SizedBox(width: 12),
                      Text('Select all'),
                    ],
                  ),
                ),
                PopupMenuItem(
                  value: 'copy',
                  enabled: _selected.isNotEmpty,
                  child: const Row(
                    children: [
                      HugeIcon(icon: HugeIcons.strokeRoundedCopy01, size: 20),
                      SizedBox(width: 12),
                      Text('Copy to folder'),
                    ],
                  ),
                ),
                PopupMenuItem(
                  value: 'move',
                  enabled: _selected.isNotEmpty,
                  child: const Row(
                    children: [
                      HugeIcon(
                        icon: HugeIcons.strokeRoundedFolderTransfer,
                        size: 20,
                      ),
                      SizedBox(width: 12),
                      Text('Move to folder'),
                    ],
                  ),
                ),
                PopupMenuItem(
                  value: 'hide',
                  enabled: _selected.isNotEmpty,
                  child: const Row(
                    children: [
                      HugeIcon(
                        icon: HugeIcons.strokeRoundedViewOffSlash,
                        size: 20,
                      ),
                      SizedBox(width: 12),
                      Text('Hide in Kuva Single'),
                    ],
                  ),
                ),
              ],
            ),
          ] else ...[
            IconButton(
              icon: HugeIcon(
                icon: HugeIcons.strokeRoundedPlaySquare,
                color: _videosOnly ? KuvaColors.primaryViolet : null,
              ),
              tooltip: _videosOnly ? 'Show all items' : 'Clips (videos only)',
              onPressed: _toggleVideosOnly,
            ),
            if (ref.watch(albumLockedProvider(widget.album.id)).valueOrNull ==
                true)
              IconButton(
                icon: const HugeIcon(
                  icon: HugeIcons.strokeRoundedSquareUnlock02,
                ),
                tooltip: 'Remove album lock',
                onPressed: _removeLock,
              ),
            IconButton(
              icon: const HugeIcon(icon: HugeIcons.strokeRoundedViewOffSlash),
              tooltip: 'Hide album',
              onPressed: () => _hideSelected(context),
            ),
          ],
        ],
      ),
      body: SafeArea(
        child: PinchZoomGrid(
          columns: columns,
          onColumnsChanged: _onColumnsChanged,
          onPinchingChanged: (pinching) {
            if (_isPinching != pinching && mounted) {
              setState(() => _isPinching = pinching);
            }
          },
          child: AnimatedBuilder(
            animation: _zoomAnim,
            builder: (context, child) {
              final t = Curves.easeOut.transform(_zoomAnim.value);
              return Transform.scale(
                scale: 0.97 + (0.03 * t),
                child: Opacity(opacity: 0.88 + (0.12 * t), child: child),
              );
            },
            child: showCachedPreview
                ? GridView.builder(
                    controller: _scrollController,
                    padding: const EdgeInsets.all(AppSpacing.xs),
                    gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                      crossAxisCount: columns,
                      crossAxisSpacing: 2,
                      mainAxisSpacing: 2,
                      childAspectRatio: 1,
                    ),
                    itemCount: _cachedEntries.length,
                    itemBuilder: (context, index) {
                      final entry = _cachedEntries[index];
                      final thumb = ThumbnailCacheService.instance
                          .memoryOrDiskGetSync(
                            entry.id,
                            thumbnailSizeForColumns(columns),
                          );
                      return ClipRSuperellipse(
                        borderRadius: BorderRadius.circular(
                          AppTheme.tileRadius,
                        ),
                        child: Stack(
                          fit: StackFit.expand,
                          children: [
                            if (thumb != null && thumb.isNotEmpty)
                              Image.memory(
                                thumb,
                                fit: BoxFit.cover,
                                gaplessPlayback: true,
                              )
                            else
                              ColoredBox(
                                color: Theme.of(
                                  context,
                                ).colorScheme.surfaceContainerHighest,
                              ),
                            if (entry.isVideo)
                              const Positioned(
                                right: 4,
                                bottom: 4,
                                child: HugeIcon(
                                  icon: HugeIcons.strokeRoundedPlayCircle,
                                  color: Colors.white,
                                  size: 18,
                                ),
                              ),
                          ],
                        ),
                      );
                    },
                  )
                : _videosOnly && visible.isEmpty && !_hasMore && !_loading
                ? const Center(child: Text('No video clips in this album'))
                : GestureDetector(
                    behavior: HitTestBehavior.translucent,
                    onPanStart: _selectionMode
                        ? (d) => _startSlideSelectAtPosition(d.globalPosition)
                        : null,
                    onPanUpdate: _selectionMode
                        ? (d) => _dragSelect(d.globalPosition)
                        : null,
                    onPanEnd: _selectionMode
                        ? (_) => _endDragSelect(allowHideOnNoMove: false)
                        : null,
                    child: GridView.builder(
                      controller: _scrollController,
                      physics: (_selectionMode || _isPinching)
                          ? const NeverScrollableScrollPhysics()
                          : null,
                      addAutomaticKeepAlives: false,
                      addRepaintBoundaries: true,
                      cacheExtent: viewportHeight * 0.5,
                      padding: const EdgeInsets.all(AppSpacing.xs),
                      gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                        crossAxisCount: columns,
                        crossAxisSpacing: 2,
                        mainAxisSpacing: 2,
                        childAspectRatio: 1,
                      ),
                      itemCount:
                          visible.length + (_hasMore && !_loadFailed ? 1 : 0),
                      itemBuilder: (context, index) {
                        if (index >= visible.length) {
                          return const ShimmerBox(
                            borderRadius: AppTheme.tileRadius,
                          );
                        }
                        final asset = visible[index];
                        final selected = _selected.contains(asset.id);
                        return MetaData(
                          metaData: index,
                          behavior: HitTestBehavior.opaque,
                          child: GestureDetector(
                            onTap: () => _onTileTap(asset, index),
                            onLongPressStart: (_) => _startDragSelect(index),
                            onLongPressMoveUpdate: (d) =>
                                _dragSelect(d.globalPosition),
                            onLongPressEnd: (_) => _endDragSelect(),
                            child: DecoratedBox(
                              position: DecorationPosition.foreground,
                              decoration: selected
                                  ? ShapeDecoration(
                                      shape: RoundedSuperellipseBorder(
                                        borderRadius: BorderRadius.circular(
                                          AppTheme.tileRadius,
                                        ),
                                        side: BorderSide(
                                          color: selectionColor,
                                          width: 3,
                                        ),
                                      ),
                                    )
                                  : const BoxDecoration(),
                              child: Stack(
                                fit: StackFit.expand,
                                children: [
                                  CachedAssetThumbnail(
                                    asset: asset.entity,
                                    columns: columns,
                                    isVideo: asset.isVideo,
                                  ),
                                  if (_selectionMode)
                                    Positioned(
                                      top: 5,
                                      right: 5,
                                      child: selected
                                          ? Container(
                                              width: 24,
                                              height: 24,
                                              decoration: const BoxDecoration(
                                                color: Colors.white,
                                                shape: BoxShape.circle,
                                                boxShadow: [
                                                  BoxShadow(
                                                    color: Colors.black38,
                                                    blurRadius: 4,
                                                  ),
                                                ],
                                              ),
                                              alignment: Alignment.center,
                                              child: const HugeIcon(
                                                icon:
                                                    HugeIcons.strokeRoundedTick02,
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
                                                border: Border.all(
                                                  color: Colors.white,
                                                  width: 1.8,
                                                ),
                                              ),
                                            ),
                                    ),
                                ],
                              ),
                            ),
                          ),
                        );
                      },
                    ),
                  ),
          ),
        ),
      ),
    );
  }

  Future<void> _removeLock() async {
    await ref.read(lockRepositoryProvider).unlockAlbum(widget.album.id);
    ref
        .read(unlockedAlbumsProvider.notifier)
        .update((s) => {...s}..remove(widget.album.id));
    ref.invalidate(albumLockedProvider(widget.album.id));
    if (mounted) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('Album lock removed')));
    }
  }

  Future<void> _hideAsset(MediaAsset asset) async {
    final confirm = await confirmHideItem(context);
    if (!confirm) return;

    try {
      await ref
          .read(vaultRepositoryProvider)
          .hideAsset(
            entity: asset.entity,
            albumId: 'kuva_single',
            albumName: 'Kuva Single',
          );
      setState(() {
        _assets.removeWhere((a) => a.id == asset.id);
        _selected.remove(asset.id);
      });
      ref.invalidate(albumsProvider);
      ref.invalidate(hiddenAssetIdsProvider);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Hidden in Vault — original kept on device'),
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        final message = e is VaultHideException
            ? e.message
            : 'Hide failed — your original photo was not touched';
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text(message)));
      }
    }
  }

  Future<void> _hideSelected(BuildContext context) async {
    final confirm = await confirmHideAlbum(
      context,
      albumName: widget.album.name,
    );
    if (!confirm || !context.mounted) return;

    await ref.read(vaultRepositoryProvider).hideAlbumWithoutPin(widget.album);
    ref.invalidate(albumsProvider);
    ref.invalidate(hiddenAlbumsProvider);
    if (mounted) {
      context.pop();
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('"${widget.album.name}" hidden in Vault')),
      );
    }
  }
}
