import 'package:flutter/material.dart';
import 'package:hugeicons/hugeicons.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../core/constants/app_constants.dart';
import '../../core/theme/colors.dart';
import '../../core/theme/spacing.dart';
import '../../domain/models/album_sort_mode.dart';
import '../../providers/app_providers.dart';
import '../viewer/image_edit.dart';

/// App settings screen.
class SettingsScreen extends ConsumerWidget {
  const SettingsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final appLockOn = ref.watch(appLockEnabledProvider);
    final sortMode = ref.watch(albumSortModeProvider);
    final autoPlayNext = ref.watch(autoPlayNextVideoProvider);

    final isDark = Theme.of(context).brightness == Brightness.dark;

    return Scaffold(
      appBar: AppBar(
        title: const Text('Settings'),
        actions: [
          IconButton(
            tooltip: isDark ? 'Switch to light' : 'Switch to dark',
            iconSize: 30,
            icon: HugeIcon(
              icon: isDark
                  ? HugeIcons.strokeRoundedSun03
                  : HugeIcons.strokeRoundedMoon02,
              size: 30,
            ),
            onPressed: () => ref
                .read(themeModeProvider.notifier)
                .setMode(isDark ? AppThemeMode.light : AppThemeMode.dark),
          ),
          const SizedBox(width: 8),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.symmetric(vertical: AppSpacing.sm),
        children: [
          const _SectionHeader('Albums', icon: HugeIcons.strokeRoundedAlbum02),
          _Group([
            ListTile(
              leading: HugeIcon(
                icon: HugeIcons.strokeRoundedSorting05,
                color: KuvaColors.primaryViolet,
              ),
              title: const Text('Sort albums by'),
              trailing: DropdownButton<AlbumSortMode>(
                value: sortMode,
                underline: const SizedBox.shrink(),
                items: AlbumSortMode.values
                    .map(
                      (m) => DropdownMenuItem(value: m, child: Text(m.label)),
                    )
                    .toList(),
                onChanged: (m) async {
                  if (m == null) return;
                  await ref.read(albumSortModeProvider.notifier).setMode(m);
                  ref.invalidate(albumsProvider);
                },
              ),
            ),
          ]),
          const _SectionHeader(
            'Playback',
            icon: HugeIcons.strokeRoundedPlayCircle,
          ),
          _Group([
            SwitchListTile(
              secondary: HugeIcon(
                icon: HugeIcons.strokeRoundedSkipForward,
                color: KuvaColors.primaryViolet,
              ),
              title: const Text('Auto-play next video'),
              subtitle: const Text('In album viewer when a video ends'),
              value: autoPlayNext,
              onChanged: (v) =>
                  ref.read(autoPlayNextVideoProvider.notifier).setEnabled(v),
            ),
          ]),
          const _SectionHeader(
            'Security',
            icon: HugeIcons.strokeRoundedShield01,
          ),
          _Group([
            SwitchListTile(
              secondary: HugeIcon(
                icon: HugeIcons.strokeRoundedLock,
                color: KuvaColors.primaryViolet,
              ),
              title: const Text('Enable App Lock'),
              subtitle: const Text('Require PIN when opening the app'),
              value: appLockOn,
              onChanged: (v) async {
                if (v) {
                  final hasPin = await ref.read(pinServiceProvider).isPinSet();
                  if (!hasPin && context.mounted) {
                    final created = await context.push<bool>('/pin-setup');
                    if (created != true) return;
                  }
                }
                await ref.read(appLockEnabledProvider.notifier).setEnabled(v);
                if (!v) {
                  ref.read(appLockedProvider.notifier).state = false;
                }
              },
            ),
            if (appLockOn) ...[
              ListTile(
                leading: HugeIcon(
                  icon: HugeIcons.strokeRoundedTimer01,
                  color: KuvaColors.primaryViolet,
                ),
                title: const Text('Lock timeout'),
                subtitle: const Text('Minutes of inactivity before re-lock'),
                trailing: const _LockTimeoutSelector(),
              ),
              ListTile(
                title: const Text('Lock now'),
                leading: HugeIcon(
                  icon: HugeIcons.strokeRoundedLock,
                  color: KuvaColors.primaryViolet,
                ),
                onTap: () {
                  ref.read(appLockedProvider.notifier).state = true;
                  Navigator.pop(context);
                },
              ),
            ],
          ]),
          const _SectionHeader('Backup', icon: HugeIcons.strokeRoundedCloud),
          _Group([
            const _TogglePref(
              title: 'Data saver (compress images)',
              prefKey: AppConstants.prefDataSaver,
              icon: HugeIcons.strokeRoundedArrowShrink,
            ),
            const _TogglePref(
              title: 'Wi-Fi only backup',
              prefKey: AppConstants.prefWifiOnlyBackup,
              icon: HugeIcons.strokeRoundedWifi01,
            ),
            const _TogglePref(
              title: 'Backup vault items (encrypted)',
              prefKey: AppConstants.prefBackupVault,
              icon: HugeIcons.strokeRoundedSecurityLock,
            ),
          ]),
          const _SectionHeader(
            'Storage',
            icon: HugeIcons.strokeRoundedDelete02,
          ),
          _Group([
            const _EditFolderTile(),
            ListTile(
              leading: HugeIcon(
                icon: HugeIcons.strokeRoundedCloudUpload,
                color: KuvaColors.primaryViolet,
              ),
              title: const Text('Google Drive backup'),
              trailing: const HugeIcon(
                icon: HugeIcons.strokeRoundedArrowRight01,
              ),
              onTap: () => context.push('/backup'),
            ),
            ListTile(
              leading: HugeIcon(
                icon: HugeIcons.strokeRoundedDelete02,
                color: KuvaColors.primaryViolet,
              ),
              title: const Text('Bin'),
              subtitle: const Text('Restore or permanently delete'),
              trailing: const HugeIcon(
                icon: HugeIcons.strokeRoundedArrowRight01,
              ),
              onTap: () => context.push('/bin'),
            ),
          ]),
          const SizedBox(height: AppSpacing.lg),
        ],
      ),
    );
  }
}

