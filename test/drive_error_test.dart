import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kuva_gallery_app/core/services/drive_backup_service.dart';

void main() {
  test('driveError shows the message Google sent', () {
    final request = RequestOptions();
    final error = DioException(
      requestOptions: request,
      response: Response(
        requestOptions: request,
        statusCode: 403,
        data: {
          'error': {'message': 'Drive API is disabled'},
        },
      ),
    );
    expect(DriveBackupService.driveError(error), 'Drive API is disabled');
  });
}
