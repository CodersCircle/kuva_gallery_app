import 'package:flutter/material.dart';
import 'package:hugeicons/hugeicons.dart';
import 'package:photo_manager/photo_manager.dart';

import '../../core/services/thumbnail_cache_service.dart';
import '../../core/theme/app_theme.dart';

/// Grid tile thumbnail with priority queue, backoff retry, cloud-stub icon.
class CachedAssetThumbnail extends StatefulWidget {
  const CachedAssetThumbnail({
    super.key,
    required this.asset,
    required this.columns,
    this.isVideo = false,
  });

  final AssetEntity asset;
  final int columns;
  final bool isVideo;

  @override
  State<CachedAssetThumbnail> createState() => _CachedAssetThumbnailState();
}

class _CachedAssetThumbnailState extends State<CachedAssetThumbnail> {
  late Future<ThumbnailLoadResult> _future;
  var _autoRetries = 0;
  var _disposed = false;

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }

  @override
  void initState() {
    super.initState();
    _future = _loadFuture();
  }

  @override
  void didUpdateWidget(covariant CachedAssetThumbnail oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.asset.id != widget.asset.id ||
        oldWidget.columns != widget.columns) {
      _future = _loadFuture();
    }
  }

  Future<ThumbnailLoadResult> _loadFuture({bool forceRefresh = false}) {
    final size = thumbnailSizeForColumns(widget.columns);
    return ThumbnailCacheService.instance.loadThumbnail(
      widget.asset,
      size,
      priority: ThumbnailPriority.high,
      isStale: () => _disposed,
      forceRefresh: forceRefresh,
    );
  }

  void _retry() {
    setState(() => _future = _loadFuture(forceRefresh: true));
  }

  /// Silent auto-retry so a transient native failure never leaves a blank tile.
  void _autoRetry() {
    if (_autoRetries >= 2) return;
    _autoRetries++;
    Future<void>.delayed(Duration(milliseconds: 600 * _autoRetries), () {
      if (mounted) _retry();
    });
  }

  @override
  Widget build(BuildContext context) {
    final size = MediaQuery.sizeOf(context);
    final dpr = MediaQuery.devicePixelRatioOf(context);
    final cacheWidth = decodeCacheWidthForTile(size.width, widget.columns, dpr);
    final thumbSize = thumbnailSizeForColumns(widget.columns);
    final syncBytes = ThumbnailCacheService.instance.memoryOrDiskGetSync(
      widget.asset.id,
      thumbSize,
    );

    return RepaintBoundary(
      child: AspectRatio(
        aspectRatio: 1,
        // Shadow sits outside the clip so light images show their edges.
        child: DecoratedBox(
          decoration: ShapeDecoration(
            shape: RoundedSuperellipseBorder(
              borderRadius: BorderRadius.circular(AppTheme.tileRadius),
            ),
            shadows: const [
              BoxShadow(
                color: Color(0x26000000),
                blurRadius: 4,
                offset: Offset(0, 1),
              ),
            ],
          ),
          child: ClipRSuperellipse(
            borderRadius: BorderRadius.circular(AppTheme.tileRadius),
            child: syncBytes != null && syncBytes.isNotEmpty
                ? Stack(
                    fit: StackFit.expand,
                    children: [
                      Image.memory(
                        syncBytes,
                        fit: BoxFit.cover,
                        width: double.infinity,
                        height: double.infinity,
                        gaplessPlayback: true,
                        cacheWidth: cacheWidth,
                      ),
                      if (widget.isVideo)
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
                  )
                : FutureBuilder<ThumbnailLoadResult>(
                    future: _future,
                    builder: (context, snapshot) {
                      return Stack(
                        fit: StackFit.expand,
                        children: [
                          _buildImageArea(context, snapshot, cacheWidth),
                          if (widget.isVideo)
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
                      );
                    },
                  ),
          ),
        ),
      ),
    );
  }

  Widget _buildImageArea(
    BuildContext context,
    AsyncSnapshot<ThumbnailLoadResult> snapshot,
    int cacheWidth,
  ) {
    if (snapshot.connectionState != ConnectionState.done) {
      // Static placeholder: 30+ animated shimmers were janking the grid.
      return ColoredBox(
        color: Theme.of(context).colorScheme.surfaceContainerHighest,
      );
    }

    final result = snapshot.data;
    if (result?.status == ThumbnailLoadStatus.success &&
        result!.bytes != null &&
        result.bytes!.isNotEmpty) {
      return Image.memory(
        result.bytes!,
        fit: BoxFit.cover,
        width: double.infinity,
        height: double.infinity,
        gaplessPlayback: true,
        cacheWidth: cacheWidth,
      );
    }

    if (result?.status == ThumbnailLoadStatus.unavailable) {
      return ColoredBox(
        color: Theme.of(context).colorScheme.surfaceContainerHighest,
        child: HugeIcon(
          icon: HugeIcons.strokeRoundedCloudOff,
          size: 22,
          color: Theme.of(
            context,
          ).colorScheme.onSurface.withValues(alpha: 0.45),
        ),
      );
    }

    if (result?.status == ThumbnailLoadStatus.retryable) _autoRetry();
    return GestureDetector(
      onTap: _retry,
      child: ColoredBox(
        color: Theme.of(context).colorScheme.surfaceContainerHighest,
        child: HugeIcon(
          icon: HugeIcons.strokeRoundedRefresh,
          size: 22,
          color: Theme.of(
            context,
          ).colorScheme.onSurface.withValues(alpha: 0.45),
        ),
      ),
    );
  }
}
