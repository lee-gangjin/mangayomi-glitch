import 'package:mangayomi/services/upscale/remote_upscale_glitch.dart';

Map<String, String> fakeAssistantTokenGlitch([Map<String, String>? store]) {
  final secure = store ?? <String, String>{};
  RemoteUpscaleConfigStoreGlitch.readToken = () async =>
      secure[RemoteUpscaleConfigStoreGlitch.tokenKey];
  RemoteUpscaleConfigStoreGlitch.writeToken = (value) async => value == null
      ? secure.remove(RemoteUpscaleConfigStoreGlitch.tokenKey)
      : secure[RemoteUpscaleConfigStoreGlitch.tokenKey] = value;
  return secure;
}
