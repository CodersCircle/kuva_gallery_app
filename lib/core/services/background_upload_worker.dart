import 'package:shared_preferences/shared_preferences.dart';
import 'package:workmanager/workmanager.dart';

import '../constants/app_constants.dart';
import '../../data/repositories/upload_repository.dart';
import 'drive_backup_service.dart';

/// Workmanager callback dispatcher for background uploads.
@pragma('vm:entry-point')
void callbackDispatcher() {
  Workmanager().executeTask((task, inputData) async {
    if (task == AppConstants.uploadTaskName) {
      final repo = UploadRepository();
      await repo.processQueue();
      final prefs = await SharedPreferences.getInstance();
      if (prefs.getBool(DriveBackupService.autoKey) ?? false) {
        await DriveBackupService.instance.run();
      }
      return true;
    }
    return false;
  });
}