/// Rows of one section on a single rounded card.
class _Group extends StatelessWidget {
  const _Group(this.children);

  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    return Card(
      margin: const EdgeInsets.symmetric(horizontal: AppSpacing.md),
      elevation: 0,
      clipBehavior: Clip.antiAlias,
      child: Column(children: children),
    );
  }
}

/// Name of the folder under Pictures that edited copies are saved to.
class _EditFolderTile extends StatefulWidget {
  const _EditFolderTile();

  @override
  State<_EditFolderTile> createState() => _EditFolderTileState();
}

class _EditFolderTileState extends State<_EditFolderTile> {
  var _folder = '';

  @override
  void initState() {
    super.initState();
    SharedPreferences.getInstance().then((prefs) {
      final saved = prefs.getString(editSubfolderKey);
      if (saved != null && mounted) setState(() => _folder = saved);
    });
  }

  Future<void> _change() async {
    final controller = TextEditingController(text: _folder);
    final name = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Sub-folder inside Kuva Gallery'),
        content: TextField(controller: controller, autofocus: true),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, controller.text),
            child: const Text('Save'),
          ),
        ],
      ),
    );
    // A single folder name: separators and dots would escape Pictures/.
    final clean = name?.replaceAll(RegExp(r'[\\/:*?"<>|.]'), '').trim();
    if (clean == null) return; // empty = Kuva Gallery itself
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(editSubfolderKey, clean);
    if (mounted) setState(() => _folder = clean);
  }

  @override
  Widget build(BuildContext context) {
    return ListTile(
      leading: HugeIcon(
        icon: HugeIcons.strokeRoundedFolder01,
        color: KuvaColors.primaryViolet,
      ),
      title: const Text('Edited images folder'),
      subtitle: Text('Pictures/${editPath(_folder)}'),
      onTap: _change,
    );
  }
}

class _SectionHeader extends StatelessWidget {
  const _SectionHeader(this.title, {required this.icon});

  final String title;
  final List<List<dynamic>> icon;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(
        AppSpacing.lg,
        AppSpacing.lg,
        AppSpacing.lg,
        AppSpacing.sm,
      ),
      child: Row(
        children: [
          HugeIcon(icon: icon, size: 18, color: KuvaColors.primaryViolet),
          const SizedBox(width: 8),
          Text(
            title,
            style: Theme.of(
              context,
            ).textTheme.titleSmall?.copyWith(color: KuvaColors.primaryViolet),
          ),
        ],
      ),
    );
  }
}

class _TogglePref extends StatefulWidget {
  const _TogglePref({
    required this.title,
    required this.prefKey,
    required this.icon,
  });

  final String title;
  final String prefKey;
  final List<List<dynamic>> icon;

  @override
  State<_TogglePref> createState() => _TogglePrefState();
}

class _TogglePrefState extends State<_TogglePref> {
  bool _value = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final prefs = await SharedPreferences.getInstance();
    setState(() => _value = prefs.getBool(widget.prefKey) ?? false);
  }

  @override
  Widget build(BuildContext context) {
    return SwitchListTile(
      secondary: HugeIcon(icon: widget.icon, color: KuvaColors.primaryViolet),
      title: Text(widget.title),
      value: _value,
      onChanged: (v) async {
        final prefs = await SharedPreferences.getInstance();
        await prefs.setBool(widget.prefKey, v);
        setState(() => _value = v);
      },
    );
  }
}

class _LockTimeoutSelector extends StatefulWidget {
  const _LockTimeoutSelector();

  @override
  State<_LockTimeoutSelector> createState() => _LockTimeoutSelectorState();
}

class _LockTimeoutSelectorState extends State<_LockTimeoutSelector> {
  int _minutes = 5;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final prefs = await SharedPreferences.getInstance();
    setState(() {
      _minutes = prefs.getInt(AppConstants.prefLockTimeoutMinutes) ?? 5;
    });
  }

  @override
  Widget build(BuildContext context) {
    return DropdownButton<int>(
      value: _minutes,
      items: [
        1,
        5,
        15,
        30,
        60,
      ].map((m) => DropdownMenuItem(value: m, child: Text('$m min'))).toList(),
      onChanged: (v) async {
        if (v == null) return;
        final prefs = await SharedPreferences.getInstance();
        await prefs.setInt(AppConstants.prefLockTimeoutMinutes, v);
        setState(() => _minutes = v);
      },
    );
  }
}
