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

  /// Escape characters that SendKeys interprets as modifiers or key names.
  static String _escapeSendKeys(String value) {
    final out = StringBuffer();
    for (final rune in value.runes) {
      final c = String.fromCharCode(rune);
      if ('+^%~(){}'.contains(c)) {
        out.write('{$c}');
      } else if (c == '\t') {
        out.write('{TAB}');
      } else if (c == '\r' || c == '\n') {
        out.write('{ENTER}');
      } else {
        out.write(c);
      }
    }
    return out.toString();
  }

  /// Basic Auto-Type: type username, Tab, password, Enter into the focused
  /// window. macOS requires Accessibility permission for the terminal/app.
  static Future<void> autoType(String username, String password) async {
    if (Platform.isMacOS) {
      // Credentials are passed as osascript argv, never interpolated into the
      // AppleScript source (quotes/backslashes in secrets would break or
      // inject into the script).
      const script = 'on run argv\n'
          '  tell application "System Events"\n'
          '    keystroke (item 1 of argv)\n'
          '    key code 48\n'
          '    keystroke (item 2 of argv)\n'
          '    key code 36\n'
          '  end tell\n'
          'end run';
      await Process.run('osascript', ['-e', script, username, password]);
    } else if (Platform.isWindows) {
      // Credentials are passed through environment variables so PowerShell
      // never expands `$`/quotes inside the secret, and SendKeys metacharacters
      // are escaped.
      const ps = 'Add-Type -AssemblyName System.Windows.Forms; '
          '[System.Windows.Forms.SendKeys]::SendWait(\$env:GARDECRIN_AUTOTYPE_USER); '
          '[System.Windows.Forms.SendKeys]::SendWait("{TAB}"); '
          '[System.Windows.Forms.SendKeys]::SendWait(\$env:GARDECRIN_AUTOTYPE_PASS); '
          '[System.Windows.Forms.SendKeys]::SendWait("{ENTER}")';
      await Process.run(
        'powershell',
        ['-NoProfile', '-NonInteractive', '-Command', ps],
        environment: {
          'GARDECRIN_AUTOTYPE_USER': _escapeSendKeys(username),
          'GARDECRIN_AUTOTYPE_PASS': _escapeSendKeys(password),
        },
      );
    } else {
      await Process.run('xdotool', ['type', '--clearmodifiers', '--', username]);
      await Process.run('xdotool', ['key', 'Tab']);
      await Process.run('xdotool', ['type', '--clearmodifiers', '--', password]);
      await Process.run('xdotool', ['key', 'Return']);
    }
  }

  /// Open a URL with the OS default browser (desktop only).
  static Future<void> openUrl(String url) async {
    final uri = Uri.tryParse(url.trim());
    if (uri == null || !(uri.scheme == 'http' || uri.scheme == 'https') || uri.host.isEmpty) {
      throw ArgumentError('仅支持打开 http/https 链接');
    }
    final safe = uri.toString();
    if (Platform.isMacOS) {
      await Process.run('open', [safe]);
    } else if (Platform.isWindows) {
      // Do not go through cmd.exe: '&' in a query string would split the
      // command. Start-Process uses ShellExecute without shell parsing.
      const ps = 'Start-Process -FilePath \$env:GARDECRIN_OPEN_URL';
      await Process.run(
        'powershell',
        ['-NoProfile', '-NonInteractive', '-Command', ps],
        environment: {'GARDECRIN_OPEN_URL': safe},
      );
    } else {
      await Process.run('xdg-open', [safe]);
    }
  }

  static String displayName(String path) => path.split(RegExp(r'[\\/]')).last;
}
