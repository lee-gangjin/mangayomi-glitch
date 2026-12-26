import 'package:mangayomi/glitch/modules/more/data_and_storage/providers/extensions_backup_glitch.dart'; // GLITCH
import 'dart:io';

import 'package:mangayomi/modules/more/data_and_storage/providers/backup.dart';
import 'package:mangayomi/providers/storage_provider.dart';
import 'package:mangayomi/repositories/settings_repository.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';
import 'package:path/path.dart' as p;
part 'auto_backup.g.dart';

@riverpod
class BackupFrequencyState extends _$BackupFrequencyState {
  @override
  int build() {
    return settingsRepository.current.backupFrequency ?? 0;
  }

  void set(int value) {
    state = value;
    _setBackupFrequency(value);
  }
}

@riverpod
class BackupFrequencyOptionsState extends _$BackupFrequencyOptionsState {
  @override
  List<int> build() {
    return backupOptionsGlitch(settingsRepository.current.backupListOptions); // GLITCH
  }

  void set(List<int> values) {
    state = values;
    settingsRepository.update((s) => s.backupListOptions = values);
  }
}

@riverpod
class AutoBackupLocationState extends _$AutoBackupLocationState {
  @override
  (String, String) build() {
    ref.keepAlive();
    _refresh();
    return ("", settingsRepository.current.autoBackupLocation ?? "");
  }

  void set(String location) {
    final basePath = _storageProvider?.path;
    state = (basePath != null ? p.join(basePath, "backup") : "", location);
    settingsRepository.update((s) => s.autoBackupLocation = location);
  }

  Directory? _storageProvider;

  Future _refresh() async {
    _storageProvider = Platform.isIOS
        ? await StorageProvider().getIosBackupDirectory()
        : await StorageProvider().getDefaultDirectory();
    state = (
      Platform.isIOS
          ? _storageProvider!.path
          : p.join(_storageProvider!.path, "backup"),
      settingsRepository.current.autoBackupLocation ?? "",
    );
  }
}

@riverpod
Future<void> checkAndBackup(Ref ref) async {
  ref.keepAlive();
  final settings = settingsRepository.current;
  final backupFrequency = _duration(settings.backupFrequency);
  if (backupFrequency == null || settings.startDatebackup == null) return;

  final startDatebackup = DateTime.fromMillisecondsSinceEpoch(
    settings.startDatebackup!,
  );
  if (!DateTime.now().isAfter(startDatebackup)) return;
  _setBackupFrequency(settings.backupFrequency!);
  final storageProvider = StorageProvider();
  final backupLocation = ref.read(autoBackupLocationStateProvider).$2;
  Directory? backupDirectory;
  if (Platform.isIOS) {
    backupDirectory = await (storageProvider.getIosBackupDirectory());
  } else {
    final defaultDirectory = await storageProvider.getDefaultDirectory();
    if (backupLocation.isEmpty && defaultDirectory == null) return;
    backupDirectory = Directory(
      backupLocation.isEmpty
          ? p.join(defaultDirectory!.path, "backup")
          : backupLocation,
    );
  }
  if (backupDirectory == null) return;
  await storageProvider.createDirectorySafely(backupDirectory.path);
  await ref.read(
    doBackUpProvider(
      list: ref.read(backupFrequencyOptionsStateProvider),
      path: backupDirectory.path,
      context: null,
    ).future,
  );
}

Duration? _duration(int? backupFrequency) {
  return switch (backupFrequency) {
    1 => const Duration(hours: 6),
    2 => const Duration(hours: 12),
    3 => const Duration(days: 1),
    4 => const Duration(days: 2),
    5 => const Duration(days: 7),
    _ => null,
  };
}

void _setBackupFrequency(int value) {
  final duration = _duration(value);
  final now = DateTime.now();
  final startDate = duration != null ? now.add(duration) : null;
  settingsRepository.update(
    (s) => s
      ..backupFrequency = value
      ..startDatebackup = startDate?.millisecondsSinceEpoch,
  );
}
