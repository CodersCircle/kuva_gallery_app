import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:hugeicons/hugeicons.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/constants/app_constants.dart';
import '../../core/theme/spacing.dart';
import '../../core/theme/text_styles.dart';
import '../../core/utils/file_utils.dart';
import '../../domain/models/album_model.dart';
import '../../domain/models/hidden_item.dart';
import '../../providers/app_providers.dart';
import '../widgets/album_cover_thumbnail.dart';
import '../widgets/shimmer_box.dart';

/// Vault screen — unlocked with device lock (biometric/face/PIN/pattern),
/// displays hidden albums and hidden items.
class VaultScreen extends ConsumerStatefulWidget {
  const VaultScreen({super.key});

  @override
  ConsumerState<VaultScreen> createState() => _VaultScreenState();
}

class _VaultScreenState extends ConsumerState<VaultScreen> {
  var _unlocked = false;
  List<HiddenItem>? _items;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _authenticateAndLoad());
  }

  Future<void> _authenticateAndLoad() async {
    final bio = ref.read(biometricServiceProvider);
    final deviceLockSupported = await bio.isAvailable();

    if (deviceLockSupported) {
      final ok = await bio.authenticate(reason: 'Unlock Vault');
      if (!ok) {
        if (mounted) context.pop();
        return;
      }
    } else {
      // Fallback only if the phone has no screen lock configured at all.
      final hasPin = await ref.read(pinServiceProvider).isPinSet();
      if (hasPin && mounted) {
        final ok = await context.push<bool>(
          '/pin-entry',
          extra: {'title': 'Unlock Vault', 'popOnSuccess': true},
        );
        if (ok != true) {
          if (mounted) context.pop();
          return;
        }
      }
    }

    if (!mounted) return;
    setState(() => _unlocked = true);
    await _load();
  }

  Future<void> _load() async {
    ref.invalidate(hiddenAlbumsProvider);
    final items = await ref.read(vaultRepositoryProvider).getHiddenItems();
    if (mounted) setState(() => _items = items);
  }

  @override
  Widget build(BuildContext context) {
    final hiddenAlbumsAsync = _unlocked
        ? ref.watch(hiddenAlbumsProvider)
        : const AsyncValue<List<AlbumModel>>.loading();

    return Scaffold(
      appBar: AppBar(
        title: const Text('Vault'),
        leading: IconButton(
          icon: const HugeIcon(icon: HugeIcons.strokeRoundedArrowLeft01),
          onPressed: () => context.pop(),
        ),
      ),
      body: !_unlocked || _items == null
          ? ListView.builder(
              itemCount: 6,
              itemBuilder: (_, __) => const Padding(
                padding: EdgeInsets.all(8),
                child: SizedBox(height: 56, child: ShimmerBox()),
              ),
            )
          : hiddenAlbumsAsync.when(
              loading: () => ListView.builder(
                itemCount: 6,
                itemBuilder: (_, __) => const Padding(
                  padding: EdgeInsets.all(8),
                  child: SizedBox(height: 56, child: ShimmerBox()),
                ),
              ),
              error: (e, _) =>
                  Center(child: Text('Could not load hidden albums: $e')),
              data: (hiddenAlbums) {
                final items = _items!;
                final singleItems = items
                    .where((i) => i.albumName == 'Kuva Single')
                    .toList();
                final otherItems = items
                    .where((i) => i.albumName != 'Kuva Single')
                    .toList();
                if (hiddenAlbums.isEmpty && items.isEmpty) {
                  return const Center(child: Text('No hidden albums or items'));
                }
                return ListView(
                  padding: const EdgeInsets.symmetric(vertical: AppSpacing.sm),
                  children: [
                    if (hiddenAlbums.isNotEmpty) ...[
                      Padding(
                        padding: const EdgeInsets.fromLTRB(
                          AppSpacing.md,
                          AppSpacing.sm,
                          AppSpacing.md,
                          AppSpacing.sm,
                        ),
                        child: Text(
                          'Hidden Albums',
                          style: Theme.of(context).textTheme.titleSmall,
                        ),
                      ),
                      ...hiddenAlbums.map(
                        (album) => _HiddenAlbumTile(
                          album: album,
                          onOpen: () =>
                              context.push('/album/${album.id}', extra: album),
                          onUnhide: () => _unhideAlbum(album),
                        ),
                      ),
                    ],
                    if (singleItems.isNotEmpty) ...[
                      Padding(
                        padding: const EdgeInsets.fromLTRB(
                          AppSpacing.md,
                          AppSpacing.md,
                          AppSpacing.md,
                          AppSpacing.sm,
                        ),
                        child: Text(
                          'Kuva Single (${singleItems.length})',
                          style: Theme.of(context).textTheme.titleSmall,
                        ),
                      ),
                      ...singleItems.map(
                        (item) => _VaultItemTile(
                          item: item,
                          onUnhide: () => _unhideItem(item),
                          onDelete: () => _deleteItem(item),
                        ),
                      ),
                    ],
                    if (otherItems.isNotEmpty) ...[
                      Padding(
                        padding: const EdgeInsets.fromLTRB(
                          AppSpacing.md,
                          AppSpacing.md,
                          AppSpacing.md,
                          AppSpacing.sm,
                        ),
                        child: Text(
                          'Hidden Items',
                          style: Theme.of(context).textTheme.titleSmall,
                        ),
                      ),
                      ...otherItems.map(
                        (item) => _VaultItemTile(
                          item: item,
                          onUnhide: () => _unhideItem(item),
                          onDelete: () => _deleteItem(item),
                        ),
                      ),
                    ],
                  ],
                );
              },
            ),
    );
  }

  Future<void> _unhideAlbum(AlbumModel album) async {
    await ref.read(vaultRepositoryProvider).unhideAlbum(album.id);
    ref.invalidate(albumsProvider);
    ref.invalidate(hiddenAlbumsProvider);
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('"${album.name}" restored to gallery')),
      );
    }
  }

  Future<void> _unhideItem(HiddenItem item) async {
    try {
      await ref.read(vaultRepositoryProvider).unhideItem(item);
    } catch (_) {
      // Legacy item encrypted with an older PIN — prompt once.
      if (!mounted) return;
      final pin = await _askPin();
      if (pin == null) return;
      await ref.read(vaultRepositoryProvider).unhideItem(item, pin: pin);
    }
    await _load();
    ref.invalidate(albumsProvider);
    ref.invalidate(hiddenAssetIdsProvider);
    if (mounted) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('Item restored to gallery')));
    }
  }

  Future<void> _deleteItem(HiddenItem item) async {
    final confirm = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Delete permanently?'),
        content: const Text('This cannot be undone.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancel'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Delete'),
          ),
        ],
      ),
    );
    if (confirm != true) return;
    await ref.read(vaultRepositoryProvider).deleteHiddenItem(item);
    await _load();
    ref.invalidate(hiddenAssetIdsProvider);
  }

  Future<String?> _askPin() async {
    final controller = TextEditingController();
    final result = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Enter PIN'),
        content: TextField(
          controller: controller,
          autofocus: true,
          obscureText: true,
          keyboardType: TextInputType.number,
          inputFormatters: [FilteringTextInputFormatter.digitsOnly],
          maxLength: AppConstants.pinLength,
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Cancel'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(ctx, controller.text),
            child: const Text('OK'),
          ),
        ],
      ),
    );
    controller.dispose();
    return result;
  }
}

