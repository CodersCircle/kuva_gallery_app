import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import '../../domain/models/album_model.dart';
import '../../domain/models/media_asset.dart';

/// Lightweight cached album entry for instant cold-start rendering.
class CachedAlbumEntry {
  const CachedAlbumEntry({
    required this.id,
    required this.name,
    required this.assetCount,
    this.lastModifiedMs,
  });

  final String id;
  final String name;
  final int assetCount;
  final int? lastModifiedMs;

  Map<String, dynamic> toJson() => {
    'id': id,
    'name': name,
    'count': assetCount,
    if (lastModifiedMs != null) 'mod': lastModifiedMs,
  };

  factory CachedAlbumEntry.fromJson(Map<String, dynamic> json) {
    return CachedAlbumEntry(
      id: json['id'] as String? ?? '',
      name: json['name'] as String? ?? '',
      assetCount: (json['count'] as num?)?.toInt() ?? 0,
      lastModifiedMs: (json['mod'] as num?)?.toInt(),
    );
  }
}

/// Lightweight cached media entry (first page of an album) for instant grid display.
class CachedMediaEntry {
  const CachedMediaEntry({required this.id, required this.isVideo});

  final String id;
  final bool isVideo;

  Map<String, dynamic> toJson() => {'id': id, 'v': isVideo};

  factory CachedMediaEntry.fromJson(Map<String, dynamic> json) {
    return CachedMediaEntry(
      id: json['id'] as String? ?? '',
      isVideo: json['v'] as bool? ?? false,
    );
  }
}

/// Persists the gallery index (albums, sort order, first-page asset IDs) as a
/// small JSON file so cold start renders the real grid immediately with zero shimmer.
class GalleryIndexCache {
  GalleryIndexCache._();
  static final GalleryIndexCache instance = GalleryIndexCache._();

  static const _fileName = 'gallery_index_cache.json';
  static const _maxAssetsPerAlbum = 80;

  File? _file;
  List<CachedAlbumEntry> _albums = const [];
  int _sortModeIndex = 0;
  final Map<String, List<CachedMediaEntry>> _albumAssets = {};
  var _loaded = false;

  bool get hasCachedAlbums => _albums.isNotEmpty;
  List<CachedAlbumEntry> get cachedAlbums => _albums;
  int get cachedSortModeIndex => _sortModeIndex;

  List<CachedMediaEntry> getCachedAssets(String albumId) =>
      _albumAssets[albumId] ?? const [];

  Future<File> _cacheFile() async {
    final existing = _file;
    if (existing != null) return existing;
    final dir = await getApplicationDocumentsDirectory();
    return _file = File(p.join(dir.path, _fileName));
  }

  /// Loads the cached gallery index from disk before `runApp`.
  Future<void> loadFromDisk() async {
    if (_loaded) return;
    _loaded = true;
    try {
      final file = await _cacheFile();
      if (!await file.exists()) return;
      final raw = await file.readAsString();
      if (raw.isEmpty) return;
      final map = jsonDecode(raw) as Map<String, dynamic>;
      _sortModeIndex = (map['sort'] as num?)?.toInt() ?? 0;
      final rawAlbums = map['albums'] as List<dynamic>? ?? const [];
      _albums = rawAlbums
          .whereType<Map<String, dynamic>>()
          .map(CachedAlbumEntry.fromJson)
          .where((a) => a.id.isNotEmpty)
          .toList();
      final rawAssets = map['assets'] as Map<String, dynamic>? ?? const {};
      _albumAssets.clear();
      for (final entry in rawAssets.entries) {
        final list = (entry.value as List<dynamic>? ?? const [])
            .whereType<Map<String, dynamic>>()
            .map(CachedMediaEntry.fromJson)
            .where((m) => m.id.isNotEmpty)
            .toList();
        if (list.isNotEmpty) {
          _albumAssets[entry.key] = list;
        }
      }
    } catch (e) {
      debugPrint('GalleryIndexCache load failed: $e');
    }
  }

  Future<void> saveAlbums(List<AlbumModel> albums, int sortModeIndex) async {
    _sortModeIndex = sortModeIndex;
    _albums = albums
        .map(
          (a) => CachedAlbumEntry(
            id: a.id,
            name: a.name,
            assetCount: a.assetCount,
            lastModifiedMs: a.lastModified?.millisecondsSinceEpoch,
          ),
        )
        .toList();
    await _persist();
  }

  Future<void> saveAlbumAssets(String albumId, List<MediaAsset> items) async {
    _albumAssets[albumId] = items
        .take(_maxAssetsPerAlbum)
        .map((m) => CachedMediaEntry(id: m.id, isVideo: m.isVideo))
        .toList();
    await _persist();
  }

  Future<void> _persist() async {
    try {
      final file = await _cacheFile();
      final payload = jsonEncode({
        'sort': _sortModeIndex,
        'albums': _albums.map((a) => a.toJson()).toList(),
        'assets': _albumAssets.map(
          (k, v) => MapEntry(k, v.map((m) => m.toJson()).toList()),
        ),
      });
      await file.writeAsString(payload, flush: true);
    } catch (e) {
      debugPrint('GalleryIndexCache save failed: $e');
    }
  }
}

