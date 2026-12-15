import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:photo_manager/photo_manager.dart' show ThumbnailSize;
import 'package:photo_manager_image_provider/photo_manager_image_provider.dart';
import 'package:photo_view/photo_view.dart';

import '../../core/services/share_service.dart';
import '../../core/services/thumbnail_cache_service.dart';
import '../../domain/models/media_asset.dart';
import '../../providers/app_providers.dart';
import 'pro_video_player.dart';

/// Full-screen photo/video viewer — PageView so video controls receive touches.
class MediaViewerScreen extends ConsumerStatefulWidget {
  const MediaViewerScreen({
    super.key,
    required this.assets,
    this.initialIndex = 0,
  });

  final List<MediaAsset> assets;
  final int initialIndex;

  @override
  ConsumerState<MediaViewerScreen> createState() => _MediaViewerScreenState();
}

class _MediaViewerScreenState extends ConsumerState<MediaViewerScreen> {
  late final PageController _pageController;
  late int _currentIndex;

  @override
  void initState() {
    super.initState();
    _currentIndex = widget.initialIndex;
    _pageController = PageController(initialPage: widget.initialIndex);
    WidgetsBinding.instance.addPostFrameCallback((_) => _precacheNeighbors());
  }

  static const _viewSize = ThumbnailSize(1600, 1600);

  ImageProvider _providerFor(MediaAsset a) => AssetEntityImageProvider(
        a.entity,
        isOriginal: false,
        thumbnailSize: _viewSize,
      );

  void _precacheNeighbors() {
    if (!mounted) return;
    for (final i in [_currentIndex - 1, _currentIndex, _currentIndex + 1]) {
      if (i < 0 || i >= widget.assets.length) continue;
      final a = widget.assets[i];
      if (a.isVideo) continue;
      precacheImage(_providerFor(a), context).catchError((_) {});
    }
  }

  @override
  void dispose() {
    _pageController.dispose();
    super.dispose();
  }

  void _onVideoEnded() {
    final autoPlay = ref.read(autoPlayNextVideoProvider);
    if (!autoPlay) return;

    for (var i = _currentIndex + 1; i < widget.assets.length; i++) {
      if (widget.assets[i].isVideo) {
        _pageController.animateToPage(
          i,
          duration: const Duration(milliseconds: 300),
          curve: Curves.easeOut,
        );
        return;
      }
    }
  }

  Future<void> _shareCurrent() async {
    final asset = widget.assets[_currentIndex];
    await ShareService.instance.shareAssets(
      [asset.entity],
      context: context,
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.black,
      appBar: AppBar(
        backgroundColor: Colors.black54,
        foregroundColor: Colors.white,
        title: Text('${_currentIndex + 1} / ${widget.assets.length}'),
        actions: [
          IconButton(
            icon: const Icon(Icons.share_outlined),
            tooltip: 'Share',
            onPressed: _shareCurrent,
          ),
        ],
      ),
      body: PageView.builder(
        controller: _pageController,
        itemCount: widget.assets.length,
        onPageChanged: (i) {
          setState(() => _currentIndex = i);
          _precacheNeighbors();
        },
        itemBuilder: (context, index) {
          final asset = widget.assets[index];
          if (asset.isVideo) {
            return ProVideoPlayer(
              key: ValueKey(asset.id),
              asset: asset,
              onVideoEnded:
                  index == _currentIndex ? _onVideoEnded : null,
            );
          }
          return PhotoView(
            imageProvider: _providerFor(asset),
            loadingBuilder: (context, event) {
              final thumb = ThumbnailCacheService.instance.memoryGet(
                asset.id,
                thumbnailSizeForColumns(4),
              );
              if (thumb == null) {
                return const Center(child: CircularProgressIndicator());
              }
              return Center(child: Image.memory(thumb, fit: BoxFit.contain));
            },
            initialScale: PhotoViewComputedScale.contained,
            minScale: PhotoViewComputedScale.contained * 0.5,
            maxScale: PhotoViewComputedScale.covered * 3,
            backgroundDecoration: const BoxDecoration(color: Colors.black),
          );
        },
      ),
    );
  }
}
