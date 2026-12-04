import 'dart:convert';
import 'dart:io';

import 'package:path_provider/path_provider.dart';

/// A persistent record for one KeePass database the user has chosen to keep
/// in the app. The registry itself lives in the OS application-support
/// directory (never inside the app bundle); database files are always at a
/// path the user explicitly picked.
class VaultRecord {
  final String path;
  final String name;
  final String? keyfilePath;
  final DateTime lastOpened;

  const VaultRecord({
    required this.path,
    required this.name,
    this.keyfilePath,
    required this.lastOpened,
  });

  VaultRecord copyWith({String? path, String? name, String? keyfilePath, DateTime? lastOpened}) {
    return VaultRecord(
      path: path ?? this.path,
      name: name ?? this.name,
      keyfilePath: keyfilePath ?? this.keyfilePath,
      lastOpened: lastOpened ?? this.lastOpened,
    );
  }

  Map<String, dynamic> toJson() => {
        'path': path,
        'name': name,
        'keyfilePath': keyfilePath,
        'lastOpened': lastOpened.toIso8601String(),
      };

  static VaultRecord fromJson(Map<String, dynamic> json) => VaultRecord(
        path: json['path'] as String,
        name: json['name'] as String? ?? '',
        keyfilePath: json['keyfilePath'] as String?,
        lastOpened: DateTime.tryParse(json['lastOpened'] as String? ?? '') ?? DateTime.fromMillisecondsSinceEpoch(0),
      );
}

class VaultRegistry {
  List<VaultRecord> _records = [];

  List<VaultRecord> get records => List.unmodifiable(_records);

  Future<File> get _file async {
    final dir = await getApplicationSupportDirectory();
    return File('${dir.path}${Platform.pathSeparator}vaults.json');
  }

  Future<void> load() async {
    try {
      final file = await _file;
      if (!await file.exists()) {
        _records = [];
        return;
      }
      final decoded = jsonDecode(await file.readAsString());
      if (decoded is! List) {
        _records = [];
        return;
      }
      _records = decoded
          .whereType<Map<String, dynamic>>()
          .map(VaultRecord.fromJson)
          .where((r) => r.path.isNotEmpty)
          .toList();
      _records.sort((a, b) => b.lastOpened.compareTo(a.lastOpened));
    } catch (_) {
      _records = [];
    }
  }

  Future<void> save() async {
    final file = await _file;
    await file.parent.create(recursive: true);
    await file.writeAsString(jsonEncode(_records.map((r) => r.toJson()).toList()));
  }

  VaultRecord? find(String path) {
    for (final record in _records) {
      if (record.path == path) return record;
    }
    return null;
  }

  Future<VaultRecord> addOrUpdate({
    required String path,
    required String name,
    String? keyfilePath,
  }) async {
    final existing = find(path);
    final record = VaultRecord(
      path: path,
      name: name.isEmpty ? path.split(Platform.pathSeparator).last : name,
      keyfilePath: keyfilePath,
      lastOpened: DateTime.now(),
    );
    if (existing != null) {
      final index = _records.indexOf(existing);
      _records[index] = record;
    } else {
      _records.add(record);
    }
    await save();
    return record;
  }

  Future<void> touch(String path) async {
    final existing = find(path);
    if (existing == null) return;
    final index = _records.indexOf(existing);
    _records[index] = existing.copyWith(lastOpened: DateTime.now());
    await save();
  }

  Future<void> remove(String path) async {
    _records.removeWhere((r) => r.path == path);
    await save();
  }
}
