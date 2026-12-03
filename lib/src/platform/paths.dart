import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:path_provider/path_provider.dart';

class AppPaths {
  static Future<String> databaseDirectory() async {
    if (Platform.isAndroid || Platform.isIOS) {
      final dir = await getApplicationDocumentsDirectory();
      return dir.path;
    }
    final dir = await getApplicationDocumentsDirectory();
    return dir.path;
  }

  static Future<String?> pickDatabase({bool save = false, String fileName = 'vault.kdbx'}) async {
    if (save) {
      return FilePicker.platform.saveFile(
        dialogTitle: '保存密码库',
        fileName: fileName,
        type: FileType.custom,
        allowedExtensions: ['kdbx'],
      );
    }
    final result = await FilePicker.platform.pickFiles(
      type: FileType.custom,
      allowedExtensions: ['kdbx', 'kdb', 'key'],
      withData: false,
    );
    return result?.files.single.path;
  }

  static Future<String?> pickKeyfile() async {
    final result = await FilePicker.platform.pickFiles(
      type: FileType.any,
      withData: false,
    );
    return result?.files.single.path;
  }
}
