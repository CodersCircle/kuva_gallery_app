import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:hugeicons/hugeicons.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:photo_manager/photo_manager.dart' show ThumbnailSize;
import 'package:photo_manager_image_provider/photo_manager_image_provider.dart';

import '../../core/services/share_service.dart';
import '../../domain/models/media_asset.dart';
import '../../providers/app_providers.dart';
import '../widgets/delete_to_bin.dart';
import 'image_edit.dart';
import 'pro_video_player.dart';
import 'zoomable_photo.dart';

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
  var _videoControlsVisible = true;
  var _isPhotoZoomed = false;
  var _pointerCount = 0;
  // A copy: deleting here must not mutate the caller's list.
  late final _assets = [...widget.assets];

  @override
  void initState() {
    super.initState();
    _currentIndex = widget.initialIndex;
    SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
    SystemChrome.setSystemUIOverlayStyle(
      const SystemUiOverlayStyle(
        statusBarColor: Colors.transparent,
        systemNavigationBarColor: Colors.transparent,
        systemNavigationBarContrastEnforced: false,
      ),
    );
    _pageController = PageController(initialPage: widget.initialIndex);
    WidgetsBinding.instance.addPostFrameCallback((_) => _precacheNeighbors());
  }

  static const _viewSize = ThumbnailSize(2048, 2048);

  ImageProvider _providerFor(MediaAsset a) => AssetEntityImageProvider(
    a.entity,
    isOriginal: false,
    thumbnailSize: _viewSize,
  );

  void _precacheNeighbors() {
    if (!mounted) return;
    for (final i in [_currentIndex - 1, _currentIndex, _currentIndex + 1]) {
      if (i < 0 || i >= _assets.length) continue;
      final a = _assets[i];
      if (a.isVideo) continue;
      precacheImage(_providerFor(a), context).catchError((_) {});
    }
  }

  @override
  void dispose() {
    SystemChrome.setEnabledSystemUIMode(
      SystemUiMode.manual,
      overlays: SystemUiOverlay.values,
    );
    _pageController.dispose();
    super.dispose();
  }

  void _onVideoEnded() {
    final autoPlay = ref.read(autoPlayNextVideoProvider);
    if (!autoPlay) return;

    for (var i = _currentIndex + 1; i < _assets.length; i++) {
      if (_assets[i].isVideo) {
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
    final asset = _assets[_currentIndex];
    await ShareService.instance.shareAssets([asset.entity], context: context);
  }

  Future<void> _deleteCurrent() async {
    final asset = _assets[_currentIndex];
    final moved = await deleteToBin(context, [asset.entity]);
    if (moved.isEmpty || !mounted) return;
    ref.invalidate(albumsProvider);
    if (_assets.length == 1) {
      Navigator.of(context).pop();
      return;
    }
    setState(() {
      _assets.removeWhere((a) => a.id == asset.id);
      _currentIndex = _currentIndex.clamp(0, _assets.length - 1);
    });
    _pageController.jumpToPage(_currentIndex);
  }

  @override
  Widget build(BuildContext context) {
    final current = _assets[_currentIndex];
    final isLandscape =
        MediaQuery.orientationOf(context) == Orientation.landscape;
    final showTopBar = !current.isVideo || _videoControlsVisible;
    final hideVideoActionIcons = current.isVideo && isLandscape;

    final lockPageScroll = _isPhotoZoomed || _pointerCount >= 2;

    return Scaffold(
      backgroundColor: Colors.black,
      extendBody: true,
      body: Listener(
        onPointerDown: (_) {
          if (++_pointerCount >= 2 && mounted) setState(() {});
        },
        onPointerUp: (_) {
          _pointerCount = (_pointerCount - 1).clamp(0, 10);
          if (_pointerCount < 2 && mounted) setState(() {});
        },
        onPointerCancel: (_) {
          _pointerCount = (_pointerCount - 1).clamp(0, 10);
          if (_pointerCount < 2 && mounted) setState(() {});
        },
        child: Stack(
          fit: StackFit.expand,
          children: [
            PageView.builder(
              controller: _pageController,
              physics: lockPageScroll
                  ? const NeverScrollableScrollPhysics()
                  : const PageScrollPhysics(),
              itemCount: _assets.length,
              onPageChanged: (i) {
                setState(() {
                  _currentIndex = i;
                  _videoControlsVisible = true;
                  _isPhotoZoomed = false;
                });
                _precacheNeighbors();
              },
              itemBuilder: (context, index) {
                final asset = _assets[index];
                if (asset.isVideo) {
                  return ProVideoPlayer(
                    key: ValueKey(asset.id),
                    asset: asset,
                    isActive: index == _currentIndex,
                    onVideoEnded: index == _currentIndex ? _onVideoEnded : null,
                    onControlsVisibilityChanged: index == _currentIndex
                        ? (visible) {
                            if (_videoControlsVisible != visible && mounted) {
                              setState(() => _videoControlsVisible = visible);
                            }
                          }
                        : null,
                  );
                }
                return ZoomablePhoto(
                  key: ValueKey(asset.id),
                  asset: asset,
                  onZoomChanged: (zoomed) {
                    if (index == _currentIndex &&
                        _isPhotoZoomed != zoomed &&
                        mounted) {
                      setState(() => _isPhotoZoomed = zoomed);
                    }
                  },
                );
              },
            ),
          Positioned(
            top: MediaQuery.paddingOf(context).top + 8,
            left: 12,
            right: 12,
            child: IgnorePointer(
              ignoring: !showTopBar,
              child: AnimatedOpacity(
                opacity: showTopBar ? 1 : 0,
                duration: const Duration(milliseconds: 200),
                child: Row(
                  children: [
                    _GlassButton(
                      icon: HugeIcons.strokeRoundedArrowLeft01,
                      onTap: () => Navigator.of(context).maybePop(),
                    ),
                    const Spacer(),
                    if (!hideVideoActionIcons) ...[
                      _GlassButton(
                        icon: HugeIcons.strokeRoundedDelete02,
                        onTap: _deleteCurrent,
                      ),
                      const SizedBox(width: 10),
                      if (!current.isVideo) ...[
                        _GlassButton(
                          icon: HugeIcons.strokeRoundedBackground,
                          onTap: () => removeBackground(
                            context,
                            current.entity,
                          ),
                        ),
                        const SizedBox(width: 10),
                        _GlassButton(
                          icon: HugeIcons.strokeRoundedImageCrop,
                          onTap: () => editImage(context, current.entity),
                        ),
                        const SizedBox(width: 10),
                      ],
                      _GlassButton(
                        icon: HugeIcons.strokeRoundedShare08,
                        onTap: _shareCurrent,
                      ),
                    ],
                  ],
                ),
              ),
            ),
            ),
          ],
        ),
      ),
    );
  }
}

class _GlassButton extends StatelessWidget {
  const _GlassButton({required this.icon, required this.onTap});

  final List<List<dynamic>> icon;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Colors.black54,
      shape: const RoundedSuperellipseBorder(
        borderRadius: BorderRadius.all(Radius.circular(14)),
      ),
      child: InkWell(
        customBorder: const RoundedSuperellipseBorder(
          borderRadius: BorderRadius.all(Radius.circular(14)),
        ),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(10),
          child: HugeIcon(icon: icon, color: Colors.white, size: 22),
        ),
      ),
    );
  }
}
