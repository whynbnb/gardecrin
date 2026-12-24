import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';

import 'platform/vault_registry.dart';
import 'rust/api.dart' as api;

/// Holds all UI state. Every mutation is delegated to Rust; this class only
/// keeps the latest DTOs and notifies Flutter widgets.
///
/// Multiple databases can be registered, but exactly one is active (unlocked)
/// at a time: opening/switching always closes the previous session first.
class VaultController extends ChangeNotifier {
  final VaultRegistry registry = VaultRegistry();

  List<api.VaultInfo> vaults = [];
  List<VaultRecord> get databases => registry.records;
  List<api.GroupNode> groups = [];
  List<api.EntryRow> rows = [];
  String query = '';
  String? activeId;
  String? activePath;
  String? selectedGroupUuid;
  api.EntryDetail? detail;
  api.TotpDto? totp;
  api.MetaInfo? meta;
  String? error;
  bool busy = false;

  Timer? _autoLockTimer;
  DateTime _lastActivity = DateTime.now();
  Duration autoLockDelay = const Duration(minutes: 5);
  VoidCallback? onLocked;
  bool _disposed = false;

  bool get isUnlocked => activeId != null;

  String? get activeKeyfilePath => activePath == null ? null : registry.find(activePath!)?.keyfilePath;

  /// Groups that are valid targets for moving/restoring entries (excludes the
  /// recycle bin and its nested deleted-group subtree).
  List<api.GroupNode> get selectableGroups {
    final binUuid = meta?.recycleBinUuid;
    if (binUuid == null || binUuid.isEmpty) return groups;
    final out = <api.GroupNode>[];
    int? binDepth;
    for (final g in groups) {
      if (binDepth != null) {
        if (g.depth > binDepth) continue;
        binDepth = null;
      }
      if (g.uuid == binUuid) {
        binDepth = g.depth;
        continue;
      }
      out.add(g);
    }
    return out;
  }

  Future<void> initialize() async {
    await registry.load();
    if (_disposed) return;
    notifyListeners();
  }

  Future<void> refreshVaults() async {
    vaults = api.listDatabases();
    notifyListeners();
  }

  void _clearSessionState() {
    activeId = null;
    activePath = null;
    groups = [];
    rows = [];
    detail = null;
    totp = null;
    meta = null;
    selectedGroupUuid = null;
    query = '';
  }

  /// Close any open session so that at most one database is ever unlocked.
  /// Unsaved changes are saved first; if saving fails the session is kept open
  /// and the error propagates so the caller can abort the switch.
  Future<void> _closeActiveSession() async {
    final oldId = activeId;
    if (oldId != null) {
      try {
        if (api.databaseDirty(id: oldId)) {
          await api.saveDatabase(id: oldId);
        }
        api.closeDatabase(id: oldId);
      } catch (e) {
        if (e.toString().contains('session not found')) {
          api.closeAllDatabases();
        } else {
          rethrow;
        }
      }
    } else {
      api.closeAllDatabases();
    }
    _clearSessionState();
  }

  Future<void> open(String path, String password, String? keyfilePath) async {
    await _run(() async {
      await _closeActiveSession();
      final info = await api.openDatabase(
        req: api.OpenRequest(path: path, password: password, keyfilePath: keyfilePath),
      );
      final name = info.name.isNotEmpty ? info.name : path.split(RegExp(r'[\\/]')).last;
      final record = await registry.addOrUpdate(
        path: path,
        name: name,
        keyfilePath: keyfilePath,
      );
      activeId = info.id;
      activePath = record.path;
      vaults = api.listDatabases();
      await _loadWorkspace();
    });
  }

  Future<void> create({
    required String path,
    required String password,
    required String name,
    String? keyfilePath,
    String kdf = 'Argon2id',
    String cipher = 'AES-256-CBC',
    int memoryMb = 64,
    int iterations = 2,
  }) async {
    await _run(() async {
      await _closeActiveSession();
      final info = await api.createDatabase(
        req: api.CreateRequest(
          path: path,
          password: password,
          keyfilePath: keyfilePath,
          name: name,
          kdf: kdf,
          cipher: cipher,
          memoryMb: BigInt.from(memoryMb),
          iterations: BigInt.from(iterations),
        ),
      );
      final record = await registry.addOrUpdate(
        path: path,
        name: info.name.isNotEmpty ? info.name : name,
        keyfilePath: keyfilePath,
      );
      activeId = info.id;
      activePath = record.path;
      vaults = api.listDatabases();
      await _loadWorkspace();
    });
  }

