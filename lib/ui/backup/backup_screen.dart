import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:google_sign_in/google_sign_in.dart';
import 'package:hugeicons/hugeicons.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../core/constants/app_constants.dart';
import '../../core/services/drive_backup_service.dart';
import '../../core/theme/colors.dart';
import '../../providers/app_providers.dart';

/// Google Drive backup: connect, pick albums, back up now or auto sync.
class BackupScreen extends ConsumerStatefulWidget {
  const BackupScreen({super.key});

  @override
  ConsumerState<BackupScreen> createState() => _BackupScreenState();
}

class _BackupScreenState extends ConsumerState<BackupScreen> {
  final _service = DriveBackupService.instance;
  GoogleSignInAccount? _account;
  SharedPreferences? _prefs;
  var _chosen = <String>{};

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final prefs = await SharedPreferences.getInstance();
    GoogleSignInAccount? account;
    try {
      account = await _service.signIn.signInSilently();
    } catch (_) {}
    if (!mounted) return;
    setState(() {
      _prefs = prefs;
      _account = account;
      _chosen = {...?prefs.getStringList(DriveBackupService.albumsKey)};
    });
  }

  Future<void> _connect() async {
    try {
      final account = await _service.signIn.signIn();
      if (mounted) setState(() => _account = account);
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text('Google sign-in failed: $e')));
    }
  }

  Future<void> _disconnect() async {
    await _service.signIn.signOut();
    if (mounted) setState(() => _account = null);
  }

  Future<void> _setFlag(String key, bool value) async {
    await _prefs!.setBool(key, value);
    setState(() {});
  }

  Future<void> _toggleAlbum(String id, bool on) async {
    setState(() => on ? _chosen.add(id) : _chosen.remove(id));
    await _prefs!.setStringList(DriveBackupService.albumsKey, _chosen.toList());
  }

  @override
  Widget build(BuildContext context) {
    final prefs = _prefs;
    final albums = ref.watch(albumsProvider).valueOrNull ?? [];
    return Scaffold(
      appBar: AppBar(
        title: const Text('Cloud Backup'),
        actions: [
          IconButton(
            tooltip: 'Other storage',
            icon: const HugeIcon(icon: HugeIcons.strokeRoundedSettings01),
            onPressed: () => context.push('/cloud-settings'),
          ),
        ],
      ),
      body: prefs == null
          ? const Align(
              alignment: Alignment.topCenter,
              child: LinearProgressIndicator(),
            )
          : ListView(
              padding: const EdgeInsets.all(12),
              children: [
                Card(
                  elevation: 0,
                  child: ListTile(
                    leading: const HugeIcon(
                      icon: HugeIcons.strokeRoundedCloudUpload,
                    ),
                    title: const Text('Google Drive'),
                    subtitle: Text(
                      _account?.email ?? 'Free 15 GB with a Google account',
                    ),
                    trailing: _account == null
                        ? FilledButton(
                            onPressed: _connect,
                            child: const Text('Connect'),
                          )
                        : TextButton(
                            onPressed: _disconnect,
                            child: const Text('Disconnect'),
                          ),
                  ),
                ),
                SwitchListTile(
                  title: const Text('Auto sync'),
                  subtitle: const Text('Upload new items in the background'),
                  value: prefs.getBool(DriveBackupService.autoKey) ?? false,
                  onChanged: (v) => _setFlag(DriveBackupService.autoKey, v),
                ),
                SwitchListTile(
                  title: const Text('Wi-Fi only'),
                  value: prefs.getBool(AppConstants.prefWifiOnlyBackup) ?? true,
                  onChanged: (v) =>
                      _setFlag(AppConstants.prefWifiOnlyBackup, v),
                ),
                const SizedBox(height: 8),
                ValueListenableBuilder(
                  valueListenable: _service.running,
                  builder: (_, running, __) => FilledButton(
                    onPressed: running || _account == null
                        ? null
                        : _service.run,
                    child: Text(running ? 'Backing up…' : 'Back up now'),
                  ),
                ),
                ListenableBuilder(
                  listenable: Listenable.merge([
                    _service.running,
                    _service.progress,
                  ]),
                  builder: (_, __) {
                    if (!_service.running.value) {
                      return const SizedBox.shrink();
                    }
                    final p = _service.progress.value;
                    final value = p == null || p.total == 0
                        ? null
                        : ((p.done + p.part) / p.total).clamp(0.0, 1.0);
                    // Bar on the left, "2/4 - 50%" on its right.
                    return Padding(
                      padding: const EdgeInsets.fromLTRB(8, 12, 8, 0),
                      child: Row(
                        children: [
                          Expanded(
                            child: LinearProgressIndicator(
                              value: value,
                              minHeight: 8,
                              color: KuvaColors.primaryViolet,
                              backgroundColor: KuvaColors.primaryViolet
                                  .withValues(alpha: 0.2),
                              borderRadius: BorderRadius.circular(4),
                            ),
                          ),
                          if (p != null && value != null) ...[
                            const SizedBox(width: 12),
                            Text(
                              '${p.done}/${p.total} - '
                              '${(value * 100).floor()}%',
                            ),
                          ],
                        ],
                      ),
                    );
                  },
                ),
                ValueListenableBuilder(
                  valueListenable: _service.status,
                  builder: (_, status, __) => Padding(
                    padding: const EdgeInsets.all(8),
                    child: Text(status, textAlign: TextAlign.center),
                  ),
                ),
                const Padding(
                  padding: EdgeInsets.all(8),
                  child: Text('Albums to back up'),
                ),
                for (final album in albums)
                  CheckboxListTile(
                    title: Text(album.name),
                    subtitle: Text('${album.assetCount} items'),
                    value: _chosen.contains(album.id),
                    onChanged: (v) => _toggleAlbum(album.id, v ?? false),
                  ),
              ],
            ),
    );
  }
}
