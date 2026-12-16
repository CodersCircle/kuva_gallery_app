import 'dart:io';

import 'package:flutter/material.dart';
import 'package:media_kit/media_kit.dart';
import 'package:media_kit_video/media_kit_video.dart';
import 'package:photo_view/photo_view.dart';

/// Shows one image/video handed to us by another app.
class ExternalViewScreen extends StatefulWidget {
  const ExternalViewScreen({super.key, required this.path, required this.mime});

  final String path;
  final String mime;

  @override
  State<ExternalViewScreen> createState() => _ExternalViewScreenState();
}

class _ExternalViewScreenState extends State<ExternalViewScreen> {
  Player? _player;
  VideoController? _controller;

  @override
  void initState() {
    super.initState();
    if (widget.mime.startsWith('video/')) {
      _player = Player()..open(Media(Uri.file(widget.path).toString()));
      _controller = VideoController(_player!);
    }
  }

  @override
  void dispose() {
    _player?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.black,
      appBar: AppBar(
        backgroundColor: Colors.black,
        foregroundColor: Colors.white,
      ),
      body: _controller != null
          ? Video(controller: _controller!)
          // Each open reuses the same cache path, so skip the image cache.
          : PhotoView(
              imageProvider: MemoryImage(File(widget.path).readAsBytesSync()),
              minScale: PhotoViewComputedScale.contained,
            ),
    );
  }
}