  /// Unlock a registered database, closing the current one first.
  Future<void> unlockRecord(VaultRecord record, String password) async {
    await open(record.path, password, record.keyfilePath);
  }

  /// Remove a database from the registry (file on disk is untouched).
  Future<void> forget(VaultRecord record) async {
    await registry.remove(record.path);
    if (activePath == record.path) await lock();
    notifyListeners();
  }

  Future<void> _loadWorkspace() async {
    if (activeId == null) return;
    groups = api.listGroups(id: activeId!);
    meta = api.getMeta(id: activeId!);
    if (selectedGroupUuid == null && groups.isNotEmpty) {
      selectedGroupUuid = groups.first.uuid;
    }
    await loadEntries();
    _startAutoLock();
    notifyListeners();
  }

  Future<void> loadEntries() async {
    if (activeId == null) return;
    try {
      rows = api.listEntries(id: activeId!, groupUuid: selectedGroupUuid, query: query);
      notifyListeners();
    } catch (e) {
      await _handleError(e);
    }
  }

  Future<void> selectGroup(String? uuid) async {
    touch();
    selectedGroupUuid = uuid;
    detail = null;
    totp = null;
    await loadEntries();
  }

  Future<void> search(String value) async {
    touch();
    query = value;
    await loadEntries();
  }

  Future<void> openEntry(String uuid) async {
    if (activeId == null) return;
    touch();
    try {
      detail = api.getEntry(id: activeId!, uuid: uuid);
      _refreshTotp();
      notifyListeners();
    } catch (e) {
      await _handleError(e);
    }
  }

  void _refreshTotp() {
    final d = detail;
    if (activeId == null || d == null || !d.hasTotp) {
      totp = null;
      return;
    }
    try {
      totp = api.getTotp(id: activeId!, uuid: d.uuid);
    } catch (_) {
      totp = null;
    }
  }

  void tickTotp() {
    if (detail?.hasTotp ?? false) {
      _refreshTotp();
      notifyListeners();
    }
  }

  Future<void> save() async {
    await _run(() async {
      await api.saveDatabase(id: activeId!);
    });
  }

  Future<void> changePassword(String password, String? keyfilePath) async {
    await _run(() async {
      await api.changePassword(id: activeId!, password: password, keyfilePath: keyfilePath);
      if (activePath != null) {
        await registry.touch(activePath!);
      }
    });
  }

  Future<void> upsertEntry(api.EntryDetail entry, {String? groupUuid}) async {
    await _run(() async {
      if (entry.uuid.isEmpty) {
        await api.createEntry(
          id: activeId!,
          groupUuid: groupUuid ?? selectedGroupUuid ?? groups.first.uuid,
          detail: entry,
        );
      } else {
        await api.updateEntry(id: activeId!, detail: entry);
      }
      await loadEntries();
      if (entry.uuid.isNotEmpty) await openEntry(entry.uuid);
    });
  }

  Future<void> createGroup(String name) async {
    await _run(() async {
      await api.createGroup(
        id: activeId!,
        parentUuid: selectedGroupUuid ?? groups.first.uuid,
        name: name,
      );
      groups = api.listGroups(id: activeId!);
      notifyListeners();
    });
  }

  Future<void> renameGroup(String uuid, String name) async {
    await _run(() async {
      await api.renameGroup(id: activeId!, groupUuid: uuid, name: name);
      groups = api.listGroups(id: activeId!);
      notifyListeners();
    });
  }

  Future<void> deleteGroup(String uuid) async {
    await _run(() async {
      await api.deleteGroup(id: activeId!, groupUuid: uuid);
      groups = api.listGroups(id: activeId!);
      // Deleting a group also deletes its subtree; clear a stale selection and
      // the currently shown entry (which may have been in that subtree).
      final selectedStillExists = selectedGroupUuid != null && groups.any((g) => g.uuid == selectedGroupUuid);
      if (!selectedStillExists) {
        selectedGroupUuid = groups.isNotEmpty ? groups.first.uuid : null;
      }
      detail = null;
      totp = null;
      await loadEntries();
    });
  }

  Future<void> moveEntry(String entryUuid, String groupUuid) async {
    await _run(() async {
      await api.moveEntry(id: activeId!, uuid: entryUuid, groupUuid: groupUuid);
      await loadEntries();
    });
  }

  List<api.EntryRow> getRecycleBin() {
    if (activeId == null) return const [];
    if (meta?.recycleBinEnabled == false) return const [];
    try {
      return api.listRecycleBin(id: activeId!);
    } catch (e) {
      error = e.toString().replaceFirst(RegExp(r'^Exception:\s*'), '');
      return const [];
    }
  }

