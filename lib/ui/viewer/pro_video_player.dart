import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_volume_controller/flutter_volume_controller.dart';
import 'package:hugeicons/hugeicons.dart';
import 'package:media_kit/media_kit.dart';
import 'package:media_kit_video/media_kit_video.dart';
import 'package:screen_brightness/screen_brightness.dart';

import '../../core/services/video_proxy_service.dart';
import '../../domain/models/media_asset.dart';

/// Fullscreen video with media_kit decode, interactive seek slider,
/// single-active-player audio guard, and swipe/tap gestures.
class ProVideoPlayer extends StatefulWidget {
  const ProVideoPlayer({
    super.key,
    required this.asset,
    this.isActive = true,
    this.onVideoEnded,
    this.onControlsVisibilityChanged,
  });

  final MediaAsset asset;
  final bool isActive;
  final VoidCallback? onVideoEnded;
  final ValueChanged<bool>? onControlsVisibilityChanged;

  @override
  State<ProVideoPlayer> createState() => _ProVideoPlayerState();
}

class _ProVideoPlayerState extends State<ProVideoPlayer> {
  /// Tracks live video players so no off-screen clip can ever keep playing audio.
  static final Set<_ProVideoPlayerState> _activePlayers = {};

  static void _pauseAllExcept(_ProVideoPlayerState? keep) {
    for (final state in _activePlayers.toList()) {
      if (state != keep) {
        state._pauseImmediately();
      }
    }
  }

  Player? _player;
  VideoController? _videoController;
  StreamSubscription<bool>? _completedSub;
  StreamSubscription<Duration>? _positionSub;
  StreamSubscription<Duration>? _durationSub;
  StreamSubscription<bool>? _playingSub;

  Timer? _hideControlsTimer;
  Timer? _overlayTimer;

  var _disposed = false;
  var _initializing = false;
  var _error = false;
  var _endedFired = false;
  var _showControls = true;
  var _isPlaying = false;
  var _isDragging = false;
  var _position = Duration.zero;
  var _duration = Duration.zero;
  var _dragPosition = Duration.zero;
  var _gestureOverlay = '';
  double _brightness = 0.5;
  double _volume = 0.5;
  Offset? _dragOrigin;
  var _rotated = false;

  /// Rotates this app only; the device's rotation setting is untouched.
  void _toggleRotation() {
    setState(() {
      _rotated = !_rotated;
      if (_rotated) _showControls = false;
    });
    widget.onControlsVisibilityChanged?.call(_showControls);
    if (_rotated) {
      SystemChrome.setEnabledSystemUIMode(SystemUiMode.immersiveSticky);
      SystemChrome.setPreferredOrientations([
        DeviceOrientation.landscapeLeft,
        DeviceOrientation.landscapeRight,
      ]);
    } else {
      SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
      SystemChrome.setPreferredOrientations([DeviceOrientation.portraitUp]);
    }
  }

  @override
  void initState() {
    super.initState();
    _activePlayers.add(this);
    if (widget.isActive) {
      _pauseAllExcept(this);
      _init();
    }
  }

