import 'package:path_provider/path_provider.dart';

const sharedStorageFallbackGlitch = '/storage/emulated/0';
Future<String>? _root;

String sharedStorageRootFromAppDirGlitch(String? appDir) {
  if (appDir == null) return sharedStorageFallbackGlitch;
  final i = appDir.indexOf('/Android/');
  return i > 0 ? appDir.substring(0, i) : sharedStorageFallbackGlitch;
}

Future<String> sharedStorageRootGlitch() => _root ??= () async {
  try {
    return sharedStorageRootFromAppDirGlitch(
      (await getExternalStorageDirectory())?.path,
    );
  } catch (_) {
    return sharedStorageFallbackGlitch;
  }
}();