  Future<void> restoreFromRecycle(String entryUuid, String groupUuid) async {
    await _run(() async {
      await api.restoreFromRecycle(id: activeId!, uuid: entryUuid, groupUuid: groupUuid);
      await loadEntries();
    });
  }

  Future<void> emptyRecycleBin() async {
    await _run(() async {
      await api.emptyRecycleBin(id: activeId!);
      await loadEntries();
    });
  }

  Future<int> importCsv(String path) async {
    final count = await _run(() async {
      return await api.importCsv(id: activeId!, path: path, targetGroup: null);
    });
    await loadEntries();
    return count ?? 0;
  }

  Future<int?> merge(String path, String password, String? keyfilePath) async {
    final changes = await _run(() async {
      return await api.mergeDatabase(
        id: activeId!,
        path: path,
        password: password,
        keyfilePath: keyfilePath,
      );
    });
    if (changes != null) {
      meta = api.getMeta(id: activeId!);
      groups = api.listGroups(id: activeId!);
      await loadEntries();
    }
    return changes;
  }

  Future<void> exportToFile(String format, String path) async {
    await _run(() async {
      final content = format == 'csv'
          ? api.exportCsv(id: activeId!)
          : api.exportHtml(id: activeId!);
      await File(path).writeAsString(content);
    });
  }

  List<api.CustomIconDto> customIcons() => api.listCustomIcons(id: activeId!);

  Future<String> addCustomIcon(List<int> bytes) async {
    return await _run(() async {
      return await api.addCustomIcon(id: activeId!, data: bytes);
    }) ?? '';
  }

  Future<void> setEntryIcon(String uuid, int? iconId, String? customIconUuid) async {
    await _run(() async {
      await api.setEntryIcon(id: activeId!, uuid: uuid, iconId: iconId, customIconUuid: customIconUuid);
      await openEntry(uuid);
    });
  }

  api.HealthReport healthReport() => api.healthReport(id: activeId!);

  Future<void> openWithYubiKey(
    String path,
    String password,
    String? keyfilePath,
    String keyHex, {
    required String challengeHex,
    required int slot,
  }) async {
    await _run(() async {
      await _closeActiveSession();
      final info = await api.yubikeyOpenDatabase(
        req: api.OpenRequest(path: path, password: password, keyfilePath: keyfilePath),
        keyHex: keyHex,
      );
      final record = await registry.addOrUpdate(
        path: path,
        name: info.name.isNotEmpty ? info.name : path.split(RegExp(r'[\\/]')).last,
        keyfilePath: keyfilePath,
        yubikeyChallenge: challengeHex,
        yubikeySlot: slot,
      );
      activeId = info.id;
      activePath = record.path;
      vaults = api.listDatabases();
      await _loadWorkspace();
    });
  }

  /// Add YubiKey challenge-response protection to the currently unlocked vault.
  Future<bool> enrollYubiKey(int slot, String challengeHex) async {
    final ok = await _run(() async {
      await api.yubikeyEnroll(id: activeId!, slot: slot, challengeHex: challengeHex);
      return true;
    });
    if (ok == true && activePath != null) {
      await registry.setYubiKey(activePath!, challengeHex, slot);
      notifyListeners();
    }
    return ok == true;
  }

  Future<void> cloneEntry(api.EntryDetail source, String titleSuffix) async {
    final copy = api.EntryDetail(
      uuid: '',
      groupUuid: source.groupUuid,
      iconId: source.iconId,
      tags: source.tags,
      fields: source.fields.map((f) => api.FieldDto(key: f.key, value: f.value, protected: f.protected)).toList(),
      attachments: const [],
      created: '',
      modified: '',
      historyCount: 0,
      hasTotp: source.hasTotp,
      expires: source.expires,
      expiry: source.expiry,
      customIconUuid: source.customIconUuid,
    );
    final titleIndex = copy.fields.indexWhere((f) => f.key == 'Title');
    if (titleIndex >= 0) {
      copy.fields[titleIndex] = api.FieldDto(key: 'Title', value: '${copy.fields[titleIndex].value}$titleSuffix', protected: false);
    }
    await upsertEntry(copy, groupUuid: source.groupUuid);
  }

