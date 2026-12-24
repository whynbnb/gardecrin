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

  /// Non-secret YubiKey enrollment parameters: the same challenge must be
  /// sent to the YubiKey on every unlock to reproduce the same HMAC response.
  final String? yubikeyChallenge;
  final int? yubikeySlot;

  const VaultRecord({
    required this.path,
    required this.name,
    this.keyfilePath,
    required this.lastOpened,
    this.yubikeyChallenge,
    this.yubikeySlot,
  });

  bool get hasYubiKey => yubikeyChallenge != null && yubikeyChallenge!.isNotEmpty;

  VaultRecord copyWith({
    String? path,
    String? name,
    String? keyfilePath,
    DateTime? lastOpened,
    String? yubikeyChallenge,
    int? yubikeySlot,
  }) {
    return VaultRecord(
      path: path ?? this.path,
      name: name ?? this.name,
      keyfilePath: keyfilePath ?? this.keyfilePath,
      lastOpened: lastOpened ?? this.lastOpened,
      yubikeyChallenge: yubikeyChallenge ?? this.yubikeyChallenge,
      yubikeySlot: yubikeySlot ?? this.yubikeySlot,
    );
  }

  Map<String, dynamic> toJson() => {
        'path': path,
        'name': name,
        'keyfilePath': keyfilePath,
        'lastOpened': lastOpened.toIso8601String(),
        'yubikeyChallenge': yubikeyChallenge,
        'yubikeySlot': yubikeySlot,
      };

  static VaultRecord? fromJson(Object? value) {
    if (value is! Map<String, dynamic>) return null;
    final path = value['path'];
    if (path is! String || path.isEmpty) return null;
    return VaultRecord(
      path: path,
      name: value['name'] as String? ?? '',
      keyfilePath: value['keyfilePath'] as String?,
      lastOpened: DateTime.tryParse(value['lastOpened'] as String? ?? '') ?? DateTime.fromMillisecondsSinceEpoch(0),
      yubikeyChallenge: value['yubikeyChallenge'] as String?,
      yubikeySlot: value['yubikeySlot'] as int?,
    );
  }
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
      // Skip malformed entries individually instead of discarding every
      // registered vault when one record is corrupted.
      _records = decoded.map(VaultRecord.fromJson).whereType<VaultRecord>().toList();
      _records.sort((a, b) => b.lastOpened.compareTo(a.lastOpened));
    } catch (_) {
      _records = [];
    }
  }

  Future<void> save() async {
    final file = await _file;
    await file.parent.create(recursive: true);
    _records.sort((a, b) => b.lastOpened.compareTo(a.lastOpened));
    final content = jsonEncode(_records.map((r) => r.toJson()).toList());
    // Write atomically so a crash mid-write cannot wipe the registry.
    final tmp = File('${file.path}.tmp');
    try {
      await tmp.writeAsString(content, flush: true);
      await tmp.rename(file.path);
    } catch (_) {
      await file.writeAsString(content, flush: true);
      try {
        if (await tmp.exists()) await tmp.delete();
      } catch (_) {}
    }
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
    String? yubikeyChallenge,
    int? yubikeySlot,
  }) async {
    final existing = find(path);
    final record = VaultRecord(
      path: path,
      name: name.isEmpty ? path.split(Platform.pathSeparator).last : name,
      keyfilePath: keyfilePath,
      lastOpened: DateTime.now(),
      yubikeyChallenge: yubikeyChallenge ?? existing?.yubikeyChallenge,
      yubikeySlot: yubikeySlot ?? existing?.yubikeySlot,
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

  Future<void> setYubiKey(String path, String challenge, int slot) async {
    final existing = find(path);
    if (existing == null) return;
    final index = _records.indexOf(existing);
    _records[index] = existing.copyWith(yubikeyChallenge: challenge, yubikeySlot: slot);
    await save();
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
