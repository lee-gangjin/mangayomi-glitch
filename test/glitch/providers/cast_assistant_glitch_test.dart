import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mangayomi/glitch/modules/more/data_and_storage/providers/glitch_settings_backup_glitch.dart';
import 'package:mangayomi/glitch/providers/cast_assistant_glitch.dart';
import 'package:mangayomi/glitch/services/cast/assistant_relay_glitch.dart';

void main() {
  test('delegation switch persists per device and is backed up', () async {
    final directory = await Directory.systemTemp.createTemp('cast-assistant-');
    final file = File('${directory.path}/glitch_cast_assistant');
    final originalFile = CastAssistantGlitch.store.file;
    CastAssistantGlitch.store.file = () async => file;
    addTearDown(() async {
      CastAssistantGlitch.store.file = originalFile;
      CastAssistantGlitch.store.current = false;
      await directory.delete(recursive: true);
    });
    final container = ProviderContainer();
    addTearDown(container.dispose);
    expect(await container.read(castAssistantProviderGlitch.future), false);
    await container.read(castAssistantProviderGlitch.notifier).set(true);
    expect(CastAssistantGlitch.current, true);
    expect(await file.readAsString(), 'true');
    expect(container.read(castAssistantProviderGlitch).value, true);
    CastAssistantGlitch.store.current = false;
    await CastAssistantGlitch.store.reload();
    final restarted = ProviderContainer();
    addTearDown(restarted.dispose);
    expect(await restarted.read(castAssistantProviderGlitch.future), isTrue);
    expect(glitchBackupFilesGlitch, contains('glitch_cast_assistant'));
  });
}
