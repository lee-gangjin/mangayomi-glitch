import 'engine_glitch.dart';

class DownloadControlGlitch {
  static DownloadEngineGlitch? engine;

  static void cancel(int id) => engine?.cancel(id);

  static void reordered() => engine?.wake();
}
