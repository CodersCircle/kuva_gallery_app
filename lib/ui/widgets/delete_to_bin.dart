import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:photo_manager/photo_manager.dart';

/// Moves [assets] directly to the system Trash (recoverable).
/// Android shows its own single Allow/Deny Trash confirmation dialog,
/// so no duplicate in-app confirmation popup is shown.
/// Returns the ids that were actually moved.
Future<Set<String>> deleteToBin(
  BuildContext context,
  List<AssetEntity> assets,
) async {
  final messenger = ScaffoldMessenger.of(context);
  final router = GoRouter.of(context);

  final moved = <String>{};
  try {
    // Android limits how many files one system request can carry.
    for (var i = 0; i < assets.length; i += 1000) {
      final end = (i + 1000).clamp(0, assets.length);
      final ids = await PhotoManager.editor.android.moveToTrash(
        assets.sublist(i, end),
      );
      if (ids.isEmpty) break; // denied in the system dialog
      moved.addAll(ids);
    }
  } catch (e) {
    messenger.showSnackBar(SnackBar(content: Text('Could not delete: $e')));
  }
  if (moved.isNotEmpty) showBinSnackBar(messenger, router, moved.length);
  return moved;
}

/// Reminds that trashed files still use storage until Trash is emptied.
void showBinSnackBar(
  ScaffoldMessengerState messenger,
  GoRouter router,
  int count,
) {
  messenger.showSnackBar(
    SnackBar(
      content: Text('$count moved to Trash. Empty Trash to free storage.'),
      duration: const Duration(seconds: 6),
      persist: false,
      action: SnackBarAction(
        label: 'Open Trash',
        onPressed: () => router.push('/bin'),
      ),
    ),
  );
}