  Future<bool> saveAs(String path) async {
    final ok = await _run(() async {
      final oldPath = activePath;
      final previous = oldPath == null ? null : registry.find(oldPath);
      await api.saveDatabase(id: activeId!, path: path);
      // The Rust session now points at the new file; keep registry/active path
      // in sync so later saves and lock/unlock use the same location.
      final info = api.listDatabases().where((v) => v.id == activeId).firstOrNull;
      final record = await registry.addOrUpdate(
        path: path,
        name: info?.name ?? previous?.name ?? path.split(RegExp(r'[\\/]')).last,
        keyfilePath: previous?.keyfilePath,
        yubikeyChallenge: previous?.yubikeyChallenge,
        yubikeySlot: previous?.yubikeySlot,
      );
      activePath = record.path;
      vaults = api.listDatabases();
      notifyListeners();
      return true;
    });
    return ok == true;
  }

  Future<bool> verifyDatabase(String path, String password, String? keyfilePath) async {
    return await _run(() async {
      return await api.verifyDatabase(path: path, password: password, keyfilePath: keyfilePath);
    }) ?? false;
  }

  Future<String> createKeyfile(String path) async {
    return await _run(() async {
      return await api.createKeyfile(path: path);
    }) ?? path;
  }

  Future<void> updateMeta({
    required String name,
    required String description,
    required String defaultUserName,
    required bool recycleBinEnabled,
    required int historyMaxItems,
  }) async {
    await _run(() async {
      await api.setMeta(
        id: activeId!,
        name: name,
        description: description,
        defaultUserName: defaultUserName,
        recycleBinEnabled: recycleBinEnabled,
        historyMaxItems: historyMaxItems,
      );
      meta = api.getMeta(id: activeId!);
      groups = api.listGroups(id: activeId!);
      notifyListeners();
    });
  }

  Future<void> deleteEntry(String uuid, {bool recycle = true}) async {
    await _run(() async {
      await api.deleteEntry(id: activeId!, uuid: uuid, recycle: recycle);
      detail = null;
      await loadEntries();
    });
  }

  List<api.EntryDetail> getHistory(String uuid) => api.getEntryHistory(id: activeId!, uuid: uuid);

  Future<void> addAttachment(String entryUuid, String name, List<int> bytes) async {
    await _run(() async {
      await api.setAttachment(id: activeId!, entryUuid: entryUuid, name: name, data: bytes);
      await openEntry(entryUuid);
    });
  }

  Future<void> deleteAttachment(String entryUuid, String name) async {
    await _run(() async {
      await api.deleteAttachment(id: activeId!, entryUuid: entryUuid, name: name);
      await openEntry(entryUuid);
    });
  }

  Future<void> restoreHistory(String uuid, int index) async {
    await _run(() async {
      await api.restoreHistory(id: activeId!, uuid: uuid, index: index);
      await openEntry(uuid);
      await loadEntries();
    });
  }

  Future<void> lock({bool force = false}) async {
    _autoLockTimer?.cancel();
    final id = activeId;
    if (id != null) {
      try {
        if (api.databaseDirty(id: id)) {
          await api.saveDatabase(id: id);
        }
      } catch (e) {
        if (!force) {
          error = e.toString().replaceFirst(RegExp(r'^Exception:\s*'), '');
          notifyListeners();
          return;
        }
      }
    }
    api.closeAllDatabases();
    _clearSessionState();
    error = null;
    vaults = [];
    notifyListeners();
    onLocked?.call();
  }

  void touch() {
    _lastActivity = DateTime.now();
  }

  void setAutoLockDelay(Duration delay) {
    autoLockDelay = delay;
    notifyListeners();
  }

  void _startAutoLock() {
    _autoLockTimer?.cancel();
    _autoLockTimer = Timer.periodic(const Duration(seconds: 2), (_) {
      if (activeId == null) return;
      if (DateTime.now().difference(_lastActivity) >= autoLockDelay) {
        // Security lock must happen even if saving fails (e.g. read-only file).
        lock(force: true);
      }
    });
  }

  Future<T?> _run<T>(Future<T> Function() body) async {
    touch();
    busy = true;
    error = null;
    notifyListeners();
    try {
      return await body();
    } catch (e) {
      await _handleError(e);
      return null;
    } finally {
      busy = false;
      notifyListeners();
    }
  }

  /// Any Rust call can fail with a stale-session error (e.g. after a hot
  /// restart or an auto-lock race). Treat that as a lock instead of leaving a
  /// half-rendered desktop shell with a red banner and no data.
  Future<void> _handleError(Object e) async {
    final message = e.toString().replaceFirst(RegExp(r'^Exception:\s*'), '');
    if (message.contains('session not found')) {
      await lock(force: true);
      error = null;
      return;
    }
    error = message;
    notifyListeners();
  }

  void clearError() {
    if (error == null) return;
    error = null;
    notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    _autoLockTimer?.cancel();
    super.dispose();
  }
}
