import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:photo_manager/photo_manager.dart';

/// Confirms, then moves [assets] to the system Bin (recoverable).
/// Returns the ids that were actually moved.
Future<Set<String>> deleteToBin(
  BuildContext context,
  List<AssetEntity> assets,
) async {
  final count = assets.length == 1 ? 'this item' : '${assets.length} items';
  final messenger = ScaffoldMessenger.of(context);
  final router = GoRouter.of(context);
  final ok = await showDialog<bool>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: Text('Delete $count?'),
      content: const Text('You can restore from the Bin.'),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(ctx, false),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: () => Navigator.pop(ctx, true),
          child: const Text('Move to Bin'),
        ),
      ],
    ),
  );
  if (ok != true) return {};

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

/// Reminds that binned files still use storage until the Bin is emptied.
void showBinSnackBar(
  ScaffoldMessengerState messenger,
  GoRouter router,
  int count,
) {
  messenger.showSnackBar(
    SnackBar(
      content: Text('$count moved to Bin. Empty the Bin to free storage.'),
      duration: const Duration(seconds: 6),
      persist: false,
      action: SnackBarAction(
        label: 'Open Bin',
        onPressed: () => router.push('/bin'),
      ),
    ),
  );
}
