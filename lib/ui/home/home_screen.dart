import 'dart:async';

import 'package:flutter/material.dart';
import 'package:hugeicons/hugeicons.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:photo_manager/photo_manager.dart';

import '../../core/constants/app_constants.dart';
import '../../core/services/album_cover_service.dart';
import '../../core/services/album_usage_service.dart';
import '../../core/services/gallery_index_cache.dart';
import '../../core/theme/app_theme.dart';
import '../../core/theme/spacing.dart';
import '../../core/theme/text_styles.dart';
import '../../core/utils/file_utils.dart';
import '../../domain/models/album_model.dart';
import '../../providers/app_providers.dart';
import '../widgets/app_wordmark.dart';
import '../widgets/delete_to_bin.dart';
import '../widgets/album_cover_thumbnail.dart';
import '../widgets/glass_app_bar.dart';
import '../widgets/hide_confirm_dialog.dart';
import '../widgets/locked_album_placeholder.dart';
import '../widgets/shimmer_box.dart';

/// Home screen — fixed 3-column album grid.
class HomeScreen extends ConsumerWidget {
  const HomeScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final albumsAsync = ref.watch(albumsProvider);

    final aspectRatio = homeAlbumAspectRatio(MediaQuery.sizeOf(context).width);

    return Scaffold(
      extendBodyBehindAppBar: true,
      appBar: GlassAppBar(
        title: const AppWordmark(),
        actions: [
          IconButton(
            icon: const HugeIcon(icon: HugeIcons.strokeRoundedShare08),
            onPressed: () {
              ScaffoldMessenger.of(context).showSnackBar(
                const SnackBar(content: Text('Share data coming soon')),
              );
            },
            tooltip: 'Share data',
          ),
          IconButton(
            icon: const HugeIcon(icon: HugeIcons.strokeRoundedSafe),
            onPressed: () => context.push('/vault'),
            tooltip: 'Vault',
          ),
          IconButton(
            icon: const HugeIcon(icon: HugeIcons.strokeRoundedSettings01),
            onPressed: () => context.push('/settings'),
          ),
        ],
      ),
      body: SafeArea(
        child: albumsAsync.when(
          skipLoadingOnReload: true,
          data: (albums) {
            if (albums.isEmpty) {
              return const Center(
                child: Text('No albums found. Grant media permission.'),
              );
            }
            return RefreshIndicator(
              onRefresh: () => ref.refresh(albumsProvider.future),
              child: GridView.builder(
                padding: const EdgeInsets.all(AppSpacing.sm),
                gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                  crossAxisCount: AppConstants.homeGridColumns,
                  crossAxisSpacing: AppSpacing.sm,
                  mainAxisSpacing: AppSpacing.sm,
                  childAspectRatio: aspectRatio,
                ),
                itemCount: albums.length,
                itemBuilder: (context, index) => _AlbumCard(
                  key: ValueKey(albums[index].id),
                  album: albums[index],
                ),
              ),
            );
          },
          loading: () {
            final cached = GalleryIndexCache.instance.cachedAlbums;
            if (cached.isNotEmpty) {
              return GridView.builder(
                padding: const EdgeInsets.all(AppSpacing.sm),
                gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                  crossAxisCount: AppConstants.homeGridColumns,
                  crossAxisSpacing: AppSpacing.sm,
                  mainAxisSpacing: AppSpacing.sm,
                  childAspectRatio: aspectRatio,
                ),
                itemCount: cached.length,
                itemBuilder: (context, index) => _CachedAlbumCard(
                  key: ValueKey(cached[index].id),
                  entry: cached[index],
                ),
              );
            }
            return GridView.builder(
              padding: const EdgeInsets.all(AppSpacing.sm),
              gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                crossAxisCount: AppConstants.homeGridColumns,
                crossAxisSpacing: AppSpacing.sm,
                mainAxisSpacing: AppSpacing.sm,
                childAspectRatio: aspectRatio,
              ),
              itemCount: 9,
              itemBuilder: (_, __) => const ShimmerBox(),
            );
          },
          error: (e, _) => Center(child: Text('Failed to load albums: $e')),
        ),
      ),
    );
  }
}

class _AlbumCard extends ConsumerWidget {
  const _AlbumCard({super.key, required this.album});

  final AlbumModel album;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final isLockedAsync = ref.watch(albumLockedProvider(album.id));
    final unlocked = ref.watch(unlockedAlbumsProvider);

