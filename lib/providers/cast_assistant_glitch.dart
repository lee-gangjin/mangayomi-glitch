import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:mangayomi/services/cast/assistant_relay_glitch.dart';
import 'package:mangayomi/services/file_setting_glitch.dart';

final castAssistantProviderGlitch =
    AsyncNotifierProvider<CastAssistantNotifierGlitch, bool>(
      CastAssistantNotifierGlitch.new,
    );

class CastAssistantNotifierGlitch extends AsyncNotifier<bool>
    with SerialWritesGlitch<bool> {
  @override
  Future<bool> build() async {
    await CastAssistantGlitch.load();
    return CastAssistantGlitch.current;
  }

  Future<void> set(bool value) =>
      writeGlitch(() => CastAssistantGlitch.store.save(value));
}
