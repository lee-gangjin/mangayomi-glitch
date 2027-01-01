import 'package:mangayomi/services/upscale/remote_upscale_glitch.dart';

class RemoteUpscaleServerLimitGlitch {
  RemoteUpscaleServerLimitGlitch({
    this.fetch = _fetch,
    this.ttl = const Duration(seconds: 30),
  });
  final Future<int> Function(String, String) fetch;
  final Duration ttl;
  (String, String)? _key;
  Future<int>? _pending;
  DateTime _expires = DateTime.fromMillisecondsSinceEpoch(0);
  int _capacity = 1;
  int _generation = 0;

  static Future<int> _fetch(String url, String token) async =>
      (await remoteUpscaleHealthGlitch(
        url,
        token,
        timeout: const Duration(seconds: 5),
      )).capacity;

  Future<int> read(RemoteUpscaleConfigGlitch config) {
    final key = (config.url.trim(), config.token);
    if (_key == key) {
      if (_pending != null) return _pending!;
      if (DateTime.now().isBefore(_expires)) return Future.value(_capacity);
    }
    _key = key;
    final future = _load(key, ++_generation);
    _pending = future;
    return future;
  }

  Future<int> _load((String, String) key, int generation) async {
    await Future<void>.value();
    var capacity = 1;
    var valid = false;
    try {
      final value = await fetch(key.$1, key.$2);
      if (value > 0) {
        capacity = value.clamp(1, remoteUpscaleMaxConcurrencyGlitch);
        valid = true;
      }
    } catch (_) {}
    if (_generation != generation) return 1;
    _capacity = capacity;
    _expires = DateTime.now().add(valid ? ttl : const Duration(seconds: 5));
    _pending = null;
    return capacity;
  }
}
