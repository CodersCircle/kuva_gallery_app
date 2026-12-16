import 'package:isar/isar.dart';

import '../../core/constants/app_constants.dart';
import '../../core/services/pin_service.dart';
import '../../domain/models/album_model.dart';
import '../../domain/models/locked_album.dart';
import '../datasources/isar_database.dart';
import '../datasources/photo_manager_datasource.dart';

/// Album enumeration and size caching.
class AlbumRepository {
  AlbumRepository({PhotoManagerDatasource? datasource, Isar? isar})
    : _datasource = datasource ?? PhotoManagerDatasource(),
      _isar = isar;

  final PhotoManagerDatasource _datasource;
  final Isar? _isar;
  final _sizeCache = <String, int>{};

  Future<List<AlbumModel>> getAlbums() => _datasource.getAlbums();

  Future<int> getAlbumSize(AlbumModel album) async {
    if (_sizeCache.containsKey(album.id)) {
      return _sizeCache[album.id]!;
    }
    final size = await _datasource.computeAlbumSize(album);
    _sizeCache[album.id] = size;
    return size;
  }

  void invalidateSizeCache(String albumId) => _sizeCache.remove(albumId);
}

/// Per-album PIN lock management.
class LockRepository {
  LockRepository({Isar? isar, PinService? pinService})
    : _isar = isar,
      _pinService = pinService ?? PinService();

  final Isar? _isar;
  final PinService _pinService;

  Future<Isar> get _db async => _isar ?? await IsarDatabase.open();

  Future<LockedAlbum?> _findLock(String albumId) async {
    final db = await _db;
    return db.lockedAlbums.filter().albumIdEqualTo(albumId).findFirst();
  }

  Future<bool> isAlbumLocked(String albumId) async {
    return (await _findLock(albumId)) != null;
  }

  /// Locks an album using the single unified 4-digit PIN.
  Future<void> lockAlbum({required String albumId, String? pin}) async {
    if (pin != null) {
      if (!PinService.isValidFormat(pin)) {
        throw ArgumentError(
          'PIN must be exactly ${AppConstants.pinLength} digits',
        );
      }
      if (!await _pinService.isPinSet()) {
        await _pinService.setPin(pin);
      }
    } else if (!await _pinService.isPinSet()) {
      throw StateError('Set a ${AppConstants.pinLength}-digit PIN first');
    }

    final db = await _db;
    await db.writeTxn(() async {
      await db.lockedAlbums.filter().albumIdEqualTo(albumId).deleteAll();
      final lock = LockedAlbum()
        ..albumId = albumId
        ..useMasterPin = true
        ..pinHash = ''
        ..pinSalt = '';
      await db.lockedAlbums.put(lock);
    });
  }

  Future<void> unlockAlbum(String albumId) async {
    final db = await _db;
    await db.writeTxn(() async {
      await db.lockedAlbums.filter().albumIdEqualTo(albumId).deleteAll();
    });
  }

  Future<bool> verifyAlbumPin(String albumId, String pin) async {
    if (!PinService.isValidFormat(pin)) return false;

    final lock = await _findLock(albumId);
    if (lock == null) return true;

    // Unified single 4-digit PIN always unlocks.
    if (await _pinService.isPinSet() && await _pinService.verifyPin(pin)) {
      return true;
    }

    // Legacy fallback: older per-album PIN hash.
    if (lock.pinHash.isNotEmpty) {
      return PinService.hashPinWithSalt(pin, lock.pinSalt) == lock.pinHash;
    }

    return false;
  }
}
