import 'package:flutter_test/flutter_test.dart';
import 'package:mangayomi/services/shared_storage_glitch.dart';

void main() {
  test('shared storage root follows the app directory user id', () {
    expect(
      sharedStorageRootFromAppDirGlitch(
        '/storage/emulated/10/Android/data/com.kodjodevf.mangayomi.glitch/files',
      ),
      '/storage/emulated/10',
    );
    expect(
      sharedStorageRootFromAppDirGlitch('/storage/emulated/0/Android/data/x'),
      '/storage/emulated/0',
    );
    expect(sharedStorageRootFromAppDirGlitch(null), '/storage/emulated/0');
    expect(
      sharedStorageRootFromAppDirGlitch('/data/user/10/x'),
      '/storage/emulated/0',
    );
    expect(
      sharedStorageRootFromAppDirGlitch('/Android/data/x'),
      '/storage/emulated/0',
    );
  });
}
