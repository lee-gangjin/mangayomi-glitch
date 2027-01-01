import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mangayomi/modules/more/data_and_storage/providers/glitch_settings_backup_glitch.dart';
import 'package:mangayomi/providers/download_assistant_glitch.dart';
import 'package:mangayomi/services/download_engine/assistant_transport_glitch.dart';

void main() {
  test('delegation switch persists per device and is backed up', () async {
    final directory = await Directory.systemTemp.createTemp(
      'download-assistant-',
    );
    final file = File('${directory.path}/glitch_download_assistant');
    DownloadAssistantGlitch.store.file = () async => file;
    addTearDown(() async {
      DownloadAssistantGlitch.store.current = false;
      await directory.delete(recursive: true);
    });
    final container = ProviderContainer();
    addTearDown(container.dispose);
    expect(await container.read(downloadAssistantProviderGlitch.future), false);
    await container.read(downloadAssistantProviderGlitch.notifier).set(true);
    expect(DownloadAssistantGlitch.current, true);
    expect(await file.readAsString(), 'true');
    expect(container.read(downloadAssistantProviderGlitch).value, true);
    expect(glitchBackupFilesGlitch, contains('glitch_download_assistant'));
  });
}
