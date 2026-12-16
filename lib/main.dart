import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:media_kit/media_kit.dart';
import 'package:photo_manager/photo_manager.dart';
import 'package:workmanager/workmanager.dart';

import 'core/constants/app_constants.dart';
import 'core/services/album_cover_service.dart';
import 'core/services/background_upload_worker.dart';
import 'core/services/native_bridge.dart';
import 'core/services/pin_migration_service.dart';
import 'data/repositories/album_repository.dart';
import 'core/widgets/app_lock_observer.dart';
import 'core/theme/app_theme.dart';
import 'data/datasources/isar_database.dart';
import 'providers/app_providers.dart';
import 'ui/router.dart';
import 'ui/viewer/external_view_screen.dart';

void main() async {
  WidgetsFlutterBinding.ensureInitialized();
  MediaKit.ensureInitialized();

  await IsarDatabase.open();
  await PinMigrationService().migrateIfNeeded();
  await LockRepository().clearOrphanedMasterPinLocks();
  await Workmanager().initialize(callbackDispatcher);
  await Workmanager().registerPeriodicTask(
    AppConstants.uploadTaskTag,
    AppConstants.uploadTaskName,
    frequency: const Duration(minutes: 15),
    constraints: Constraints(networkType: NetworkType.connected),
  );

  runApp(const ProviderScope(child: KuvaGalleryApp()));
}

/// Root widget with theme and router.
class KuvaGalleryApp extends ConsumerStatefulWidget {
  const KuvaGalleryApp({super.key});

  @override
  ConsumerState<KuvaGalleryApp> createState() => _KuvaGalleryAppState();
}

class _KuvaGalleryAppState extends ConsumerState<KuvaGalleryApp> {
  Timer? _debounce;

  @override
  void initState() {
    super.initState();
    PhotoManager.addChangeCallback(_onMediaChanged);
    PhotoManager.startChangeNotify();
    nativeChannel.setMethodCallHandler((call) async {
      if (call.method == 'opened') _show(call.arguments as Map);
    });
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      try {
        final opened = await nativeChannel.invokeMapMethod('openedFile');
        if (opened != null) _show(opened);
      } catch (e) {
        debugPrint('openedFile failed: $e');
      }
    });
  }

  /// A new camera shot fires several events; reload once.
  void _onMediaChanged(MethodCall call) {
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 800), () async {
      await AlbumCoverService.instance.clearAll();
      if (mounted) ref.read(mediaRevisionProvider.notifier).state++;
    });
  }

  void _show(Map opened) {
    final navigator = ref
        .read(routerProvider)
        .routerDelegate
        .navigatorKey
        .currentState;
    navigator?.push(
      MaterialPageRoute<void>(
        builder: (_) => ExternalViewScreen(
          path: opened['path'] as String,
          mime: opened['mime'] as String,
        ),
      ),
    );
  }

  @override
  void dispose() {
    PhotoManager.removeChangeCallback(_onMediaChanged);
    _debounce?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final router = ref.watch(routerProvider);
    final themeMode = ref.watch(themeModeProvider);

    return AppLockObserver(
      child: MaterialApp.router(
        debugShowCheckedModeBanner: false,
        title: AppConstants.appName,
        theme: AppTheme.light(),
        darkTheme: AppTheme.dark(),
        themeMode: switch (themeMode) {
          AppThemeMode.system => ThemeMode.system,
          AppThemeMode.light => ThemeMode.light,
          AppThemeMode.dark => ThemeMode.dark,
        },
        routerConfig: router,
      ),
    );
  }
}