    return Card(
      margin: EdgeInsets.zero,
      elevation: 0,
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: () => _openAlbum(context, ref),
        onLongPress: () => _showAlbumMenu(context, ref),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Expanded(
              child: isLockedAsync.when(
                data: (locked) {
                  final needsPin = locked && !unlocked.contains(album.id);
                  if (needsPin) {
                    return const LockedAlbumPlaceholder();
                  }
                  return AlbumCoverThumbnail(
                    albumId: album.id,
                    albumPath: album.assetPath,
                    assetCount: album.assetCount,
                  );
                },
                loading: () => const ShimmerBox(),
                error: (_, __) => AlbumCoverThumbnail(
                  albumId: album.id,
                  albumPath: album.assetPath,
                  assetCount: album.assetCount,
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.all(AppSpacing.sm),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    album.name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: AppTextStyles.albumName(context),
                  ),
                  _AlbumMetaRow(album: album),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _openAlbum(BuildContext context, WidgetRef ref) async {
    final locked = await ref.read(albumLockedProvider(album.id).future);
    final unlocked = ref.read(unlockedAlbumsProvider);

    if (!AlbumAccessGuard.canNavigate(
      isLocked: locked,
      unlockedAlbumIds: unlocked,
      albumId: album.id,
    )) {
      if (!context.mounted) return;
      final ok = await context.push<bool>(
        '/pin-entry',
        extra: {
          'title': 'Unlock ${album.name}',
          'albumId': album.id,
          'popOnSuccess': true,
        },
      );
      if (ok != true) return;
    }

    if (!context.mounted) return;
    unawaited(AlbumUsageService.instance.recordOpen(album.id));
    context.push('/album/${album.id}', extra: album);
  }

  Future<void> _showAlbumMenu(BuildContext context, WidgetRef ref) async {
    final locked = await ref.read(albumLockedProvider(album.id).future);
    if (!context.mounted) return;

    showModalBottomSheet<void>(
      context: context,
      builder: (ctx) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              leading: const HugeIcon(
                icon: HugeIcons.strokeRoundedViewOffSlash,
              ),
              title: const Text('Hide entire album'),
              onTap: () {
                Navigator.pop(ctx);
                _hideAlbum(context, ref);
              },
            ),
            ListTile(
              leading: const HugeIcon(icon: HugeIcons.strokeRoundedDelete02),
              title: const Text('Delete all items'),
              onTap: () {
                Navigator.pop(ctx);
                _deleteAll(context, ref);
              },
            ),
            if (!locked)
              ListTile(
                leading: const HugeIcon(
                  icon: HugeIcons.strokeRoundedSquareLock02,
                ),
                title: const Text('Lock album'),
                onTap: () async {
                  Navigator.pop(ctx);
                  await _lockAlbum(context, ref);
                },
              )
            else
              ListTile(
                leading: const HugeIcon(
                  icon: HugeIcons.strokeRoundedSquareUnlock02,
                ),
                title: const Text('Remove album lock'),
                onTap: () async {
                  Navigator.pop(ctx);
                  await _removeAlbumLock(context, ref);
                },
              ),
          ],
        ),
      ),
    );
  }

  /// Moves every item to the system Trash (recoverable) using Android's single
  /// Allow/Deny confirmation dialog (no duplicate in-app popup).
  Future<void> _deleteAll(BuildContext context, WidgetRef ref) async {
    try {
      final assets = await album.assetPath.getAssetListRange(
        start: 0,
        end: album.assetCount,
      );
      if (assets.isEmpty) return;
      final moved = await PhotoManager.editor.android.moveToTrash(assets);
      if (moved.isEmpty) return;
      ref.invalidate(albumsProvider);
      if (context.mounted) {
        showBinSnackBar(
          ScaffoldMessenger.of(context),
          GoRouter.of(context),
          moved.length,
        );
      }
    } catch (e) {
      if (context.mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text('Could not delete: $e')));
      }
    }
  }

  Future<void> _lockAlbum(BuildContext context, WidgetRef ref) async {
    final hasPin = await ref.read(pinServiceProvider).isPinSet();
    if (!hasPin) {
      if (!context.mounted) return;
      final created = await context.push<bool>('/pin-setup');
      if (created != true) return;
    }

    try {
      await ref.read(lockRepositoryProvider).lockAlbum(albumId: album.id);
      ref
          .read(unlockedAlbumsProvider.notifier)
          .update((s) => {...s}..remove(album.id));
      ref.invalidate(albumLockedProvider(album.id));
      if (context.mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(const SnackBar(content: Text('Album locked')));
      }
    } catch (e) {
      if (context.mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text('Could not lock album: $e')));
      }
    }
  }

  /// Removing a folder lock always requires unlocking with the PIN first.
  Future<void> _removeAlbumLock(BuildContext context, WidgetRef ref) async {
    final unlocked = ref.read(unlockedAlbumsProvider);
    if (!unlocked.contains(album.id)) {
      if (!context.mounted) return;
      final verified = await context.push<bool>(
        '/pin-entry',
        extra: {
          'title': 'Unlock ${album.name}',
          'albumId': album.id,
          'popOnSuccess': true,
        },
      );
      if (verified != true) return;
    }

    await ref.read(lockRepositoryProvider).unlockAlbum(album.id);
    ref
        .read(unlockedAlbumsProvider.notifier)
        .update((s) => {...s}..remove(album.id));
    ref.invalidate(albumLockedProvider(album.id));
    if (context.mounted) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('Album lock removed')));
    }
  }

  Future<void> _hideAlbum(BuildContext context, WidgetRef ref) async {
    final confirm = await confirmHideAlbum(context, albumName: album.name);
    if (!confirm || !context.mounted) return;

    await ref.read(vaultRepositoryProvider).hideAlbumWithoutPin(album);
    ref.invalidate(albumsProvider);
    ref.invalidate(hiddenAlbumsProvider);
    if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('"${album.name}" hidden in Vault')),
      );
    }
  }
}

