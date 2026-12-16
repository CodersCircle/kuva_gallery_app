import 'dart:io';

import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:google_sign_in/google_sign_in.dart';
import 'package:photo_manager/photo_manager.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../constants/app_constants.dart';
import 'hidden_albums_store.dart';

/// Backs albums up to Google Drive as `Kuva Gallery/<album>/<file>`.
/// Existing folders are reused and files already there are skipped, so a run
/// can be repeated or interrupted safely.
class DriveBackupService {
  DriveBackupService._();
  static final instance = DriveBackupService._();

  static const rootFolder = 'Kuva Gallery';
  static const albumsKey = 'drive_backup_albums';
  static const autoKey = 'drive_auto_sync';
  static const _api = 'https://www.googleapis.com/drive/v3/files';
  static const _folderType = 'application/vnd.google-apps.folder';

  final signIn = GoogleSignIn(
    scopes: ['https://www.googleapis.com/auth/drive.file'],
  );
  final _dio = Dio();

  /// Text shown on the backup screen.
  final status = ValueNotifier<String>('');
  final running = ValueNotifier<bool>(false);

  /// Files handled out of the total; [part] is the current file's fraction.
  /// Null while the total is not known yet.
  final progress = ValueNotifier<({int done, int total, double part})?>(null);

  Future<Options> _auth() async {
    final account = signIn.currentUser ?? await signIn.signInSilently();
    if (account == null) throw StateError('Connect Google Drive first');
    return Options(headers: await account.authHeaders);
  }

  /// Google's own reason ("Drive API has not been used…") beats Dio's text.
  static String driveError(DioException e) {
    final data = e.response?.data;
    if (data is Map && data['error'] is Map) {
      return '${data['error']['message']}';
    }
    return e.message ?? e.type.name;
  }

  static String _quote(String value) =>
      "'${value.replaceAll(r'\', r'\\').replaceAll("'", r"\'")}'";

  Future<List<dynamic>> _list(String query) async {
    final files = <dynamic>[];
    String? page;
    do {
      final response = await _dio.get<Map<String, dynamic>>(
        _api,
        queryParameters: {
          'q': '$query and trashed = false',
          'fields': 'nextPageToken, files(id, name, size)',
          'pageSize': 1000,
          if (page != null) 'pageToken': page,
        },
        options: await _auth(),
      );
      files.addAll(response.data!['files'] as List);
      page = response.data!['nextPageToken'] as String?;
    } while (page != null);
    return files;
  }

  Future<String> _folder(String name, String parent) async {
    final found = await _list(
      'name = ${_quote(name)} and ${_quote(parent)} in parents '
      "and mimeType = '$_folderType'",
    );
    if (found.isNotEmpty) return found.first['id'] as String;
    final created = await _dio.post<Map<String, dynamic>>(
      _api,
      data: {
        'name': name,
        'mimeType': _folderType,
        'parents': [parent],
      },
      options: await _auth(),
    );
    return created.data!['id'] as String;
  }

  Future<void> _upload(
    File file,
    String name,
    String folder,
    void Function(double) onProgress,
  ) async {
    final length = await file.length();
    final start = await _dio.post<void>(
      'https://www.googleapis.com/upload/drive/v3/files?uploadType=resumable',
      data: {
        'name': name,
        'parents': [folder],
      },
      options: await _auth(),
    );
    final auth = await _auth();
    await _dio.put<void>(
      start.headers.value('location')!,
      data: file.openRead(),
      onSendProgress: (sent, _) => onProgress(length == 0 ? 1 : sent / length),
      options: auth.copyWith(
        headers: {...auth.headers!, Headers.contentLengthHeader: length},
      ),
    );
  }

  /// Uploads whatever is missing from the chosen albums.
  Future<void> run() async {
    if (running.value) return;
    running.value = true;
    progress.value = null;
    var uploaded = 0;
    var failed = 0;
    try {
      final prefs = await SharedPreferences.getInstance();
      final chosen = prefs.getStringList(albumsKey) ?? [];
      if (chosen.isEmpty) {
        status.value = 'Choose at least one album';
        return;
      }
      if (prefs.getBool(AppConstants.prefWifiOnlyBackup) ?? true) {
        final network = await Connectivity().checkConnectivity();
        if (!network.contains(ConnectivityResult.wifi)) {
          status.value = 'Waiting for Wi-Fi';
          return;
        }
      }
      status.value = 'Checking Drive…';
      final hidden = HiddenAlbumsStore();
      final hiddenAlbums = await hidden.getHiddenAlbumIds();
      final paths = await PhotoManager.getAssetPathList(
        type: RequestType.common,
      );
      final root = await _folder(rootFolder, 'root');
      final albums = [
        for (final path in paths)
          if (!path.isAll &&
              chosen.contains(path.id) &&
              !hiddenAlbums.contains(path.id))
            path,
      ];
      var total = 0;
      for (final path in albums) {
        total += await path.assetCountAsync;
      }
      var done = 0;
      void report([double part = 0]) =>
          progress.value = (done: done, total: total, part: part);
      report();
      for (final path in albums) {
        final name = path.name.isEmpty ? 'Phone storage' : path.name;
        final folder = await _folder(name, root);
        final existing = {
          for (final f in await _list('${_quote(folder)} in parents'))
            '${f['name']}|${f['size']}',
        };
        final count = await path.assetCountAsync;
        for (var from = 0; from < count; from += 100) {
          final assets = await path.getAssetListRange(
            start: from,
            end: from + 100,
          );
          for (final asset in assets) {
            final file = await asset.originFile;
            if (file == null) {
              done++;
              report();
              continue;
            }
            final title = file.uri.pathSegments.last;
            if (existing.contains('$title|${await file.length()}')) {
              done++;
              report();
              continue;
            }
            status.value = 'Uploading $title ($name)';
            try {
              await _upload(file, title, folder, report);
              uploaded++;
            } on DioException catch (e) {
              // A full Drive fails every file, so stop instead of looping.
              if ('${e.response?.data}'.contains('storageQuota')) {
                status.value = 'Google Drive is full ($uploaded uploaded)';
                return;
              }
              failed++;
              debugPrint('Backup of $title failed: $e');
              if (failed >= 5) rethrow;
            }
            done++;
            report();
          }
        }
      }
      await prefs.setString(
        AppConstants.prefLastSyncTime,
        DateTime.now().toIso8601String(),
      );
      status.value = failed == 0
          ? 'Backup complete: $uploaded new files'
          : 'Done: $uploaded uploaded, $failed failed';
    } on DioException catch (e) {
      status.value = 'Backup stopped: ${driveError(e)}';
      debugPrint('Drive error: ${e.response?.statusCode} ${e.response?.data}');
    } catch (e) {
      status.value = 'Backup stopped: $e';
    } finally {
      running.value = false;
    }
  }
}
