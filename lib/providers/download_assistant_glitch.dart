import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:mangayomi/services/download_engine/assistant_transport_glitch.dart';
import 'package:mangayomi/services/file_setting_glitch.dart';

final downloadAssistantProviderGlitch =
    AsyncNotifierProvider<DownloadAssistantNotifierGlitch, bool>(
      DownloadAssistantNotifierGlitch.new,
    );

class DownloadAssistantNotifierGlitch extends AsyncNotifier<bool>
    with SerialWritesGlitch<bool> {
  @override
  Future<bool> build() async {
    await DownloadAssistantGlitch.load();
    return DownloadAssistantGlitch.current;
  }

  Future<void> set(bool value) =>
      writeGlitch(() => DownloadAssistantGlitch.store.save(value));
}