class _HiddenAlbumTile extends StatelessWidget {
  const _HiddenAlbumTile({
    required this.album,
    required this.onOpen,
    required this.onUnhide,
  });

  final AlbumModel album;
  final VoidCallback onOpen;
  final VoidCallback onUnhide;

  @override
  Widget build(BuildContext context) {
    return ListTile(
      onTap: onOpen,
      leading: ClipRRect(
        borderRadius: BorderRadius.circular(8),
        child: SizedBox(
          width: 48,
          height: 48,
          child: AlbumCoverThumbnail(
            albumId: album.id,
            albumPath: album.assetPath,
            assetCount: album.assetCount,
          ),
        ),
      ),
      title: Text(album.name, style: AppTextStyles.albumName(context)),
      subtitle: Text(
        '${album.assetCount} items',
        style: AppTextStyles.albumMeta(context),
      ),
      trailing: TextButton(onPressed: onUnhide, child: const Text('Unhide')),
    );
  }
}

class _VaultItemTile extends StatelessWidget {
  const _VaultItemTile({
    required this.item,
    required this.onUnhide,
    required this.onDelete,
  });

  final HiddenItem item;
  final VoidCallback onUnhide;
  final VoidCallback onDelete;

  @override
  Widget build(BuildContext context) {
    return ListTile(
      leading: HugeIcon(
        icon: item.isVideo
            ? HugeIcons.strokeRoundedVideo01
            : HugeIcons.strokeRoundedImage01,
      ),
      title: Text(
        FileUtils.fileName(item.originalPath),
        style: AppTextStyles.albumName(context),
      ),
      subtitle: Text(
        '${item.albumName} · ${FileUtils.formatBytes(item.originalSize)}',
        style: AppTextStyles.albumMeta(context),
      ),
      trailing: PopupMenuButton<String>(
        onSelected: (v) {
          if (v == 'unhide') onUnhide();
          if (v == 'delete') onDelete();
        },
        itemBuilder: (_) => [
          const PopupMenuItem(value: 'unhide', child: Text('Unhide')),
          const PopupMenuItem(value: 'delete', child: Text('Delete')),
        ],
      ),
    );
  }
}