  @override
  void didUpdateWidget(covariant ProVideoPlayer oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.isActive != oldWidget.isActive) {
      if (widget.isActive) {
        _endedFired = false;
        _pauseAllExcept(this);
        if (_player == null && !_initializing) {
          _init();
        } else if (_player != null) {
          _player!.play();
          _scheduleControlsHide();
        }
      } else {
        _pauseImmediately();
      }
    }
  }

  void _pauseImmediately() {
    _endedFired = false;
    _hideControlsTimer?.cancel();
    _player?.pause();
  }

  Future<void> _init() async {
    if (_initializing || _disposed) return;
    _initializing = true;
    try {
      final file = await widget.asset.entity.file;
      if (_disposed || !mounted) return;
      if (file == null || !await file.exists()) {
        if (mounted) setState(() => _error = true);
        return;
      }

      final playbackFile = await VideoProxyService.instance.resolvePlaybackFile(
        widget.asset.entity,
        file,
      );
      if (_disposed || !mounted) return;

      final player = Player();
      final controller = VideoController(player);

      if (_disposed || !mounted) {
        await player.stop();
        await player.dispose();
        return;
      }

      _player = player;
      _videoController = controller;

      _positionSub = player.stream.position.listen((pos) {
        if (!_disposed && mounted && !_isDragging) {
          setState(() => _position = pos);
        }
      });
      _durationSub = player.stream.duration.listen((dur) {
        if (!_disposed && mounted) {
          setState(() => _duration = dur);
        }
      });
      _playingSub = player.stream.playing.listen((playing) {
        if (!_disposed && mounted) {
          setState(() => _isPlaying = playing);
        }
      });
      _completedSub = player.stream.completed.listen((completed) {
        if (completed && !_endedFired && widget.isActive && !_disposed) {
          _endedFired = true;
          widget.onVideoEnded?.call();
        }
      });

      final shouldPlay = widget.isActive && !_disposed && mounted;
      if (shouldPlay) _pauseAllExcept(this);

      await _openMedia(player, playbackFile, play: shouldPlay);

      if (_disposed || !mounted) {
        await player.stop();
        await player.dispose();
        _player = null;
        _videoController = null;
        return;
      }

      // If page was swiped away while open() was awaiting, immediately pause.
      if (!widget.isActive) {
        await player.pause();
      }

      try {
        _brightness = await ScreenBrightness.instance.application;
        _volume = await FlutterVolumeController.getVolume() ?? 0.5;
      } catch (_) {}

      if (!_disposed && mounted) {
        setState(() {});
        _scheduleControlsHide();
      }
    } catch (e) {
      debugPrint('ProVideoPlayer init failed: $e');
      if (!_disposed && mounted) setState(() => _error = true);
    } finally {
      _initializing = false;
    }
  }

  Future<void> _openMedia(Player player, File file, {required bool play}) async {
    final uri = Uri.file(file.path).toString();
    await player.open(Media(uri), play: play);
  }

  void _toggleControls() {
    setState(() => _showControls = !_showControls);
    widget.onControlsVisibilityChanged?.call(_showControls);
    if (_showControls) {
      _scheduleControlsHide();
    } else {
      _hideControlsTimer?.cancel();
    }
  }

  void _scheduleControlsHide() {
    _hideControlsTimer?.cancel();
    _hideControlsTimer = Timer(const Duration(seconds: 4), () {
      if (!_disposed && mounted && _isPlaying && !_isDragging) {
        setState(() => _showControls = false);
        widget.onControlsVisibilityChanged?.call(false);
      }
    });
  }

  void _togglePlayPause() {
    final player = _player;
    if (player == null) return;
    if (_isPlaying) {
      player.pause();
      _hideControlsTimer?.cancel();
    } else {
      _pauseAllExcept(this);
      if (_duration > Duration.zero && _position >= _duration) {
        player.seek(Duration.zero);
        _endedFired = false;
      }
      player.play();
      _scheduleControlsHide();
    }
  }

  void _seekRelative(Duration delta) {
    final player = _player;
    if (player == null) return;
    final pos = player.state.position + delta;
    final max = player.state.duration;
    final clamped = pos < Duration.zero
        ? Duration.zero
        : (max > Duration.zero && pos > max)
        ? max
        : pos;
    player.seek(clamped);
    _showOverlay(delta.isNegative ? '-10s' : '+10s');
  }

  void _showOverlay(String text) {
    _overlayTimer?.cancel();
    setState(() => _gestureOverlay = text);
    _overlayTimer = Timer(const Duration(milliseconds: 700), () {
      if (!_disposed && mounted) setState(() => _gestureOverlay = '');
    });
  }

  String _formatDuration(Duration d) {
    final totalSeconds = d.inSeconds.clamp(0, 86400 * 10);
    final hours = totalSeconds ~/ 3600;
    final minutes = (totalSeconds % 3600) ~/ 60;
    final seconds = totalSeconds % 60;
    final mm = minutes.toString().padLeft(2, '0');
    final ss = seconds.toString().padLeft(2, '0');
    if (hours > 0) return '$hours:$mm:$ss';
    return '$mm:$ss';
  }

  @override
  void dispose() {
    _disposed = true;
    _activePlayers.remove(this);
    _hideControlsTimer?.cancel();
    _overlayTimer?.cancel();
    _completedSub?.cancel();
    _positionSub?.cancel();
    _durationSub?.cancel();
    _playingSub?.cancel();

    final player = _player;
    _player = null;
    _videoController = null;
    if (player != null) {
      unawaited(player.stop().then((_) => player.dispose()));
    }

    if (_rotated) SystemChrome.setPreferredOrientations([]);
    SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
    SystemChrome.setPreferredOrientations([DeviceOrientation.portraitUp]);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (_error) {
      return const Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            HugeIcon(
              icon: HugeIcons.strokeRoundedVideoOff,
              color: Colors.white54,
              size: 48,
            ),
            SizedBox(height: 8),
            Text('Video unavailable', style: TextStyle(color: Colors.white54)),
          ],
        ),
      );
    }

    if (_videoController == null || _player == null) {
      return const ColoredBox(
        color: Colors.black,
        child: Center(child: CircularProgressIndicator(color: Colors.white)),
      );
    }

    final maxMs = _duration.inMilliseconds > 0
        ? _duration.inMilliseconds.toDouble()
        : 1.0;
    final currentPos = _isDragging ? _dragPosition : _position;
    final valueMs = currentPos.inMilliseconds.toDouble().clamp(0.0, maxMs);
    final isLandscape =
        MediaQuery.orientationOf(context) == Orientation.landscape;

    return ColoredBox(
      color: Colors.black,
      child: Stack(
        fit: StackFit.expand,
        children: [
          GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: _toggleControls,
            child: SafeArea(
              // In portrait, keep every pixel of vertical clips strictly inside
              // the visible area (never clipped by status bar or bottom nav bar).
              // In landscape, go full edge-to-edge immersive for movies.
              left: !isLandscape,
              top: !isLandscape,
              right: !isLandscape,
              bottom: !isLandscape,
              child: LayoutBuilder(
                builder: (context, constraints) => Center(
                  child: Video(
                    controller: _videoController!,
                    width: constraints.maxWidth,
                    height: constraints.maxHeight,
                    fit: BoxFit.contain,
                    controls: NoVideoControls,
                    fill: Colors.black,
                  ),
                ),
              ),
            ),
          ),
          // Side gesture zones (double-tap ±10s, vertical drag volume/brightness).
          Positioned(
            top: MediaQuery.paddingOf(context).top + 60,
            left: 0,
            right: 0,
            bottom: 120,
            child: Row(
              children: [
                Expanded(child: _buildSideZone(isLeft: true)),
                Expanded(
                  flex: 2,
                  child: GestureDetector(
                    behavior: HitTestBehavior.translucent,
                    onTap: _toggleControls,
                    child: const SizedBox.expand(),
                  ),
                ),
                Expanded(child: _buildSideZone(isLeft: false)),
              ],
            ),
          ),
          // Center play/pause button when controls are visible.
          if (_showControls)
            Center(
              child: Material(
                color: Colors.black54,
                shape: const CircleBorder(),
                child: InkWell(
                  customBorder: const CircleBorder(),
                  onTap: _togglePlayPause,
                  child: Padding(
                    padding: const EdgeInsets.all(16),
                    child: HugeIcon(
                      icon: _isPlaying
                          ? HugeIcons.strokeRoundedPause
                          : HugeIcons.strokeRoundedPlay,
                      color: Colors.white,
                      size: 36,
                    ),
                  ),
                ),
              ),
            ),
          // Bottom seek slider & timestamps (above system nav bar).
          if (_showControls)
            Positioned(
              left: 0,
              right: 0,
              bottom: 0,
              child: Container(
                decoration: const BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.bottomCenter,
                    end: Alignment.topCenter,
                    colors: [Colors.black87, Colors.transparent],
                  ),
                ),
                child: SafeArea(
                  top: false,
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(12, 16, 12, 8),
                    child: Row(
                      children: [
                        IconButton(
                          onPressed: _togglePlayPause,
                          icon: HugeIcon(
                            icon: _isPlaying
                                ? HugeIcons.strokeRoundedPause
                                : HugeIcons.strokeRoundedPlay,
                            color: Colors.white,
                            size: 22,
                          ),
                        ),
                        Text(
                          _formatDuration(currentPos),
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 12,
                            fontFeatures: [FontFeature.tabularFigures()],
                          ),
                        ),
                        Expanded(
                          child: SliderTheme(
                            data: SliderTheme.of(context).copyWith(
                              trackHeight: 3.5,
                              thumbShape: const RoundSliderThumbShape(
                                enabledThumbRadius: 7,
                              ),
                              overlayShape: const RoundSliderOverlayShape(
                                overlayRadius: 16,
                              ),
                              activeTrackColor: Colors.redAccent,
                              inactiveTrackColor: Colors.white30,
                              thumbColor: Colors.redAccent,
                            ),
                            child: Slider(
                              value: valueMs,
                              min: 0,
                              max: maxMs,
                              onChangeStart: (v) {
                                _hideControlsTimer?.cancel();
                                setState(() {
                                  _isDragging = true;
                                  _dragPosition = Duration(
                                    milliseconds: v.round(),
                                  );
                                });
                              },
                              onChanged: (v) {
                                setState(() {
                                  _dragPosition = Duration(
                                    milliseconds: v.round(),
                                  );
                                });
                              },
                              onChangeEnd: (v) {
                                final target = Duration(
                                  milliseconds: v.round(),
                                );
                                _player?.seek(target);
                                setState(() {
                                  _isDragging = false;
                                  _position = target;
                                });
                                _scheduleControlsHide();
                              },
                            ),
                          ),
                        ),
                        Text(
                          _formatDuration(_duration),
                          style: const TextStyle(
                            color: Colors.white70,
                            fontSize: 12,
                            fontFeatures: [FontFeature.tabularFigures()],
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          if (_showControls &&
              (widget.asset.entity.orientatedSize.width >
                      widget.asset.entity.orientatedSize.height ||
                  _rotated))
            Positioned(
              right: 12,
              top: MediaQuery.paddingOf(context).top + 64,
              child: IconButton.filled(
                style: IconButton.styleFrom(backgroundColor: Colors.black54),
                tooltip: _rotated ? 'Portrait' : 'Landscape',
                onPressed: _toggleRotation,
                icon: const HugeIcon(
                  icon: HugeIcons.strokeRoundedSmartPhoneLandscape,
                  color: Colors.white,
                  size: 22,
                ),
              ),
            ),
          if (_gestureOverlay.isNotEmpty)
            IgnorePointer(
              child: Center(
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 16,
                    vertical: 8,
                  ),
                  decoration: BoxDecoration(
                    color: Colors.black54,
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Text(
                    _gestureOverlay,
                    style: const TextStyle(color: Colors.white, fontSize: 16),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildSideZone({required bool isLeft}) {
    return GestureDetector(
      behavior: HitTestBehavior.translucent,
      onTap: _toggleControls,
      onDoubleTap: () => _seekRelative(Duration(seconds: isLeft ? -10 : 10)),
      onVerticalDragStart: (d) => _dragOrigin = d.localPosition,
      onVerticalDragUpdate: (d) async {
        if (_dragOrigin == null) return;
        final delta = (_dragOrigin!.dy - d.localPosition.dy) / 200;
        _dragOrigin = d.localPosition;
        if (isLeft) {
          _volume = (_volume + delta).clamp(0.0, 1.0);
          try {
            await FlutterVolumeController.setVolume(_volume);
          } catch (_) {}
          _showOverlay('Volume ${(_volume * 100).round()}%');
        } else {
          _brightness = (_brightness + delta).clamp(0.05, 1.0);
          try {
            await ScreenBrightness.instance.setApplicationScreenBrightness(
              _brightness,
            );
          } catch (_) {}
          _showOverlay('Brightness ${(_brightness * 100).round()}%');
        }
      },
      onVerticalDragEnd: (_) => _dragOrigin = null,
      child: const SizedBox.expand(),
    );
  }
}
