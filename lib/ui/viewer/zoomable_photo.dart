import 'package:flutter/material.dart';
import 'package:hugeicons/hugeicons.dart';
import 'package:photo_manager/photo_manager.dart' show ThumbnailSize;
import 'package:photo_manager_image_provider/photo_manager_image_provider.dart';

import '../../core/services/thumbnail_cache_service.dart';
import '../../domain/models/media_asset.dart';

/// Reliable pinch-to-zoom & focal-point double-tap photo viewer.
///
/// Key guarantees:
/// - Single persistent [TransformationController] (never recreated on rebuild).
/// - [InteractiveViewer] zooms around the exact pinch focal point.
/// - Double-tap animates smoothly to 2.5x at the exact tapped point and back to 1x.
/// - [panEnabled] is true only when zoomed in so 1x swipes always go to PageView.
/// - Zoom is active immediately (even while a 4K image is still decoding).
class ZoomablePhoto extends StatefulWidget {
  const ZoomablePhoto({
    super.key,
    required this.asset,
    required this.onZoomChanged,
  });

  final MediaAsset asset;
  final ValueChanged<bool> onZoomChanged;

  @override
  State<ZoomablePhoto> createState() => _ZoomablePhotoState();
}

class _ZoomablePhotoState extends State<ZoomablePhoto>
    with SingleTickerProviderStateMixin {
  static const _viewSize = ThumbnailSize(2048, 2048);
  static const _doubleTapScale = 2.5;
  static const _minScale = 1.0;
  static const _maxScale = 5.0;
  static const _zoomThreshold = 1.02;

  late final TransformationController _controller;
  late final AnimationController _animController;
  Animation<Matrix4>? _matrixAnim;
  late ImageProvider _imageProvider;

  TapDownDetails? _doubleTapDetails;
  var _isZoomed = false;
  Size _viewportSize = Size.zero;

  @override
  void initState() {
    super.initState();
    _controller = TransformationController();
    _controller.addListener(_onTransformChanged);
    _animController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 220),
    )..addListener(() {
        if (_matrixAnim != null) {
          _controller.value = _matrixAnim!.value;
        }
      });
    _imageProvider = _buildProvider(widget.asset);
  }

  @override
  void didUpdateWidget(covariant ZoomablePhoto oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.asset.id != widget.asset.id) {
      _animController.stop();
      _controller.value = Matrix4.identity();
      _imageProvider = _buildProvider(widget.asset);
      _updateZoomed(false);
    }
  }

  ImageProvider _buildProvider(MediaAsset asset) {
    return AssetEntityImageProvider(
      asset.entity,
      isOriginal: false,
      thumbnailSize: _viewSize,
    );
  }

  void _onTransformChanged() {
    final scale = _controller.value.getMaxScaleOnAxis();
    _updateZoomed(scale > _zoomThreshold);
  }

  void _updateZoomed(bool zoomed) {
    if (_isZoomed == zoomed) return;
    _isZoomed = zoomed;
    widget.onZoomChanged(zoomed);
    if (mounted) setState(() {});
  }

  void _handleDoubleTap() {
    _animController.stop();
    final currentScale = _controller.value.getMaxScaleOnAxis();
    final Matrix4 target;

    if (currentScale > 1.05) {
      target = Matrix4.identity();
    } else {
      final pos =
          _doubleTapDetails?.localPosition ??
          Offset(_viewportSize.width / 2, _viewportSize.height / 2);
      const s = _doubleTapScale;
      var tx = pos.dx * (1 - s);
      var ty = pos.dy * (1 - s);
      if (_viewportSize.width > 0 && _viewportSize.height > 0) {
        tx = tx.clamp(_viewportSize.width * (1 - s), 0.0);
        ty = ty.clamp(_viewportSize.height * (1 - s), 0.0);
      }
      target = Matrix4.diagonal3Values(s, s, 1)..setTranslationRaw(tx, ty, 0);
    }

    _matrixAnim = Matrix4Tween(
      begin: _controller.value.clone(),
      end: target,
    ).animate(
      CurvedAnimation(parent: _animController, curve: Curves.easeOutCubic),
    );
    _animController.forward(from: 0);
  }

  @override
  void dispose() {
    _animController.dispose();
    _controller.removeListener(_onTransformChanged);
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final thumbBytes = ThumbnailCacheService.instance.memoryOrDiskGetSync(
      widget.asset.id,
      thumbnailSizeForColumns(4),
    );

    return LayoutBuilder(
      builder: (context, constraints) {
        _viewportSize = constraints.biggest;
        return GestureDetector(
          behavior: HitTestBehavior.opaque,
          onDoubleTapDown: (details) => _doubleTapDetails = details,
          onDoubleTap: _handleDoubleTap,
          child: InteractiveViewer(
            transformationController: _controller,
            minScale: _minScale,
            maxScale: _maxScale,
            panEnabled: _isZoomed,
            scaleEnabled: true,
            clipBehavior: Clip.none,
            onInteractionStart: (_) => _animController.stop(),
            child: SizedBox(
              width: constraints.maxWidth,
              height: constraints.maxHeight,
              child: Image(
                image: _imageProvider,
                fit: BoxFit.contain,
                gaplessPlayback: true,
                frameBuilder: (context, child, frame, wasSynchronouslyLoaded) {
                  if (wasSynchronouslyLoaded || frame != null) return child;
                  if (thumbBytes != null && thumbBytes.isNotEmpty) {
                    return Image.memory(
                      thumbBytes,
                      fit: BoxFit.contain,
                      gaplessPlayback: true,
                    );
                  }
                  return const Center(child: CircularProgressIndicator());
                },
                errorBuilder: (_, __, ___) => const Center(
                  child: HugeIcon(
                    icon: HugeIcons.strokeRoundedImage01,
                    color: Colors.white54,
                    size: 40,
                  ),
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}