class _AlbumMetaRow extends ConsumerWidget {
  const _AlbumMetaRow({required this.album});

  final AlbumModel album;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final sizeAsync = ref.watch(albumSizeProvider(album));
    final countLabel = '${album.assetCount} items';
    return sizeAsync.when(
      data: (size) => Text(
        '$countLabel · ${FileUtils.formatBytes(size)}',
        style: AppTextStyles.albumMeta(context),
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
      ),
      loading: () => Text(countLabel, style: AppTextStyles.albumMeta(context)),
      error: (_, __) =>
          Text(countLabel, style: AppTextStyles.albumMeta(context)),
    );
  }
}

/// Instant cold-start album card backed by GalleryIndexCache + warmed Isar cover.
class _CachedAlbumCard extends ConsumerWidget {
  const _CachedAlbumCard({super.key, required this.entry});

  final CachedAlbumEntry entry;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final isLockedAsync = ref.watch(albumLockedProvider(entry.id));
    final unlocked = ref.watch(unlockedAlbumsProvider);
    final coverBytes = AlbumCoverService.instance.memoryGet(entry.id);

    return Card(
      margin: EdgeInsets.zero,
      elevation: 0,
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: () async {
          final liveAlbums = await ref.read(albumsProvider.future);
          AlbumModel? match;
          for (final a in liveAlbums) {
            if (a.id == entry.id) {
              match = a;
              break;
            }
          }
          if (match == null || !context.mounted) return;
          final locked = await ref.read(albumLockedProvider(match.id).future);
          final unlockedNow = ref.read(unlockedAlbumsProvider);
          if (!AlbumAccessGuard.canNavigate(
            isLocked: locked,
            unlockedAlbumIds: unlockedNow,
            albumId: match.id,
          )) {
            if (!context.mounted) return;
            final ok = await context.push<bool>(
              '/pin-entry',
              extra: {
                'title': 'Unlock ${match.name}',
                'albumId': match.id,
                'popOnSuccess': true,
              },
            );
            if (ok != true || !context.mounted) return;
          }
          unawaited(AlbumUsageService.instance.recordOpen(match.id));
          context.push('/album/${match.id}', extra: match);
        },
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Expanded(
              child: isLockedAsync.valueOrNull == true &&
                      !unlocked.contains(entry.id)
                  ? const LockedAlbumPlaceholder()
                  : coverBytes != null && coverBytes.isNotEmpty
                  ? Image.memory(
                      coverBytes,
                      fit: BoxFit.cover,
                      width: double.infinity,
                      height: double.infinity,
                      cacheWidth: 200,
                      gaplessPlayback: true,
                    )
                  : ColoredBox(
                      color: Theme.of(
                        context,
                      ).colorScheme.surfaceContainerHighest,
                      child: Center(
                        child: Image.asset(
                          'assets/images/placeholder.png',
                          width: 56,
                          height: 56,
                        ),
                      ),
                    ),
            ),
            Padding(
              padding: const EdgeInsets.all(AppSpacing.sm),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    entry.name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: AppTextStyles.albumName(context),
                  ),
                  Text(
                    '${entry.assetCount} items',
                    style: AppTextStyles.albumMeta(context),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
