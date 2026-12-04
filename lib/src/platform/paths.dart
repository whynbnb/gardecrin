import 'dart:io';

import 'package:file_picker/file_picker.dart';

/// All database paths come from an explicit user choice. There is deliberately
/// no "default database location" helper: the app never decides where a vault
/// lives.
class AppPaths {
  /// Pick an existing .kdbx file.
  static Future<String?> pickDatabase() async {
    final result = await FilePicker.platform.pickFiles(
      type: FileType.custom,
      allowedExtensions: const ['kdbx', 'kdb'],
      withData: false,
    );
    return result?.files.single.path;
  }

  /// Ask the user for a destination when creating a new .kdbx file.
  static Future<String?> pickDatabaseSave({String fileName = 'vault'}) async {
    final base = fileName.replaceFirst(RegExp(r'\.kdbx$', caseSensitive: false), '');
    return FilePicker.platform.saveFile(
      dialogTitle: '选择新密码库的保存位置',
      fileName: base.isEmpty ? 'vault' : base,
      type: FileType.custom,
      allowedExtensions: const ['kdbx'],
    );
  }

  static Future<String?> pickKeyfile() async {
    final result = await FilePicker.platform.pickFiles(
      type: FileType.any,
      withData: false,
    );
    return result?.files.single.path;
  }

  /// Pick any file to attach to an entry, returning its path and bytes.
  static Future<({String path, List<int> bytes})?> pickAttachment() async {
    final result = await FilePicker.platform.pickFiles(
      type: FileType.any,
      withData: true,
    );
    final file = result?.files.single;
    if (file == null || file.path == null || file.bytes == null) return null;
    return (path: file.path!, bytes: file.bytes!);
  }

  /// Ask where to save an extracted attachment.
  /// Pick a CSV file to import.
  static Future<String?> pickCsv() async {
    final result = await FilePicker.platform.pickFiles(
      type: FileType.custom,
      allowedExtensions: const ['csv'],
      withData: false,
    );
    return result?.files.single.path;
  }

  /// Ask where to save an exported file with a given extension.
  static Future<String?> pickExportSave(String extension, {String baseName = 'gardecrin-export'}) async {
    return FilePicker.platform.saveFile(
      dialogTitle: '保存导出文件',
      fileName: '$baseName.$extension',
      type: FileType.custom,
      allowedExtensions: [extension],
    );
  }

  static Future<String?> pickAttachmentSave(String fileName) async {
    return FilePicker.platform.saveFile(
      dialogTitle: '保存附件',
      fileName: fileName,
    );
  }

  /// Open a URL with the OS default browser (desktop only).
  static Future<void> openUrl(String url) async {
    if (Platform.isMacOS) {
      await Process.run('open', [url]);
    } else if (Platform.isWindows) {
      await Process.run('cmd', ['/c', 'start', '', url]);
    } else {
      await Process.run('xdg-open', [url]);
    }
  }

  static String displayName(String path) => path.split(Platform.pathSeparator).last;
}
